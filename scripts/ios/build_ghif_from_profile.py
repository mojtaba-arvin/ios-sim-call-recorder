#!/usr/bin/env python3
"""Build the iOS Ghif variant from a pinned shared brand profile.

The profile and iOS asset archive are fetched from the same immutable Ghif commit.
This tool never accepts a branch or tag as a source pin and never overwrites
maintainer-supplied assets.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import hmac
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
import zlib
import zipfile
from pathlib import Path, PurePosixPath
from typing import Any, Callable

PROFILE_SCHEMA = "ghif.brand-profile/v1"
ALLOWED_HOSTS = {"raw.githubusercontent.com"}
MAX_PROFILE_BYTES = 256 * 1024
MAX_ARCHIVE_BYTES = 10 * 1024 * 1024
MAX_ENTRIES = 256
MAX_ENTRY_BYTES = 5 * 1024 * 1024
MAX_EXPANDED_BYTES = 20 * 1024 * 1024
MAX_COMPRESSION_RATIO = 100
IOS_ASSET_DESTINATION = Path("Apps/Ghif/Resources/BrandAssets.xcassets")
STANDALONE_BUNDLE_ID = "com.mojtabaarvin.callrecorder"
STANDALONE_APP_GROUP = "group.com.mojtabaarvin.callrecorder"
PROFILE_REVISION_RE = re.compile(r"^[0-9]{4}\.(?:0[1-9]|1[0-2])\.[1-9][0-9]*$")
IDENTIFIER_RE = re.compile(r"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$")
CLIENT_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$")
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")


class ProfileError(ValueError):
    """Invalid or unsafe profile input."""


def _object(value: Any, label: str, required: set[str], optional: set[str] | None = None) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise ProfileError(f"{label} must be an object")
    optional = optional or set()
    missing = required - value.keys()
    unknown = value.keys() - required - optional
    if missing:
        raise ProfileError(f"{label} is missing required fields: {', '.join(sorted(missing))}")
    if unknown:
        raise ProfileError(f"{label} contains unknown fields: {', '.join(sorted(unknown))}")
    return value


def _string(value: Any, label: str, minimum: int = 1, maximum: int = 512) -> str:
    if not isinstance(value, str) or not minimum <= len(value) <= maximum:
        raise ProfileError(f"{label} must be a string between {minimum} and {maximum} characters")
    if value != value.strip() or any(ord(char) < 0x20 for char in value):
        raise ProfileError(f"{label} contains whitespace padding or control characters")
    return value


def _relative_path(value: Any, label: str, suffix: str | None = None) -> str:
    raw = _string(value, label, maximum=512)
    if "\\" in raw or raw.startswith("/") or re.match(r"^[A-Za-z]:", raw):
        raise ProfileError(f"{label} must be a repository-relative POSIX path")
    path = PurePosixPath(raw)
    if not path.parts or any(part in {"", ".", ".."} for part in path.parts):
        raise ProfileError(f"{label} contains an unsafe path segment")
    if path.as_posix() != raw:
        raise ProfileError(f"{label} is not normalized")
    if suffix and not raw.endswith(suffix):
        raise ProfileError(f"{label} must end with {suffix}")
    return raw


def _identifier(value: Any, label: str, minimum_parts: int = 2) -> str:
    text = _string(value, label, maximum=255)
    if not IDENTIFIER_RE.fullmatch(text) or len(text.split(".")) < minimum_parts:
        raise ProfileError(f"{label} is not a valid reverse-DNS identifier")
    if "example" in text.lower() or ".test" in text.lower():
        raise ProfileError(f"{label} contains a reserved test identifier")
    return text


def _color(value: Any, label: str) -> str:
    text = _string(value, label, maximum=7)
    if not re.fullmatch(r"#[0-9A-Fa-f]{6}", text):
        raise ProfileError(f"{label} must be a #RRGGBB color")
    return text.upper()


def parse_json_strict(data: bytes, label: str) -> Any:
    if len(data) > MAX_PROFILE_BYTES:
        raise ProfileError(f"{label} exceeds the {MAX_PROFILE_BYTES}-byte limit")
    try:
        text = data.decode("utf-8", errors="strict")
    except UnicodeDecodeError as exc:
        raise ProfileError(f"{label} is not valid UTF-8") from exc

    def reject_duplicates(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for key, value in pairs:
            if key in result:
                raise ProfileError(f"{label} contains duplicate JSON key {key!r}")
            result[key] = value
        return result

    def reject_constant(value: str) -> None:
        raise ProfileError(f"{label} contains non-finite JSON number {value}")

    try:
        return json.loads(text, object_pairs_hook=reject_duplicates, parse_constant=reject_constant)
    except json.JSONDecodeError as exc:
        raise ProfileError(f"{label} is not valid JSON: {exc.msg}") from exc


def validate_profile(profile: Any) -> dict[str, Any]:
    profile = _object(
        profile,
        "profile",
        {"schemaVersion", "profileRevision", "brandId", "displayName", "platforms", "palette", "assets", "features"},
        {"runtime"},
    )
    if profile["schemaVersion"] != PROFILE_SCHEMA:
        raise ProfileError(f"schemaVersion must be {PROFILE_SCHEMA}")
    revision = _string(profile["profileRevision"], "profileRevision", maximum=32)
    if not PROFILE_REVISION_RE.fullmatch(revision):
        raise ProfileError("profileRevision must use YYYY.MM.N")
    if profile["brandId"] != "ghif":
        raise ProfileError("brandId must be ghif")
    display_name = _string(profile["displayName"], "displayName", maximum=30)
    if not display_name:
        raise ProfileError("displayName must not be empty")
    if "$(" in display_name:
        raise ProfileError("displayName must not contain Xcode build-setting expansion syntax")

    platforms = _object(profile["platforms"], "platforms", {"android", "ios"})
    android = _object(platforms["android"], "platforms.android", {"applicationId"})
    _identifier(android["applicationId"], "platforms.android.applicationId")

    ios = _object(
        platforms["ios"],
        "platforms.ios",
        {"bundleIdentifier", "appGroupIdentifier", "keychainService", "backgroundSessionIdentifier"},
    )
    bundle_id = _identifier(ios["bundleIdentifier"], "platforms.ios.bundleIdentifier")
    app_group = _string(ios["appGroupIdentifier"], "platforms.ios.appGroupIdentifier", maximum=255)
    if not app_group.startswith("group.") or not IDENTIFIER_RE.fullmatch(app_group) or "example" in app_group.lower() or ".test" in app_group.lower():
        raise ProfileError("platforms.ios.appGroupIdentifier must be a non-test group.* identifier")
    keychain_service = _identifier(ios["keychainService"], "platforms.ios.keychainService")
    background_session = _identifier(ios["backgroundSessionIdentifier"], "platforms.ios.backgroundSessionIdentifier")
    if (
        bundle_id == STANDALONE_BUNDLE_ID
        or app_group == STANDALONE_APP_GROUP
        or keychain_service == "com.mojtabaarvin.callrecorder.remote-vault"
        or background_session == "com.mojtabaarvin.callrecorder.remote-vault.uploads"
    ):
        raise ProfileError("Ghif bundle, App Group, Keychain and background-session identifiers must remain isolated from the standalone app")

    palette = _object(profile["palette"], "palette", {"primary", "onPrimary", "secondary"})
    for key in ("primary", "onPrimary", "secondary"):
        _color(palette[key], f"palette.{key}")

    assets = _object(profile["assets"], "assets", {"android", "ios"})
    android_assets = _object(assets["android"], "assets.android", {"archivePath", "resourceDirectory", "sha256"})
    _relative_path(android_assets["archivePath"], "assets.android.archivePath", ".zip")
    _relative_path(android_assets["resourceDirectory"], "assets.android.resourceDirectory")
    if not SHA256_RE.fullmatch(_string(android_assets["sha256"], "assets.android.sha256", 64, 64)):
        raise ProfileError("assets.android.sha256 must be lowercase SHA-256 hex")

    ios_assets = _object(assets["ios"], "assets.ios", {"archivePath", "assetCatalogPath", "sha256"})
    _relative_path(ios_assets["archivePath"], "assets.ios.archivePath", ".zip")
    _relative_path(ios_assets["assetCatalogPath"], "assets.ios.assetCatalogPath", ".xcassets")
    if not SHA256_RE.fullmatch(_string(ios_assets["sha256"], "assets.ios.sha256", 64, 64)):
        raise ProfileError("assets.ios.sha256 must be lowercase SHA-256 hex")

    runtime = profile.get("runtime")
    if runtime is not None:
        runtime = _object(runtime, "runtime", set(), {"ghifApiBaseUrl", "ghifClientId"})
        if set(runtime) != {"ghifApiBaseUrl", "ghifClientId"}:
            raise ProfileError("runtime.ghifApiBaseUrl and runtime.ghifClientId must be supplied together")
        api_url = _string(runtime["ghifApiBaseUrl"], "runtime.ghifApiBaseUrl", maximum=2048)
        parsed = urllib.parse.urlsplit(api_url)
        if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment or "$(" in api_url:
            raise ProfileError("runtime.ghifApiBaseUrl must be a literal HTTPS origin or base path without credentials, build-setting syntax, query or fragment")
        try:
            parsed.port
        except ValueError as exc:
            raise ProfileError("runtime.ghifApiBaseUrl contains an invalid port") from exc
        _string(runtime["ghifClientId"], "runtime.ghifClientId", maximum=128)
        if not CLIENT_ID_RE.fullmatch(runtime["ghifClientId"]):
            raise ProfileError("runtime.ghifClientId contains unsupported characters")

    features = _object(profile["features"], "features", {"identityDevice", "telemetry", "push", "remoteVault"})
    for key in ("identityDevice", "telemetry", "push"):
        if not isinstance(features[key], bool):
            raise ProfileError(f"features.{key} must be boolean")
        if features[key]:
            raise ProfileError(f"features.{key} cannot be enabled until its mobile contract and consumer acceptance are stable")
    remote_vault = _object(features["remoteVault"], "features.remoteVault", {"enabled"}, {"baseUrl", "contractVersion"})
    if not isinstance(remote_vault["enabled"], bool):
        raise ProfileError("features.remoteVault.enabled must be boolean")
    if remote_vault["enabled"]:
        raise ProfileError("features.remoteVault cannot be enabled by the brand profile; backup/restore acceptance is a separate gate")
    if "baseUrl" in remote_vault:
        base_url = _string(remote_vault["baseUrl"], "features.remoteVault.baseUrl", maximum=2048)
        parsed = urllib.parse.urlsplit(base_url)
        if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment or "$(" in base_url:
            raise ProfileError("features.remoteVault.baseUrl must be a literal HTTPS base URL")
        try:
            parsed.port
        except ValueError as exc:
            raise ProfileError("features.remoteVault.baseUrl contains an invalid port") from exc
    if "contractVersion" in remote_vault:
        _string(remote_vault["contractVersion"], "features.remoteVault.contractVersion", maximum=64)

    return profile


def raw_url(repository: str, commit: str, path: str) -> str:
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository):
        raise ProfileError("repository must be owner/name")
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ProfileError("commit must be a full lowercase 40-character SHA")
    safe_path = urllib.parse.quote(_relative_path(path, "raw URL path"), safe="/")
    return f"https://raw.githubusercontent.com/{repository}/{commit}/{safe_path}"


def fetch_pinned_file(url: str, limit: int, label: str, opener: Callable[..., Any] = urllib.request.urlopen) -> bytes:
    parsed = urllib.parse.urlsplit(url)
    if (
        parsed.scheme != "https"
        or parsed.hostname not in ALLOWED_HOSTS
        or parsed.username
        or parsed.password
        or parsed.netloc != "raw.githubusercontent.com"
        or parsed.query
        or parsed.fragment
    ):
        raise ProfileError(f"{label} URL is not a canonical pinned HTTPS URL")
    request = urllib.request.Request(url, headers={"User-Agent": "ios-sim-call-recorder-ghif-profile/1", "Accept": "application/octet-stream"})
    try:
        with opener(request, timeout=30) as response:
            final = urllib.parse.urlsplit(response.geturl())
            if (
                final.scheme != "https"
                or final.hostname not in ALLOWED_HOSTS
                or final.netloc != parsed.netloc
                or final.path != parsed.path
                or final.query
                or final.fragment
            ):
                raise ProfileError(f"{label} redirected outside the pinned immutable URL")
            data = response.read(limit + 1)
    except ProfileError:
        raise
    except Exception as exc:
        raise ProfileError(f"could not fetch {label}: {type(exc).__name__}") from exc
    if len(data) > limit:
        raise ProfileError(f"{label} exceeds the {limit}-byte limit")
    return data


def safe_zip_path(name: str) -> PurePosixPath:
    if not name or "\\" in name or name.startswith("/") or re.match(r"^[A-Za-z]:", name):
        raise ProfileError(f"archive contains unsafe path {name!r}")
    normalized = name[:-1] if name.endswith("/") else name
    path = PurePosixPath(normalized)
    if not path.parts or any(part in {"", ".", ".."} for part in path.parts):
        raise ProfileError(f"archive contains unsafe path {name!r}")
    if path.as_posix() != normalized:
        raise ProfileError(f"archive path {name!r} is not normalized")
    reserved = {"CON", "PRN", "AUX", "NUL", *(f"COM{n}" for n in range(1, 10)), *(f"LPT{n}" for n in range(1, 10))}
    if any(":" in part or part.endswith((" ", ".")) or part.split(".")[0].upper() in reserved for part in path.parts):
        raise ProfileError(f"archive contains non-portable path {name!r}")
    if any(ord(char) < 0x20 for char in name):
        raise ProfileError(f"archive contains control characters in path {name!r}")
    return path


def _validate_png_opaque_rgb(data: bytes) -> None:
    signature = b"\x89PNG\r\n\x1a\n"
    if not data.startswith(signature):
        raise ProfileError("GhifAppIcon.png is not a PNG")
    offset = len(signature)
    seen_ihdr = False
    seen_idat = False
    idat_ended = False
    seen_iend = False
    seen_plte = False
    width = height = 0
    idat_data = bytearray()

    while offset < len(data):
        if offset + 12 > len(data):
            raise ProfileError("GhifAppIcon.png contains a truncated PNG chunk")
        length = int.from_bytes(data[offset:offset + 4], "big")
        chunk_type = data[offset + 4:offset + 8]
        data_end = offset + 8 + length
        chunk_end = data_end + 4
        if chunk_end > len(data):
            raise ProfileError("GhifAppIcon.png contains a truncated PNG chunk")
        if any(not (65 <= byte <= 90 or 97 <= byte <= 122) for byte in chunk_type):
            raise ProfileError("GhifAppIcon.png contains an invalid PNG chunk type")
        chunk_data = data[offset + 8:data_end]
        expected_crc = int.from_bytes(data[data_end:chunk_end], "big")
        actual_crc = zlib.crc32(chunk_type + chunk_data) & 0xFFFFFFFF
        if actual_crc != expected_crc:
            raise ProfileError("GhifAppIcon.png contains an invalid PNG chunk CRC")

        if not seen_ihdr:
            if chunk_type != b"IHDR" or length != 13:
                raise ProfileError("GhifAppIcon.png must begin with a valid IHDR chunk")
            width = int.from_bytes(chunk_data[0:4], "big")
            height = int.from_bytes(chunk_data[4:8], "big")
            bit_depth, color_type, compression, filtering, interlace = chunk_data[8:13]
            if (width, height, bit_depth, color_type, compression, filtering, interlace) != (1024, 1024, 8, 2, 0, 0, 0):
                raise ProfileError("GhifAppIcon.png must be a non-interlaced opaque 1024x1024 8-bit RGB PNG")
            seen_ihdr = True
        else:
            if chunk_type == b"IHDR":
                raise ProfileError("GhifAppIcon.png contains multiple IHDR chunks")
            if chunk_type == b"tRNS":
                raise ProfileError("GhifAppIcon.png must be opaque and must not contain tRNS transparency")
            if chunk_type == b"PLTE":
                if seen_plte or seen_idat or not 3 <= length <= 768 or length % 3:
                    raise ProfileError("GhifAppIcon.png contains an invalid PLTE chunk")
                seen_plte = True
            elif chunk_type == b"IDAT":
                if idat_ended:
                    raise ProfileError("GhifAppIcon.png contains non-consecutive IDAT chunks")
                if len(idat_data) + length > MAX_ENTRY_BYTES:
                    raise ProfileError("GhifAppIcon.png compressed image data exceeds the per-file limit")
                idat_data.extend(chunk_data)
                seen_idat = True
            else:
                if seen_idat:
                    idat_ended = True
                if chunk_type == b"IEND":
                    if length != 0 or not seen_idat:
                        raise ProfileError("GhifAppIcon.png has an invalid IEND chunk")
                    seen_iend = True
                    offset = chunk_end
                    if offset != len(data):
                        raise ProfileError("GhifAppIcon.png contains data after IEND")
                    break
                if (chunk_type[0] & 0x20) == 0:
                    raise ProfileError("GhifAppIcon.png contains an unsupported critical PNG chunk")

        offset = chunk_end

    if not seen_ihdr or not seen_idat or not seen_iend:
        raise ProfileError("GhifAppIcon.png is missing required PNG chunks")

    expected_size = height * (1 + width * 3)
    try:
        decoder = zlib.decompressobj()
        decoded = decoder.decompress(bytes(idat_data), expected_size + 1)
    except zlib.error as exc:
        raise ProfileError("GhifAppIcon.png contains invalid compressed image data") from exc
    if (
        len(decoded) != expected_size
        or not decoder.eof
        or decoder.unused_data
        or decoder.unconsumed_tail
    ):
        raise ProfileError("GhifAppIcon.png image data is truncated or has an invalid expanded size")
    stride = width * 3 + 1
    if any(decoded[row * stride] > 4 for row in range(height)):
        raise ProfileError("GhifAppIcon.png contains an invalid scanline filter")


def validate_ios_asset_catalog(root: Path) -> None:
    if not root.is_dir() or root.is_symlink():
        raise ProfileError("iOS assetCatalogPath is not a regular directory")
    if (root / ".ghif-test-brand-assets").exists():
        raise ProfileError("test-only brand assets cannot be used by a pinned production profile")
    root_manifest = root / "Contents.json"
    icon_manifest = root / "GhifAppIcon.appiconset" / "Contents.json"
    icon_file = root / "GhifAppIcon.appiconset" / "GhifAppIcon.png"
    if not root_manifest.is_file() or root_manifest.is_symlink():
        raise ProfileError("iOS asset catalog is missing its root Contents.json")
    if not icon_manifest.is_file() or icon_manifest.is_symlink():
        raise ProfileError("iOS asset catalog is missing GhifAppIcon.appiconset/Contents.json")
    root_json = parse_json_strict(root_manifest.read_bytes(), "asset catalog Contents.json")
    _object(root_json, "asset catalog Contents.json", {"info"}, {"properties"})
    icon_json = parse_json_strict(icon_manifest.read_bytes(), "GhifAppIcon Contents.json")
    _object(icon_json, "GhifAppIcon Contents.json", {"images", "info"}, {"properties"})
    images = icon_json["images"]
    if not isinstance(images, list) or len(images) != 1 or not isinstance(images[0], dict):
        raise ProfileError("GhifAppIcon must declare exactly one universal 1024x1024 image")
    image = images[0]
    if image.get("filename") != "GhifAppIcon.png" or image.get("idiom") != "universal" or image.get("platform") != "ios" or image.get("size") != "1024x1024":
        raise ProfileError("GhifAppIcon manifest must reference the universal 1024x1024 GhifAppIcon.png")
    if not icon_file.is_file() or icon_file.is_symlink():
        raise ProfileError("GhifAppIcon.png is missing or is not a regular file")
    _validate_png_opaque_rgb(icon_file.read_bytes())


def verify_and_extract_archive(archive_bytes: bytes, expected_sha256: str, asset_catalog_path: str, destination: Path) -> Path:
    if len(archive_bytes) > MAX_ARCHIVE_BYTES:
        raise ProfileError(f"iOS asset archive exceeds the {MAX_ARCHIVE_BYTES}-byte limit")
    actual_sha256 = hashlib.sha256(archive_bytes).hexdigest()
    if not hmac.compare_digest(actual_sha256, expected_sha256):
        raise ProfileError("iOS asset archive SHA-256 does not match the pinned profile")
    catalog_path = _relative_path(asset_catalog_path, "assets.ios.assetCatalogPath", ".xcassets")
    prefix = catalog_path + "/"
    try:
        archive = zipfile.ZipFile(io.BytesIO(archive_bytes))
    except (zipfile.BadZipFile, OSError) as exc:
        raise ProfileError("iOS asset archive is not a valid ZIP file") from exc
    with archive:
        if archive.comment:
            raise ProfileError("iOS asset archive must not contain a ZIP comment")
        infos = archive.infolist()
        if not infos or len(infos) > MAX_ENTRIES:
            raise ProfileError(f"iOS asset archive must contain between 1 and {MAX_ENTRIES} entries")
        names = [info.filename for info in infos]
        if names != sorted(names, key=lambda value: value.encode("utf-8")):
            raise ProfileError("iOS asset archive entries must be sorted by UTF-8 path")
        if len(set(names)) != len(names):
            raise ProfileError("iOS asset archive contains duplicate paths")
        casefolded = [name.casefold() for name in names]
        if len(set(casefolded)) != len(casefolded):
            raise ProfileError("iOS asset archive contains case-insensitive path collisions")
        normalized_names = [safe_zip_path(name).as_posix().casefold() for name in names]
        if len(set(normalized_names)) != len(normalized_names):
            raise ProfileError("iOS asset archive contains duplicate normalized paths")
        total_size = 0
        validated: list[tuple[zipfile.ZipInfo, PurePosixPath]] = []
        for info in infos:
            path = safe_zip_path(info.filename)
            raw_name = info.filename[:-1] if info.filename.endswith("/") else info.filename
            if raw_name != catalog_path and not raw_name.startswith(prefix):
                raise ProfileError("iOS asset archive contains files outside the declared assetCatalogPath")
            if info.flag_bits & 0x1:
                raise ProfileError("encrypted ZIP entries are not allowed")
            if info.date_time != (1980, 1, 1, 0, 0, 0):
                raise ProfileError("iOS asset archive timestamps must use the canonical ZIP epoch")
            if info.create_system != 3 or info.extra or info.comment:
                raise ProfileError("iOS asset archive entries must use canonical Unix metadata without extras")
            mode = (info.external_attr >> 16) & 0xFFFF
            file_type = stat.S_IFMT(mode)
            permissions = stat.S_IMODE(mode)
            if info.is_dir():
                if file_type != stat.S_IFDIR or permissions != 0o755 or info.file_size != 0:
                    raise ProfileError("iOS asset archive directories must be empty regular 0755 directories")
            else:
                if file_type != stat.S_IFREG or permissions != 0o644:
                    raise ProfileError("iOS asset archive files must be regular 0644 files")
                if info.compress_type != zipfile.ZIP_DEFLATED:
                    raise ProfileError("iOS asset archive files must use DEFLATE compression")
                if info.file_size > MAX_ENTRY_BYTES:
                    raise ProfileError(f"iOS asset archive entry {info.filename!r} exceeds the per-file limit")
                total_size += info.file_size
                if info.compress_size == 0 and info.file_size:
                    raise ProfileError("iOS asset archive contains an invalid compressed entry")
                if info.compress_size and info.file_size / info.compress_size > MAX_COMPRESSION_RATIO:
                    raise ProfileError("iOS asset archive contains an excessive compression ratio")
            if info.compress_type not in {zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED}:
                raise ProfileError("iOS asset archive uses an unsupported compression method")
            validated.append((info, path))
        if total_size > MAX_EXPANDED_BYTES:
            raise ProfileError(f"iOS asset archive expands beyond the {MAX_EXPANDED_BYTES}-byte limit")

        if destination.exists():
            raise ProfileError("temporary extraction destination already exists")
        destination.mkdir(parents=True)
        for info, path in validated:
            target = destination.joinpath(*path.parts)
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            data = archive.read(info)
            if len(data) != info.file_size:
                raise ProfileError(f"iOS asset archive entry {info.filename!r} has an inconsistent size")
            with target.open("xb") as handle:
                handle.write(data)

    catalog_root = destination.joinpath(*PurePosixPath(catalog_path).parts)
    validate_ios_asset_catalog(catalog_root)
    return catalog_root


def build_environment(profile: dict[str, Any], profile_sha256: str, source_commit: str, archive_sha256: str) -> dict[str, str]:
    ios = profile["platforms"]["ios"]
    palette = profile["palette"]
    runtime = profile.get("runtime", {})
    env = os.environ.copy()
    env.pop("GHIF_ALLOW_TEST_BRANDING", None)
    env.update({
        "GHIF_BUILD_ENABLED": "true",
        "GHIF_BRAND_ASSETS_MODE": "provided",
        "GHIF_BUNDLE_IDENTIFIER": ios["bundleIdentifier"],
        "GHIF_DISPLAY_NAME": profile["displayName"],
        "GHIF_APP_GROUP_IDENTIFIER": ios["appGroupIdentifier"],
        "GHIF_ACCENT_COLOR_HEX": palette["primary"],
        "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE": ios["keychainService"],
        "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER": ios["backgroundSessionIdentifier"],
        "GHIF_BRAND_ID": profile["brandId"],
        "GHIF_BRAND_PROFILE_REVISION": profile["profileRevision"],
        "GHIF_BRAND_PROFILE_SOURCE_COMMIT": source_commit,
        "GHIF_BRAND_PROFILE_SHA256": profile_sha256,
        "GHIF_BRAND_ARCHIVE_SHA256": archive_sha256,
        "GHIF_BRAND_ON_PRIMARY_HEX": palette["onPrimary"],
        "GHIF_BRAND_SECONDARY_HEX": palette["secondary"],
        "GHIF_API_BASE_URL": runtime.get("ghifApiBaseUrl", ""),
        "GHIF_CLIENT_ID": runtime.get("ghifClientId", ""),
    })
    return env


def prepare_and_build(repository: str, commit: str, profile_path: str, repo_root: Path, fetcher: Callable[[str, int, str], bytes] = fetch_pinned_file, runner: Callable[..., Any] = subprocess.run) -> None:
    repo_root = repo_root.resolve()
    if not repo_root.is_dir():
        raise ProfileError("repository root must be an existing directory")
    build_root = repo_root / "build"
    if build_root.is_symlink() or (build_root.exists() and not build_root.is_dir()):
        raise ProfileError("build directory must be a regular directory inside the repository")
    if not build_root.resolve().is_relative_to(repo_root):
        raise ProfileError("build directory resolves outside the repository")

    destination = repo_root / IOS_ASSET_DESTINATION
    if destination.exists() or destination.is_symlink():
        raise ProfileError("refusing to overwrite existing Ghif brand assets")
    parent_dirs_to_remove: list[Path] = []
    cursor = destination.parent
    while cursor != repo_root:
        if not cursor.is_relative_to(repo_root) or cursor.is_symlink():
            raise ProfileError("Ghif asset destination contains a symlink or escapes the repository")
        if cursor.exists():
            if not cursor.is_dir():
                raise ProfileError("Ghif asset destination parent is not a directory")
        else:
            parent_dirs_to_remove.append(cursor)
        cursor = cursor.parent
    if not destination.parent.resolve().is_relative_to(repo_root):
        raise ProfileError("Ghif asset destination resolves outside the repository")

    _relative_path(profile_path, "profile path", ".json")
    profile_url = raw_url(repository, commit, profile_path)
    profile_bytes = fetcher(profile_url, MAX_PROFILE_BYTES, "brand profile")
    profile = validate_profile(parse_json_strict(profile_bytes, "brand profile"))
    ios_assets = profile["assets"]["ios"]
    archive_url = raw_url(repository, commit, ios_assets["archivePath"])
    archive_bytes = fetcher(archive_url, MAX_ARCHIVE_BYTES, "iOS asset archive")
    profile_sha256 = hashlib.sha256(profile_bytes).hexdigest()
    archive_sha256 = ios_assets["sha256"]

    build_root.mkdir(parents=True, exist_ok=True)
    if build_root.is_symlink() or not build_root.resolve().is_relative_to(repo_root):
        raise ProfileError("build directory changed or resolves outside the repository")
    with tempfile.TemporaryDirectory(prefix="ghif-profile-", dir=build_root) as temporary:
        extracted = Path(temporary) / "extracted"
        catalog_root = verify_and_extract_archive(archive_bytes, archive_sha256, ios_assets["assetCatalogPath"], extracted)
        created_destination = False
        created_parent_dirs: list[Path] = []
        try:
            for parent in reversed(parent_dirs_to_remove):
                if parent.is_symlink():
                    raise ProfileError("Ghif asset destination contains a symlink")
                try:
                    parent.mkdir()
                    created_parent_dirs.append(parent)
                except FileExistsError:
                    if parent.is_symlink() or not parent.is_dir():
                        raise ProfileError("Ghif asset destination parent changed or is not a directory")
            cursor = destination.parent
            while cursor != repo_root:
                if cursor.is_symlink() or not cursor.is_dir():
                    raise ProfileError("Ghif asset destination contains a symlink or non-directory parent")
                cursor = cursor.parent
            if not destination.parent.resolve().is_relative_to(repo_root):
                raise ProfileError("Ghif asset destination resolves outside the repository")
            try:
                destination.mkdir()
            except FileExistsError as exc:
                raise ProfileError("refusing to overwrite existing Ghif brand assets") from exc
            created_destination = True
            shutil.copytree(catalog_root, destination, dirs_exist_ok=True)
            env = build_environment(profile, profile_sha256, commit, archive_sha256)
            try:
                result = runner(["bash", "scripts/ios/build_ghif_simulator.sh"], cwd=repo_root, env=env, check=False)
            except (OSError, subprocess.SubprocessError) as exc:
                raise ProfileError(f"Ghif simulator build could not start: {type(exc).__name__}") from exc
            if result.returncode != 0:
                raise ProfileError(f"Ghif simulator build failed with exit code {result.returncode}")
        finally:
            if created_destination:
                shutil.rmtree(destination, ignore_errors=True)
            for parent in reversed(created_parent_dirs):
                try:
                    parent.rmdir()
                except OSError:
                    pass
    print(
        f"Built Ghif iOS profile {profile['profileRevision']} from {repository}@{commit}; "
        f"profile_sha256={profile_sha256}; asset_archive_sha256={archive_sha256}"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", required=True, help="Ghif repository in owner/name form")
    parser.add_argument("--commit", required=True, help="full immutable 40-character lowercase commit SHA")
    parser.add_argument("--profile-path", required=True, help="repository-relative JSON profile path")
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()
    try:
        if not re.fullmatch(r"[0-9a-f]{40}", args.commit):
            raise ProfileError("--commit must be a full lowercase 40-character SHA")
        prepare_and_build(args.repository, args.commit, args.profile_path, args.repo_root.resolve())
    except ProfileError as exc:
        print(f"GHIF_IOS_PROFILE_BUILD_FAILED: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

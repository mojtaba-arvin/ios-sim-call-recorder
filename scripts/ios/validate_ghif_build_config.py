from __future__ import annotations

import json
import os
import re
import struct
import sys
from pathlib import Path
from typing import Mapping


STANDALONE_BUNDLE_IDENTIFIER = "com.mojtabaarvin.callrecorder"
STANDALONE_APP_GROUP_IDENTIFIER = "group.com.mojtabaarvin.callrecorder"
STANDALONE_KEYCHAIN_SERVICE = "com.mojtabaarvin.callrecorder.remote-vault"
STANDALONE_BACKGROUND_SESSION = "com.mojtabaarvin.callrecorder.remote-vault.uploads"
REQUIRED_SETTINGS = (
    "GHIF_BUNDLE_IDENTIFIER",
    "GHIF_DISPLAY_NAME",
    "GHIF_APP_GROUP_IDENTIFIER",
    "GHIF_ACCENT_COLOR_HEX",
    "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE",
    "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER",
    "GHIF_BRAND_ASSETS_MODE",
)


def _png_dimensions(path: Path) -> tuple[int, int]:
    data = path.read_bytes()
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise ValueError(f"{path} is not a valid PNG image")
    width, height = struct.unpack(">II", data[16:24])
    if data[24] != 8 or data[25] != 2:
        raise ValueError(f"{path} must be an opaque 8-bit RGB PNG")
    return width, height


def validate_configuration(environment: Mapping[str, str], repository_root: Path) -> None:
    missing = [key for key in REQUIRED_SETTINGS if not environment.get(key, "").strip()]
    if missing:
        raise ValueError("Missing required Ghif build settings: " + ", ".join(missing))

    bundle_id = environment["GHIF_BUNDLE_IDENTIFIER"].strip()
    app_group = environment["GHIF_APP_GROUP_IDENTIFIER"].strip()
    display_name = environment["GHIF_DISPLAY_NAME"].strip()
    accent = environment["GHIF_ACCENT_COLOR_HEX"].strip()
    keychain_service = environment["GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE"].strip()
    background_session = environment["GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER"].strip()
    mode = environment["GHIF_BRAND_ASSETS_MODE"].strip().lower()

    if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", bundle_id):
        raise ValueError("GHIF_BUNDLE_IDENTIFIER must be a reverse-DNS identifier.")
    if bundle_id == STANDALONE_BUNDLE_IDENTIFIER:
        raise ValueError("Ghif and standalone bundle identifiers must be different.")
    if not re.fullmatch(r"group\.[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", app_group) or "$(" in app_group:
        raise ValueError("GHIF_APP_GROUP_IDENTIFIER must be a resolved group.* reverse-DNS identifier.")
    if app_group == STANDALONE_APP_GROUP_IDENTIFIER:
        raise ValueError("Ghif and standalone App Group identifiers must be different.")
    if not display_name or len(display_name) > 30 or any(ord(char) < 32 for char in display_name) or "$(" in display_name:
        raise ValueError("GHIF_DISPLAY_NAME must contain 1–30 printable characters.")
    if not re.fullmatch(r"#[0-9A-Fa-f]{6}", accent):
        raise ValueError("GHIF_ACCENT_COLOR_HEX must use #RRGGBB format.")

    identifier_pattern = r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+"
    for key, value in (
        ("GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE", keychain_service),
        ("GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER", background_session),
    ):
        if not re.fullmatch(identifier_pattern, value) or "$(" in value:
            raise ValueError(f"{key} must be a resolved reverse-DNS identifier.")
    if keychain_service == STANDALONE_KEYCHAIN_SERVICE:
        raise ValueError("Ghif and standalone Keychain services must be different.")
    if background_session == STANDALONE_BACKGROUND_SESSION:
        raise ValueError("Ghif and standalone background URLSession identifiers must be different.")

    if mode not in {"test", "provided"}:
        raise ValueError("GHIF_BRAND_ASSETS_MODE must be 'test' or 'provided'.")

    brand_id = environment.get("GHIF_BRAND_ID", "ghif").strip()
    if brand_id != "ghif":
        raise ValueError("GHIF_BRAND_ID must be ghif.")
    profile_keys = (
        "GHIF_BRAND_PROFILE_REVISION",
        "GHIF_BRAND_PROFILE_SOURCE_COMMIT",
        "GHIF_BRAND_PROFILE_SHA256",
        "GHIF_BRAND_ARCHIVE_SHA256",
        "GHIF_BRAND_ON_PRIMARY_HEX",
        "GHIF_BRAND_SECONDARY_HEX",
    )
    profile_values = {key: environment.get(key, "").strip() for key in profile_keys}
    if any(profile_values.values()):
        missing_profile = [key for key, value in profile_values.items() if not value]
        if missing_profile:
            raise ValueError("Incomplete pinned brand profile metadata: " + ", ".join(missing_profile))
        if mode != "provided":
            raise ValueError("Pinned brand profiles must use GHIF_BRAND_ASSETS_MODE=provided.")
        if not re.fullmatch(r"[0-9]{4}\.[0-9]{2}\.[1-9][0-9]*", profile_values["GHIF_BRAND_PROFILE_REVISION"]):
            raise ValueError("GHIF_BRAND_PROFILE_REVISION must use YYYY.MM.N.")
        if not re.fullmatch(r"[0-9a-f]{40}", profile_values["GHIF_BRAND_PROFILE_SOURCE_COMMIT"]):
            raise ValueError("GHIF_BRAND_PROFILE_SOURCE_COMMIT must be a full lowercase commit SHA.")
        for key in ("GHIF_BRAND_PROFILE_SHA256", "GHIF_BRAND_ARCHIVE_SHA256"):
            if not re.fullmatch(r"[0-9a-f]{64}", profile_values[key]):
                raise ValueError(f"{key} must be lowercase SHA-256 hex.")
        for key in ("GHIF_BRAND_ON_PRIMARY_HEX", "GHIF_BRAND_SECONDARY_HEX"):
            if not re.fullmatch(r"#[0-9A-Fa-f]{6}", profile_values[key]):
                raise ValueError(f"{key} must use #RRGGBB format.")
        api_url = environment.get("GHIF_API_BASE_URL", "").strip()
        client_id = environment.get("GHIF_CLIENT_ID", "").strip()
        if bool(api_url) != bool(client_id):
            raise ValueError("GHIF_API_BASE_URL and GHIF_CLIENT_ID must be supplied together.")
        if api_url:
            from urllib.parse import urlsplit
            parsed = urlsplit(api_url)
            allow_local_http = environment.get("GHIF_API_ALLOW_LOCAL_HTTP", "false").strip().lower()
            if allow_local_http not in {"true", "false"}:
                raise ValueError("GHIF_API_ALLOW_LOCAL_HTTP must be true or false.")
            local_loopback = parsed.hostname in {"localhost", "127.0.0.1", "::1"}
            secure_scheme = parsed.scheme == "https" or (
                allow_local_http == "true" and parsed.scheme == "http" and local_loopback
            )
            if not secure_scheme or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment or "$(" in api_url:
                raise ValueError("GHIF_API_BASE_URL must be HTTPS, except for explicitly enabled simulator loopback HTTP, and must not contain credentials, build-setting syntax, query or fragment.")
            try:
                parsed.port
            except ValueError as error:
                raise ValueError("GHIF_API_BASE_URL contains an invalid port.") from error
            if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}", client_id):
                raise ValueError("GHIF_CLIENT_ID contains unsupported characters.")

    resources = repository_root / "Apps" / "Ghif" / "Resources"
    catalog = resources / "BrandAssets.xcassets"
    marker = resources / ".ghif-test-brand-assets"
    iconset = catalog / "GhifAppIcon.appiconset"
    iconset_manifest = iconset / "Contents.json"
    if not catalog.is_dir() or not iconset_manifest.is_file():
        raise ValueError(
            "Ghif brand assets are missing. Supply BrandAssets.xcassets/GhifAppIcon.appiconset."
        )

    try:
        manifest = json.loads(iconset_manifest.read_text(encoding="utf-8"))
        images = manifest["images"]
        icon = next(item for item in images if item.get("idiom") == "universal")
        icon_path = iconset / icon["filename"]
        width, height = _png_dimensions(icon_path)
    except (OSError, KeyError, StopIteration, TypeError, json.JSONDecodeError) as error:
        raise ValueError(f"Ghif app icon asset catalog is invalid: {error}") from error

    if (width, height) != (1024, 1024):
        raise ValueError("Ghif universal app icon must be an opaque 1024x1024 PNG.")
    if mode == "test":
        if environment.get("GHIF_ALLOW_TEST_BRANDING", "").lower() != "true":
            raise ValueError("Test branding is allowed only when GHIF_ALLOW_TEST_BRANDING=true.")
        if any(".test" not in value for value in (bundle_id, app_group, keychain_service, background_session)):
            raise ValueError("Test branding requires test-only bundle, App Group, Keychain and background-session identifiers.")
    else:
        if marker.exists():
            raise ValueError("CI test branding fixture cannot be used for a provided/production build.")
        identifiers = (bundle_id, app_group, keychain_service, background_session)
        if any("example" in value.lower() or ".test" in value for value in identifiers):
            raise ValueError("Provided Ghif builds cannot use example/test identifiers.")


def main() -> int:
    root = Path(__file__).resolve().parents[2]
    try:
        validate_configuration(os.environ, root)
    except ValueError as error:
        print(f"Ghif build configuration error: {error}", file=sys.stderr)
        return 2
    print("Ghif build configuration and app icon inputs are valid.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

from __future__ import annotations

import hashlib
import json
import os
import stat
import sys
import tempfile
import unittest
import zipfile
import zlib
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "ios"))

import build_ghif_from_profile as profile_builder
import validate_ghif_build_config as build_config


SOURCE_COMMIT = "a" * 40
PROFILE_PATH = "profiles/ghif.json"
CATALOG_PATH = "ios/BrandAssets.xcassets"


def png_image(width: int = 1024, height: int = 1024, *, transparency: bool = False, corrupt_crc: bool = False) -> bytes:
    def chunk(name: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(name + payload) & 0xFFFFFFFF
        if corrupt_crc and name == b"IHDR":
            crc ^= 1
        return len(payload).to_bytes(4, "big") + name + payload + crc.to_bytes(4, "big")

    ihdr = (
        width.to_bytes(4, "big")
        + height.to_bytes(4, "big")
        + bytes((8, 2, 0, 0, 0))
    )
    scanline = b"\x00" + bytes(width * 3)
    image_data = zlib.compress(scanline * height)
    parts = [b"\x89PNG\r\n\x1a\n", chunk(b"IHDR", ihdr)]
    if transparency:
        parts.append(chunk(b"tRNS", b"\x00\x00\x00\x00\x00\x00"))
    parts.extend((chunk(b"IDAT", image_data), chunk(b"IEND", b"")))
    return b"".join(parts)


def asset_archive(entries: dict[str, bytes] | None = None, *, icon_png: bytes | None = None) -> bytes:
    if entries is None:
        entries = {
            f"{CATALOG_PATH}/Contents.json": json.dumps({"info": {"author": "xcode", "version": 1}}).encode(),
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/Contents.json": json.dumps({
                "images": [{
                    "filename": "GhifAppIcon.png",
                    "idiom": "universal",
                    "platform": "ios",
                    "size": "1024x1024",
                }],
                "info": {"author": "xcode", "version": 1},
            }).encode(),
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/GhifAppIcon.png": icon_png or png_image(),
        }
    from io import BytesIO
    buffer = BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for name in sorted(entries, key=lambda value: value.encode("utf-8")):
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | 0o644) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, entries[name])
    return buffer.getvalue()


def valid_profile(archive: bytes | None = None) -> dict:
    archive = archive or asset_archive()
    return {
        "schemaVersion": "ghif.brand-profile/v1",
        "profileRevision": "2026.12.1",
        "brandId": "ghif",
        "displayName": "Ghif CI",
        "platforms": {
            "android": {"applicationId": "com.ghif.android"},
            "ios": {
                "bundleIdentifier": "com.ghif.ios",
                "appGroupIdentifier": "group.com.ghif.ios",
                "keychainService": "com.ghif.ios.keychain",
                "backgroundSessionIdentifier": "com.ghif.ios.background",
            },
        },
        "palette": {
            "primary": "#123456",
            "onPrimary": "#FFFFFF",
            "secondary": "#ABCDEF",
        },
        "assets": {
            "android": {
                "archivePath": "assets/android.zip",
                "resourceDirectory": "app/src/ghif/res",
                "sha256": "a" * 64,
            },
            "ios": {
                "archivePath": "assets/ios.zip",
                "assetCatalogPath": CATALOG_PATH,
                "sha256": hashlib.sha256(archive).hexdigest(),
            },
        },
        "runtime": {
            "ghifApiBaseUrl": "https://api.ghif.invalid/v1",
            "ghifClientId": "ios-ci",
        },
        "features": {
            "identityDevice": False,
            "telemetry": False,
            "push": False,
            "remoteVault": {"enabled": False},
        },
    }


class GhifProfileValidationTests(unittest.TestCase):
    def test_complete_profile_is_accepted(self) -> None:
        profile = profile_builder.validate_profile(valid_profile())
        self.assertEqual(profile["brandId"], "ghif")
        self.assertEqual(profile["platforms"]["ios"]["bundleIdentifier"], "com.ghif.ios")

    def test_unknown_fields_are_rejected(self) -> None:
        profile = valid_profile()
        profile["unexpected"] = True
        with self.assertRaisesRegex(profile_builder.ProfileError, "unknown fields"):
            profile_builder.validate_profile(profile)

    def test_duplicate_json_keys_are_rejected(self) -> None:
        with self.assertRaisesRegex(profile_builder.ProfileError, "duplicate JSON key"):
            profile_builder.parse_json_strict(b'{"brandId":"ghif","brandId":"other"}', "profile")

    def test_non_finite_json_numbers_are_rejected(self) -> None:
        with self.assertRaisesRegex(profile_builder.ProfileError, "non-finite"):
            profile_builder.parse_json_strict(b'{"value":NaN}', "profile")

    def test_invalid_profile_revision_is_rejected(self) -> None:
        profile = valid_profile()
        profile["profileRevision"] = "latest"
        with self.assertRaisesRegex(profile_builder.ProfileError, "YYYY.MM.N"):
            profile_builder.validate_profile(profile)

    def test_profile_revision_rejects_out_of_range_month(self) -> None:
        profile = valid_profile()
        profile["profileRevision"] = "2026.13.1"
        with self.assertRaisesRegex(profile_builder.ProfileError, "YYYY.MM.N"):
            profile_builder.validate_profile(profile)

    def test_reverse_dns_identifiers_reject_empty_segments(self) -> None:
        profile = valid_profile()
        profile["platforms"]["ios"]["bundleIdentifier"] = "com..ghif"
        with self.assertRaisesRegex(profile_builder.ProfileError, "reverse-DNS identifier"):
            profile_builder.validate_profile(profile)

    def test_display_name_rejects_xcode_setting_expansion(self) -> None:
        profile = valid_profile()
        profile["displayName"] = "$(PRODUCT_NAME)"
        with self.assertRaisesRegex(profile_builder.ProfileError, "build-setting expansion"):
            profile_builder.validate_profile(profile)

    def test_runtime_url_rejects_xcode_setting_expansion(self) -> None:
        profile = valid_profile()
        profile["runtime"]["ghifApiBaseUrl"] = "https://api.ghif.invalid/$(PRODUCT_NAME)"
        with self.assertRaisesRegex(profile_builder.ProfileError, "literal HTTPS"):
            profile_builder.validate_profile(profile)

    def test_runtime_url_rejects_invalid_port(self) -> None:
        profile = valid_profile()
        profile["runtime"]["ghifApiBaseUrl"] = "https://api.ghif.invalid:99999/v1"
        with self.assertRaisesRegex(profile_builder.ProfileError, "invalid port"):
            profile_builder.validate_profile(profile)

    def test_standalone_identifiers_are_rejected(self) -> None:
        profile = valid_profile()
        profile["platforms"]["ios"]["bundleIdentifier"] = "com.mojtabaarvin.callrecorder"
        with self.assertRaisesRegex(profile_builder.ProfileError, "isolated"):
            profile_builder.validate_profile(profile)

    def test_feature_flags_fail_closed(self) -> None:
        for feature in ("identityDevice", "telemetry", "push"):
            profile = valid_profile()
            profile["features"][feature] = True
            with self.subTest(feature=feature), self.assertRaises(profile_builder.ProfileError):
                profile_builder.validate_profile(profile)
        profile = valid_profile()
        profile["features"]["remoteVault"]["enabled"] = True
        with self.assertRaisesRegex(profile_builder.ProfileError, "backup/restore"):
            profile_builder.validate_profile(profile)

    def test_runtime_fields_must_be_supplied_together(self) -> None:
        profile = valid_profile()
        profile["runtime"].pop("ghifClientId")
        with self.assertRaisesRegex(profile_builder.ProfileError, "supplied together"):
            profile_builder.validate_profile(profile)

    def test_profile_requires_safe_ios_asset_catalog_path(self) -> None:
        profile = valid_profile()
        profile["assets"]["ios"]["assetCatalogPath"] = "../outside.xcassets"
        with self.assertRaisesRegex(profile_builder.ProfileError, "unsafe path"):
            profile_builder.validate_profile(profile)

    def test_commit_and_profile_paths_are_pinned(self) -> None:
        with self.assertRaisesRegex(profile_builder.ProfileError, "full lowercase 40-character SHA"):
            profile_builder.raw_url("mojtaba-arvin/ghif", "main", PROFILE_PATH)
        with self.assertRaisesRegex(profile_builder.ProfileError, "unsafe path"):
            profile_builder.raw_url("mojtaba-arvin/ghif", SOURCE_COMMIT, "../profile.json")


class GhifAssetArchiveTests(unittest.TestCase):
    def test_valid_archive_is_extracted_and_icon_verified(self) -> None:
        archive = asset_archive()
        expected = hashlib.sha256(archive).hexdigest()
        with tempfile.TemporaryDirectory() as temporary:
            destination = Path(temporary) / "extract"
            catalog = profile_builder.verify_and_extract_archive(archive, expected, CATALOG_PATH, destination)
            self.assertTrue((catalog / "GhifAppIcon.appiconset" / "GhifAppIcon.png").is_file())

    def test_archive_digest_mismatch_is_rejected_before_extraction(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            destination = Path(temporary) / "extract"
            with self.assertRaisesRegex(profile_builder.ProfileError, "SHA-256"):
                profile_builder.verify_and_extract_archive(asset_archive(), "0" * 64, CATALOG_PATH, destination)
            self.assertFalse(destination.exists())

    def test_path_traversal_is_rejected(self) -> None:
        archive = asset_archive({
            f"{CATALOG_PATH}/Contents.json": b'{"info":{"author":"xcode","version":1}}',
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/Contents.json": b'{"images":[],"info":{"author":"xcode","version":1}}',
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/GhifAppIcon.png": png_image(),
            f"{CATALOG_PATH}/../../escape.txt": b"no",
        })
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaises(profile_builder.ProfileError):
                profile_builder.verify_and_extract_archive(archive, hashlib.sha256(archive).hexdigest(), CATALOG_PATH, Path(temporary) / "extract")

    def test_files_outside_declared_catalog_are_rejected(self) -> None:
        archive = asset_archive({
            f"{CATALOG_PATH}/Contents.json": b'{"info":{"author":"xcode","version":1}}',
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/Contents.json": b'{"images":[],"info":{"author":"xcode","version":1}}',
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/GhifAppIcon.png": png_image(),
            "unrelated.txt": b"no",
        })
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(profile_builder.ProfileError, "outside"):
                profile_builder.verify_and_extract_archive(archive, hashlib.sha256(archive).hexdigest(), CATALOG_PATH, Path(temporary) / "extract")

    def test_png_chunk_crc_is_verified(self) -> None:
        archive = asset_archive(icon_png=png_image(corrupt_crc=True))
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(profile_builder.ProfileError, "chunk CRC"):
                profile_builder.verify_and_extract_archive(
                    archive,
                    hashlib.sha256(archive).hexdigest(),
                    CATALOG_PATH,
                    Path(temporary) / "extract",
                )

    def test_transparency_chunk_is_rejected(self) -> None:
        archive = asset_archive(icon_png=png_image(transparency=True))
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(profile_builder.ProfileError, "tRNS transparency"):
                profile_builder.verify_and_extract_archive(
                    archive,
                    hashlib.sha256(archive).hexdigest(),
                    CATALOG_PATH,
                    Path(temporary) / "extract",
                )

    def test_invalid_icon_dimensions_are_rejected(self) -> None:
        archive = asset_archive({
            f"{CATALOG_PATH}/Contents.json": b'{"info":{"author":"xcode","version":1}}',
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/Contents.json": json.dumps({
                "images": [{"filename": "GhifAppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
                "info": {"author": "xcode", "version": 1},
            }).encode(),
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/GhifAppIcon.png": png_image(512, 512),
        })
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(profile_builder.ProfileError, "opaque 1024x1024"):
                profile_builder.verify_and_extract_archive(archive, hashlib.sha256(archive).hexdigest(), CATALOG_PATH, Path(temporary) / "extract")

    def test_test_fixture_marker_is_rejected(self) -> None:
        archive = asset_archive({
            f"{CATALOG_PATH}/.ghif-test-brand-assets": b"test-only",
            f"{CATALOG_PATH}/Contents.json": b'{"info":{"author":"xcode","version":1}}',
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/Contents.json": json.dumps({
                "images": [{"filename": "GhifAppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
                "info": {"author": "xcode", "version": 1},
            }).encode(),
            f"{CATALOG_PATH}/GhifAppIcon.appiconset/GhifAppIcon.png": png_image(),
        })
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(profile_builder.ProfileError, "test-only"):
                profile_builder.verify_and_extract_archive(archive, hashlib.sha256(archive).hexdigest(), CATALOG_PATH, Path(temporary) / "extract")


class GhifProfileBuildTests(unittest.TestCase):
    def test_pinned_fetch_rejects_same_host_redirect_to_another_commit(self) -> None:
        pinned_url = profile_builder.raw_url("mojtaba-arvin/ghif", SOURCE_COMMIT, PROFILE_PATH)

        class RedirectedResponse:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return None

            def geturl(self):
                return pinned_url.replace(SOURCE_COMMIT, "b" * 40)

            def read(self, limit):
                raise AssertionError("redirected content must not be read")

        with self.assertRaisesRegex(profile_builder.ProfileError, "pinned immutable URL"):
            profile_builder.fetch_pinned_file(
                pinned_url,
                profile_builder.MAX_PROFILE_BYTES,
                "brand profile",
                opener=lambda request, timeout: RedirectedResponse(),
            )

    def test_pinned_fetch_accepts_the_exact_immutable_url(self) -> None:
        pinned_url = profile_builder.raw_url("mojtaba-arvin/ghif", SOURCE_COMMIT, PROFILE_PATH)

        class PinnedResponse:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return None

            def geturl(self):
                return pinned_url

            def read(self, limit):
                return b"profile"

        result = profile_builder.fetch_pinned_file(
            pinned_url,
            profile_builder.MAX_PROFILE_BYTES,
            "brand profile",
            opener=lambda request, timeout: PinnedResponse(),
        )
        self.assertEqual(result, b"profile")

    def test_prepare_and_build_fetches_profile_and_archive_from_same_commit(self) -> None:
        archive = asset_archive()
        profile = valid_profile(archive)
        profile_bytes = json.dumps(profile, separators=(",", ":")).encode()
        requested_urls: list[str] = []
        def fetcher(url: str, limit: int, label: str) -> bytes:
            requested_urls.append(url)
            if url.endswith("/" + PROFILE_PATH):
                return profile_bytes
            if url.endswith("/assets/ios.zip"):
                return archive
            self.fail(f"unexpected pinned URL: {url}")
        captured: dict[str, object] = {}
        def runner(command, cwd, env, check):
            captured.update({"command": command, "cwd": cwd, "env": env, "check": check})
            return SimpleNamespace(returncode=0)
        with tempfile.TemporaryDirectory() as temporary:
            repo_root = Path(temporary)
            profile_builder.prepare_and_build(
                "mojtaba-arvin/ghif",
                SOURCE_COMMIT,
                PROFILE_PATH,
                repo_root,
                fetcher=fetcher,
                runner=runner,
            )
            destination = repo_root / profile_builder.IOS_ASSET_DESTINATION
            self.assertFalse(destination.exists())
        self.assertEqual(len(requested_urls), 2)
        self.assertTrue(all(SOURCE_COMMIT in url for url in requested_urls))
        self.assertEqual(captured["command"], ["bash", "scripts/ios/build_ghif_simulator.sh"])
        env = captured["env"]
        self.assertEqual(env["GHIF_BRAND_ASSETS_MODE"], "provided")
        self.assertEqual(env["GHIF_BUNDLE_IDENTIFIER"], "com.ghif.ios")
        self.assertEqual(env["GHIF_BRAND_PROFILE_SOURCE_COMMIT"], SOURCE_COMMIT)
        self.assertEqual(env["GHIF_BRAND_ARCHIVE_SHA256"], hashlib.sha256(archive).hexdigest())
        self.assertEqual(env["GHIF_API_BASE_URL"], "https://api.ghif.invalid/v1")
        self.assertNotIn("GHIF_ALLOW_TEST_BRANDING", env)

    def test_existing_assets_are_never_overwritten(self) -> None:
        archive = asset_archive()
        profile_bytes = json.dumps(valid_profile(archive), separators=(",", ":")).encode()
        def fetcher(url: str, limit: int, label: str) -> bytes:
            return profile_bytes if url.endswith("/" + PROFILE_PATH) else archive
        with tempfile.TemporaryDirectory() as temporary:
            repo_root = Path(temporary)
            destination = repo_root / profile_builder.IOS_ASSET_DESTINATION
            destination.mkdir(parents=True)
            sentinel = destination / "owner-file"
            sentinel.write_text("preserve", encoding="utf-8")
            with self.assertRaisesRegex(profile_builder.ProfileError, "overwrite"):
                profile_builder.prepare_and_build(
                    "mojtaba-arvin/ghif",
                    SOURCE_COMMIT,
                    PROFILE_PATH,
                    repo_root,
                    fetcher=fetcher,
                    runner=lambda *args, **kwargs: SimpleNamespace(returncode=0),
                )
            self.assertEqual(sentinel.read_text(encoding="utf-8"), "preserve")

    def test_existing_empty_asset_parent_is_preserved(self) -> None:
        archive = asset_archive()
        profile_bytes = json.dumps(valid_profile(archive), separators=(",", ":")).encode()
        def fetcher(url: str, limit: int, label: str) -> bytes:
            return profile_bytes if url.endswith("/" + PROFILE_PATH) else archive
        with tempfile.TemporaryDirectory() as temporary:
            repo_root = Path(temporary)
            parent = repo_root / profile_builder.IOS_ASSET_DESTINATION.parent
            parent.mkdir(parents=True)
            profile_builder.prepare_and_build(
                "mojtaba-arvin/ghif",
                SOURCE_COMMIT,
                PROFILE_PATH,
                repo_root,
                fetcher=fetcher,
                runner=lambda *args, **kwargs: SimpleNamespace(returncode=0),
            )
            self.assertTrue(parent.is_dir())
            self.assertEqual(list(parent.iterdir()), [])

    def test_symlinked_build_directory_is_rejected_before_fetch(self) -> None:
        with tempfile.TemporaryDirectory() as temporary, tempfile.TemporaryDirectory() as outside:
            repo_root = Path(temporary)
            (repo_root / "build").symlink_to(outside, target_is_directory=True)
            with self.assertRaisesRegex(profile_builder.ProfileError, "build directory"):
                profile_builder.prepare_and_build(
                    "mojtaba-arvin/ghif",
                    SOURCE_COMMIT,
                    PROFILE_PATH,
                    repo_root,
                    fetcher=lambda *args: self.fail("unsafe workspace must be rejected before fetch"),
                )
            self.assertEqual(list(Path(outside).iterdir()), [])

    def test_symlinked_asset_parent_is_rejected_before_fetch(self) -> None:
        with tempfile.TemporaryDirectory() as temporary, tempfile.TemporaryDirectory() as outside:
            repo_root = Path(temporary)
            parent = repo_root / "Apps" / "Ghif"
            parent.mkdir(parents=True)
            (parent / "Resources").symlink_to(outside, target_is_directory=True)
            with self.assertRaisesRegex(profile_builder.ProfileError, "symlink"):
                profile_builder.prepare_and_build(
                    "mojtaba-arvin/ghif",
                    SOURCE_COMMIT,
                    PROFILE_PATH,
                    repo_root,
                    fetcher=lambda *args: self.fail("unsafe destination must be rejected before fetch"),
                )
            self.assertEqual(list(Path(outside).iterdir()), [])

    def test_concurrent_destination_creation_is_never_removed(self) -> None:
        archive = asset_archive()
        profile_bytes = json.dumps(valid_profile(archive), separators=(",", ":")).encode()
        with tempfile.TemporaryDirectory() as temporary:
            repo_root = Path(temporary)
            destination = repo_root / profile_builder.IOS_ASSET_DESTINATION
            sentinel = destination / "owner-created.txt"

            def fetcher(url: str, limit: int, label: str) -> bytes:
                if url.endswith("/" + PROFILE_PATH):
                    return profile_bytes
                destination.mkdir(parents=True)
                sentinel.write_text("owner data", encoding="utf-8")
                return archive

            with self.assertRaisesRegex(profile_builder.ProfileError, "overwrite"):
                profile_builder.prepare_and_build(
                    "mojtaba-arvin/ghif",
                    SOURCE_COMMIT,
                    PROFILE_PATH,
                    repo_root,
                    fetcher=fetcher,
                    runner=lambda *args, **kwargs: SimpleNamespace(returncode=0),
                )
            self.assertEqual(sentinel.read_text(encoding="utf-8"), "owner data")

    def test_build_failure_cleans_temporary_brand_assets(self) -> None:
        archive = asset_archive()
        profile_bytes = json.dumps(valid_profile(archive), separators=(",", ":")).encode()
        def fetcher(url: str, limit: int, label: str) -> bytes:
            return profile_bytes if url.endswith("/" + PROFILE_PATH) else archive
        with tempfile.TemporaryDirectory() as temporary:
            repo_root = Path(temporary)
            with self.assertRaisesRegex(profile_builder.ProfileError, "exit code 1"):
                profile_builder.prepare_and_build(
                    "mojtaba-arvin/ghif",
                    SOURCE_COMMIT,
                    PROFILE_PATH,
                    repo_root,
                    fetcher=fetcher,
                    runner=lambda *args, **kwargs: SimpleNamespace(returncode=1),
                )
            self.assertFalse((repo_root / profile_builder.IOS_ASSET_DESTINATION).exists())


class GhifBuildMetadataTests(unittest.TestCase):
    def test_xcodegen_overlay_exposes_profile_provenance_to_app_and_extension(self) -> None:
        overlay = (ROOT / "project.ghif.yml").read_text(encoding="utf-8")
        build_script = (ROOT / "scripts/ios/build_ghif_simulator.sh").read_text(encoding="utf-8")
        for key in (
            "GHIF_BRAND_ID",
            "GHIF_BRAND_PROFILE_REVISION",
            "GHIF_BRAND_PROFILE_SOURCE_COMMIT",
            "GHIF_BRAND_PROFILE_SHA256",
            "GHIF_BRAND_ARCHIVE_SHA256",
            "GHIF_BRAND_ON_PRIMARY_HEX",
            "GHIF_BRAND_SECONDARY_HEX",
            "GHIF_API_BASE_URL",
            "GHIF_CLIENT_ID",
        ):
            with self.subTest(key=key):
                self.assertIn(key, overlay)
                self.assertIn(key, build_script)

    def test_pinned_profile_metadata_is_validated(self) -> None:
        archive = asset_archive()
        profile = valid_profile(archive)
        env = profile_builder.build_environment(
            profile,
            "b" * 64,
            SOURCE_COMMIT,
            hashlib.sha256(archive).hexdigest(),
        )
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            catalog = root / "Apps/Ghif/Resources/BrandAssets.xcassets"
            catalog.parent.mkdir(parents=True)
            extracted = profile_builder.verify_and_extract_archive(
                archive,
                hashlib.sha256(archive).hexdigest(),
                CATALOG_PATH,
                root / "extract",
            )
            import shutil
            shutil.copytree(extracted, catalog)
            build_config.validate_configuration(env, root)
            env["GHIF_BRAND_PROFILE_SOURCE_COMMIT"] = "not-a-sha"
            with self.assertRaisesRegex(ValueError, "full lowercase commit SHA"):
                build_config.validate_configuration(env, root)


if __name__ == "__main__":
    unittest.main()

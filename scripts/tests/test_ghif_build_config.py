from __future__ import annotations

import plistlib
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "ios"))

from create_test_ghif_assets import create_test_brand_assets
from validate_ghif_build_config import validate_configuration


def test_environment() -> dict[str, str]:
    return {
        "GHIF_BUNDLE_IDENTIFIER": "com.example.ghif.test",
        "GHIF_DISPLAY_NAME": "Ghif Test",
        "GHIF_APP_GROUP_IDENTIFIER": "group.com.example.ghif.test",
        "GHIF_ACCENT_COLOR_HEX": "#777777",
        "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE": "com.example.ghif.test.remote-vault",
        "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER": "com.example.ghif.test.remote-vault.uploads",
        "GHIF_BRAND_ASSETS_MODE": "test",
        "GHIF_ALLOW_TEST_BRANDING": "true",
    }


class GhifBuildConfigurationTests(unittest.TestCase):
    def test_test_configuration_and_generated_icon_are_valid(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            create_test_brand_assets(root)
            validate_configuration(test_environment(), root)

    def test_display_name_rejects_xcode_build_setting_expansion(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            environment = test_environment()
            environment["GHIF_DISPLAY_NAME"] = "$(PRODUCT_NAME)"
            with self.assertRaisesRegex(ValueError, "GHIF_DISPLAY_NAME"):
                validate_configuration(environment, Path(temporary))

    def test_local_simulator_api_is_valid_without_pinned_brand_profile(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            create_test_brand_assets(root)
            environment = test_environment()
            environment.update(
                {
                    "GHIF_API_BASE_URL": "http://127.0.0.1:8080",
                    "GHIF_CLIENT_ID": "ghif-ios-local",
                    "GHIF_API_ALLOW_LOCAL_HTTP": "true",
                }
            )
            validate_configuration(environment, root)

            environment["GHIF_API_BASE_URL"] = "http://api.ghif.invalid:8080"
            with self.assertRaisesRegex(ValueError, "GHIF_API_BASE_URL"):
                validate_configuration(environment, root)

            environment["GHIF_API_BASE_URL"] = "http://127.0.0.1:8080"
            environment["GHIF_CLIENT_ID"] = ""
            with self.assertRaisesRegex(ValueError, "supplied together"):
                validate_configuration(environment, root)

    def test_profile_api_url_rejects_invalid_port(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            environment = test_environment()
            environment.update(
                {
                    "GHIF_BRAND_ASSETS_MODE": "provided",
                    "GHIF_BUNDLE_IDENTIFIER": "com.ghif.ios",
                    "GHIF_APP_GROUP_IDENTIFIER": "group.com.ghif.ios",
                    "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE": "com.ghif.ios.keychain",
                    "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER": "com.ghif.ios.background",
                    "GHIF_BRAND_PROFILE_REVISION": "2026.12.1",
                    "GHIF_BRAND_PROFILE_SOURCE_COMMIT": "a" * 40,
                    "GHIF_BRAND_PROFILE_SHA256": "b" * 64,
                    "GHIF_BRAND_ARCHIVE_SHA256": "c" * 64,
                    "GHIF_BRAND_ON_PRIMARY_HEX": "#FFFFFF",
                    "GHIF_BRAND_SECONDARY_HEX": "#000000",
                    "GHIF_API_BASE_URL": "https://api.ghif.invalid:99999/v1",
                    "GHIF_CLIENT_ID": "ios-ci",
                }
            )
            with self.assertRaisesRegex(ValueError, "invalid port"):
                validate_configuration(environment, Path(temporary))


    def test_api_url_allows_only_explicit_simulator_loopback_http(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            create_test_brand_assets(root)
            (root / "Apps" / "Ghif" / "Resources" / ".ghif-test-brand-assets").unlink()
            environment = test_environment()
            environment.update(
                {
                    "GHIF_BRAND_ASSETS_MODE": "provided",
                    "GHIF_BUNDLE_IDENTIFIER": "com.ghif.ios",
                    "GHIF_APP_GROUP_IDENTIFIER": "group.com.ghif.ios",
                    "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE": "com.ghif.ios.keychain",
                    "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER": "com.ghif.ios.background",
                    "GHIF_BRAND_PROFILE_REVISION": "2026.12.1",
                    "GHIF_BRAND_PROFILE_SOURCE_COMMIT": "a" * 40,
                    "GHIF_BRAND_PROFILE_SHA256": "b" * 64,
                    "GHIF_BRAND_ARCHIVE_SHA256": "c" * 64,
                    "GHIF_BRAND_ON_PRIMARY_HEX": "#FFFFFF",
                    "GHIF_BRAND_SECONDARY_HEX": "#000000",
                    "GHIF_API_BASE_URL": "http://127.0.0.1:8080",
                    "GHIF_CLIENT_ID": "ios-ci",
                    "GHIF_API_ALLOW_LOCAL_HTTP": "true",
                }
            )
            validate_configuration(environment, root)

            environment["GHIF_API_BASE_URL"] = "http://api.ghif.invalid:8080"
            with self.assertRaisesRegex(ValueError, "GHIF_API_BASE_URL"):
                validate_configuration(environment, root)

            environment["GHIF_API_BASE_URL"] = "http://127.0.0.1:8080"
            environment["GHIF_API_ALLOW_LOCAL_HTTP"] = "false"
            with self.assertRaisesRegex(ValueError, "GHIF_API_BASE_URL"):
                validate_configuration(environment, root)

    def test_missing_identity_inputs_fail_clearly(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            environment = test_environment()
            del environment["GHIF_BUNDLE_IDENTIFIER"]
            with self.assertRaisesRegex(ValueError, "GHIF_BUNDLE_IDENTIFIER"):
                validate_configuration(environment, Path(temporary))

    def test_standalone_bundle_and_group_cannot_be_reused(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            create_test_brand_assets(root)
            environment = test_environment()
            environment["GHIF_BUNDLE_IDENTIFIER"] = "com.mojtabaarvin.callrecorder"
            with self.assertRaisesRegex(ValueError, "bundle identifiers"):
                validate_configuration(environment, root)

            environment = test_environment()
            environment["GHIF_APP_GROUP_IDENTIFIER"] = "group.com.mojtabaarvin.callrecorder"
            with self.assertRaisesRegex(ValueError, "App Group identifiers"):
                validate_configuration(environment, root)

    def test_app_group_and_remote_vault_namespaces_must_be_resolved_identifiers(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            create_test_brand_assets(root)

            environment = test_environment()
            environment["GHIF_APP_GROUP_IDENTIFIER"] = "group."
            with self.assertRaisesRegex(ValueError, "reverse-DNS identifier"):
                validate_configuration(environment, root)

            environment = test_environment()
            environment["GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE"] = "$(GHIF_KEYCHAIN_SERVICE)"
            with self.assertRaisesRegex(ValueError, "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE"):
                validate_configuration(environment, root)

            environment = test_environment()
            environment["GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER"] = "not-a-session-id"
            with self.assertRaisesRegex(ValueError, "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER"):
                validate_configuration(environment, root)

    def test_test_branding_requires_isolated_keychain_and_background_namespaces(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            create_test_brand_assets(root)
            environment = test_environment()
            environment["GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE"] = "com.example.ghif.remote-vault"
            with self.assertRaisesRegex(ValueError, "test-only bundle, App Group, Keychain and background-session"):
                validate_configuration(environment, root)

    def test_provided_branding_rejects_test_only_remote_vault_namespaces(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            create_test_brand_assets(root)
            marker = root / "Apps" / "Ghif" / "Resources" / ".ghif-test-brand-assets"
            marker.unlink()
            environment = test_environment()
            environment.update(
                {
                    "GHIF_BRAND_ASSETS_MODE": "provided",
                    "GHIF_BUNDLE_IDENTIFIER": "com.ghif.ios",
                    "GHIF_APP_GROUP_IDENTIFIER": "group.com.ghif.ios",
                    "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE": "com.ghif.ios.test.remote-vault",
                    "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER": "com.ghif.ios.test.remote-vault.uploads",
                }
            )
            with self.assertRaisesRegex(ValueError, "example/test identifiers"):
                validate_configuration(environment, root)

    def test_test_assets_are_never_accepted_as_provided_brand_assets(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            create_test_brand_assets(root)
            environment = test_environment()
            environment.update(
                {
                    "GHIF_BRAND_ASSETS_MODE": "provided",
                    "GHIF_BUNDLE_IDENTIFIER": "com.ghif.ios",
                    "GHIF_APP_GROUP_IDENTIFIER": "group.com.ghif.ios",
                    "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE": "com.ghif.ios.remote-vault",
                    "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER": "com.ghif.ios.remote-vault.uploads",
                }
            )
            with self.assertRaisesRegex(ValueError, "test branding fixture"):
                validate_configuration(environment, root)


    def test_generator_preserves_existing_complete_asset_catalog(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            catalog = create_test_brand_assets(root)
            icon = catalog / "GhifAppIcon.appiconset" / "GhifAppIcon.png"
            original = icon.read_bytes()
            marker = root / "Apps" / "Ghif" / "Resources" / ".ghif-test-brand-assets"
            marker.unlink()
            self.assertEqual(create_test_brand_assets(root), catalog)
            self.assertEqual(icon.read_bytes(), original)
            self.assertFalse(marker.exists())


    def test_project_declares_isolated_ghif_configurations_and_scheme(self) -> None:
        project = (ROOT / "project.yml").read_text(encoding="utf-8")
        self.assertIn("Ghif Debug: debug", project)
        self.assertIn("Ghif Release: release", project)
        self.assertEqual(project.count("MARKETING_VERSION: 0.1.0"), 2)
        self.assertEqual(project.count("CURRENT_PROJECT_VERSION: 1"), 2)
        wrapper = (ROOT / "scripts" / "ios" / "build_ghif_simulator.sh").read_text(encoding="utf-8")
        self.assertIn('assert_plist_value "$APP_INFO" CFBundleVersion "$CURRENT_PROJECT_VERSION"', wrapper)
        self.assertIn('assert_plist_value "$EXTENSION_INFO" CFBundleVersion "$CURRENT_PROJECT_VERSION"', wrapper)
        self.assertIn('assert_plist_value "$APP_INFO" CFBundleShortVersionString "$MARKETING_VERSION"', wrapper)
        self.assertIn('assert_plist_value "$EXTENSION_INFO" CFBundleShortVersionString "$MARKETING_VERSION"', wrapper)
        self.assertIn("  Ghif:\n", project)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: $(GHIF_BUNDLE_IDENTIFIER)", project)
        self.assertIn("path: Apps/CallRecorderApp/Resources/Info.plist", project)
        self.assertIn("path: Apps/ShareExtension/Resources/Info.plist", project)
        self.assertTrue((ROOT / "Apps" / "CallRecorderApp" / "Resources" / "Info.plist").is_file())
        self.assertTrue((ROOT / "Apps" / "ShareExtension" / "Resources" / "Info.plist").is_file())
        self.assertIn("CALLRECORDER_PRODUCT_VARIANT: ghif", project)
        self.assertIn("APP_PRODUCT_VARIANT: $(CALLRECORDER_PRODUCT_VARIANT)", project)
        self.assertIn("APP_GROUP_IDENTIFIER: $(GHIF_APP_GROUP_IDENTIFIER)", project)
        self.assertIn("APP_GROUP_IDENTIFIER: $(APP_GROUP_IDENTIFIER)", project)
        self.assertIn("CFBundleShortVersionString: $(MARKETING_VERSION)", project)
        self.assertIn("CFBundleVersion: $(CURRENT_PROJECT_VERSION)", project)
        self.assertIn("REMOTE_VAULT_KEYCHAIN_SERVICE: $(REMOTE_VAULT_KEYCHAIN_SERVICE)", project)
        self.assertIn("REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER: $(REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER)", project)
        self.assertIn("GHIF_ACCENT_COLOR_HEX: $(GHIF_ACCENT_COLOR_HEX)", project)
        self.assertIn("ASSETCATALOG_COMPILER_APPICON_NAME: GhifAppIcon", project)
        self.assertIn("path: project.ghif.yml", project)
        self.assertIn("enable: ${GHIF_BUILD_ENABLED}", project)
        ghif_project = (ROOT / "project.ghif.yml").read_text(encoding="utf-8")
        self.assertIn("GHIF_API_BASE_URL: $(GHIF_API_BASE_URL)", ghif_project)
        self.assertIn("GHIF_CLIENT_ID: $(GHIF_CLIENT_ID)", ghif_project)
        self.assertIn("Apps/Ghif/Resources/BrandAssets.xcassets", ghif_project)
        self.assertNotIn("Apps/Ghif/Resources/BrandAssets.xcassets", project)
        self.assertIn("GhifApp.entitlements", project)
        self.assertIn("GhifShareExtension.entitlements", project)
        app_entitlements = (ROOT / "Apps" / "CallRecorderApp" / "Resources" / "GhifApp.entitlements").read_text(encoding="utf-8")
        extension_entitlements = (ROOT / "Apps" / "ShareExtension" / "Resources" / "GhifShareExtension.entitlements").read_text(encoding="utf-8")
        self.assertIn("$(GHIF_APP_GROUP_IDENTIFIER)", app_entitlements)
        self.assertIn("$(GHIF_APP_GROUP_IDENTIFIER)", extension_entitlements)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: com.mojtabaarvin.callrecorder", project)
        self.assertIn("APP_GROUP_IDENTIFIER: group.com.mojtabaarvin.callrecorder", project)


    def test_release_preflight_builds_ghif_from_pinned_production_profile(self) -> None:
        workflow = (ROOT / ".github" / "workflows" / "release-preflight.yml").read_text(encoding="utf-8")
        self.assertNotIn("Prepare CI-only Ghif app icon fixture", workflow)
        self.assertIn("Build Ghif simulator configuration from canonical immutable profile", workflow)
        self.assertIn("scripts/ios/build_ghif_from_profile.py", workflow)
        self.assertIn("--repository mojtaba-arvin/ghif", workflow)
        self.assertIn("--commit 4eb74d58a70a7996153b8bffe8316c5f9430c0a7", workflow)
        self.assertIn("--profile-path docs/white-label/brand-profile.json", workflow)
        wrapper = (ROOT / "scripts" / "ios" / "build_ghif_simulator.sh").read_text(encoding="utf-8")
        self.assertIn("GHIF_BUILD_ENABLED=true xcodegen generate", wrapper)
        self.assertIn("matrix.device == 'iPhone 16'", workflow)
        local_runner = (ROOT / "scripts" / "ios" / "run_ghif_local_simulator.sh").read_text(encoding="utf-8")
        self.assertIn("com.example.ghif.local.test", local_runner)
        self.assertIn("http://127.0.0.1:8080", local_runner)


    def test_ghif_product_e2e_pins_immutable_images_to_the_checked_out_source(self) -> None:
        workflow = (ROOT / ".github" / "workflows" / "ghif-product-e2e.yml").read_text(encoding="utf-8")
        self.assertRegex(workflow, r"GHIF_SOURCE_SHA: [0-9a-f]{40}")
        self.assertRegex(
            workflow,
            r"GHIF_API_IMAGE: ghcr\.io/mojtaba-arvin/ghif-api@sha256:[0-9a-f]{64}",
        )
        self.assertRegex(
            workflow,
            r"GHIF_WORKER_IMAGE: ghcr\.io/mojtaba-arvin/ghif-worker@sha256:[0-9a-f]{64}",
        )
        self.assertIn("ref: ${{ env.GHIF_SOURCE_SHA }}", workflow)
        self.assertIn("docker image inspect", workflow)
        self.assertIn('org.opencontainers.image.revision', workflow)
        self.assertIn("scripts/product_dev.py up", workflow)
        self.assertIn('GHIF_PRODUCT_E2E: "1"', workflow)
        self.assertNotIn("content = content.replace(", workflow)

    def test_standalone_workflows_disable_optional_ghif_spec_include(self) -> None:
        for path in (
            ".github/workflows/ios-app.yml",
            ".github/workflows/ios-marketplace-archive.yml",
            ".github/workflows/release-preflight.yml",
            ".github/workflows/ios-device-release.yml",
        ):
            workflow = (ROOT / path).read_text(encoding="utf-8")
            self.assertIn("GHIF_BUILD_ENABLED=false xcodegen generate", workflow, path)


    def test_app_and_extension_info_plist_templates_are_valid(self) -> None:
        for path in (
            ROOT / "Apps" / "CallRecorderApp" / "Resources" / "Info.plist",
            ROOT / "Apps" / "ShareExtension" / "Resources" / "Info.plist",
        ):
            self.assertEqual(plistlib.loads(path.read_bytes()), {}, str(path))

    def test_runtime_namespaces_are_read_from_product_configuration(self) -> None:
        inbox = (ROOT / "Apps" / "Shared" / "ShareImportInbox.swift").read_text(encoding="utf-8")
        services = (ROOT / "Apps" / "CallRecorderApp" / "Sources" / "RemoteVaultAppServices.swift").read_text(encoding="utf-8")
        self.assertIn('infoDictionary["APP_GROUP_IDENTIFIER"]', inbox)
        self.assertIn('"REMOTE_VAULT_KEYCHAIN_SERVICE"', services)
        self.assertIn('"REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER"', services)

    def test_generator_refuses_to_overwrite_existing_brand_assets(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            catalog = root / "Apps" / "Ghif" / "Resources" / "BrandAssets.xcassets"
            catalog.mkdir(parents=True)
            with self.assertRaisesRegex(FileExistsError, "Refusing to overwrite"):
                create_test_brand_assets(root)


if __name__ == "__main__":
    unittest.main()

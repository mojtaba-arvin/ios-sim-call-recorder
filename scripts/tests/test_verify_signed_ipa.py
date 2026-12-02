from __future__ import annotations

import datetime as dt
import json
import tempfile
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ios"))

from verify_signed_ipa import VerificationError, _write_report, validate_signing_metadata


NOW = dt.datetime(2026, 12, 2, 12, 0, tzinfo=dt.timezone.utc)
TEAM = "A1B2C3D4E5"
BUNDLE = "com.mojtabaarvin.callrecorder"
FINGERPRINT = "a" * 64


def valid_fixtures() -> tuple[dict, dict, dict]:
    profile = {
        "CreationDate": NOW - dt.timedelta(days=30),
        "ExpirationDate": NOW + dt.timedelta(days=180),
        "TeamIdentifier": [TEAM],
        "ApplicationIdentifierPrefix": [TEAM],
        "Platform": ["iOS"],
        "DeveloperCertificates": [FINGERPRINT],
        "Entitlements": {
            "application-identifier": f"{TEAM}.{BUNDLE}",
            "com.apple.developer.team-identifier": TEAM,
            "get-task-allow": False,
            "keychain-access-groups": [f"{TEAM}.*"],
        },
    }
    certificate = {
        "not_before": NOW - dt.timedelta(days=60),
        "not_after": NOW + dt.timedelta(days=300),
        "team_id": TEAM,
        "common_name": "Apple Distribution: Example Company",
        "sha256_fingerprint": FINGERPRINT,
        "chain_valid": True,
    }
    entitlements = {
        "application-identifier": f"{TEAM}.{BUNDLE}",
        "com.apple.developer.team-identifier": TEAM,
        "get-task-allow": False,
        "keychain-access-groups": [f"{TEAM}.{BUNDLE}"],
    }
    return profile, certificate, entitlements


class SignedIPAVerifierFixtureTests(unittest.TestCase):
    def verify(self, profile=None, certificate=None, entitlements=None) -> None:
        base_profile, base_certificate, base_entitlements = valid_fixtures()
        validate_signing_metadata(
            profile if profile is not None else base_profile,
            certificate if certificate is not None else base_certificate,
            entitlements if entitlements is not None else base_entitlements,
            team_id=TEAM,
            bundle_id=BUNDLE,
            now=NOW,
        )

    def test_accepts_valid_distribution_certificate_profile_and_entitlements(self) -> None:
        self.verify()

    def test_rejects_expired_distribution_certificate(self) -> None:
        _, certificate, _ = valid_fixtures()
        certificate["not_after"] = NOW - dt.timedelta(seconds=1)
        with self.assertRaisesRegex(VerificationError, "certificate is not currently valid"):
            self.verify(certificate=certificate)

    def test_rejects_certificate_that_is_not_yet_valid(self) -> None:
        _, certificate, _ = valid_fixtures()
        certificate["not_before"] = NOW + dt.timedelta(seconds=1)
        with self.assertRaisesRegex(VerificationError, "certificate is not currently valid"):
            self.verify(certificate=certificate)

    def test_rejects_expired_provisioning_profile(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["ExpirationDate"] = NOW - dt.timedelta(seconds=1)
        with self.assertRaisesRegex(VerificationError, "profile is not currently valid"):
            self.verify(profile=profile)

    def test_rejects_profile_created_in_the_future(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["CreationDate"] = NOW + dt.timedelta(seconds=1)
        with self.assertRaisesRegex(VerificationError, "profile is not currently valid"):
            self.verify(profile=profile)

    def test_rejects_certificate_team_mismatch(self) -> None:
        _, certificate, _ = valid_fixtures()
        certificate["team_id"] = "Z9Y8X7W6V5"
        with self.assertRaisesRegex(VerificationError, "certificate Team ID"):
            self.verify(certificate=certificate)

    def test_rejects_provisioning_profile_team_mismatch(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["TeamIdentifier"] = ["Z9Y8X7W6V5"]
        with self.assertRaisesRegex(VerificationError, "profile Team ID"):
            self.verify(profile=profile)

    def test_rejects_profile_application_identifier_mismatch(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["Entitlements"]["application-identifier"] = f"{TEAM}.com.other.app"
        with self.assertRaisesRegex(VerificationError, "profile application identifier"):
            self.verify(profile=profile)

    def test_rejects_signed_entitlement_not_granted_by_profile(self) -> None:
        _, _, entitlements = valid_fixtures()
        entitlements["com.apple.developer.icloud-container-identifiers"] = ["iCloud.example"]
        with self.assertRaisesRegex(VerificationError, "not allowed by profile"):
            self.verify(entitlements=entitlements)

    def test_rejects_signed_entitlement_value_outside_profile_wildcard(self) -> None:
        _, _, entitlements = valid_fixtures()
        entitlements["keychain-access-groups"] = ["OTHERTEAM.com.example"]
        with self.assertRaisesRegex(VerificationError, "exceeds provisioning profile"):
            self.verify(entitlements=entitlements)

    def test_rejects_development_entitlement(self) -> None:
        _, _, entitlements = valid_fixtures()
        entitlements["get-task-allow"] = True
        with self.assertRaisesRegex(VerificationError, "not distribution-signed"):
            self.verify(entitlements=entitlements)

    def test_rejects_invalid_certificate_chain(self) -> None:
        _, certificate, _ = valid_fixtures()
        certificate["chain_valid"] = False
        with self.assertRaisesRegex(VerificationError, "chain validation failed"):
            self.verify(certificate=certificate)

    def test_rejects_certificate_not_embedded_in_profile(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["DeveloperCertificates"] = ["b" * 64]
        with self.assertRaisesRegex(VerificationError, "not listed in provisioning profile"):
            self.verify(profile=profile)

    def test_rejects_malformed_profile(self) -> None:
        profile, _, _ = valid_fixtures()
        del profile["ExpirationDate"]
        with self.assertRaisesRegex(VerificationError, "missing ExpirationDate"):
            self.verify(profile=profile)

    def test_rejects_malformed_certificate_metadata(self) -> None:
        _, certificate, _ = valid_fixtures()
        del certificate["sha256_fingerprint"]
        with self.assertRaisesRegex(VerificationError, "missing sha256_fingerprint"):
            self.verify(certificate=certificate)

    def test_rejects_non_distribution_certificate(self) -> None:
        _, certificate, _ = valid_fixtures()
        certificate["common_name"] = "Apple Development: Example Developer"
        with self.assertRaisesRegex(VerificationError, "not an Apple Distribution"):
            self.verify(certificate=certificate)


    def test_rejects_malformed_profile_validity_date(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["ExpirationDate"] = "not-a-date"
        with self.assertRaisesRegex(VerificationError, "validity date is malformed"):
            self.verify(profile=profile)

    def test_rejects_malformed_team_identifier_collection(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["TeamIdentifier"] = TEAM
        with self.assertRaisesRegex(VerificationError, "TeamIdentifier is malformed"):
            self.verify(profile=profile)

    def test_rejects_signed_app_identifier_mismatch(self) -> None:
        _, _, entitlements = valid_fixtures()
        entitlements["application-identifier"] = f"{TEAM}.com.other.app"
        with self.assertRaisesRegex(VerificationError, "signed app application identifier mismatch"):
            self.verify(entitlements=entitlements)

    def test_rejects_non_ios_profile(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["Platform"] = ["macOS"]
        with self.assertRaisesRegex(VerificationError, "not for iOS"):
            self.verify(profile=profile)


    def test_writes_parseable_sanitized_verification_report(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.json"
            _write_report(path, {"bundle_identifier": BUNDLE, "verified": True})
            self.assertEqual(
                json.loads(path.read_text(encoding="utf-8")),
                {"bundle_identifier": BUNDLE, "verified": True},
            )


    def test_signed_release_workflow_is_manual_only(self) -> None:
        root = Path(__file__).resolve().parents[2]
        workflow = (root / ".github/workflows/ios-device-release.yml").read_text(encoding="utf-8")
        self.assertIn("workflow_dispatch:", workflow)
        self.assertIn("if: github.ref == 'refs/heads/main'", workflow)
        self.assertNotIn("pull_request:", workflow)
        self.assertNotIn("push:", workflow)

    def test_release_workflow_requires_all_owner_secrets_before_archive(self) -> None:
        root = Path(__file__).resolve().parents[2]
        workflow = (root / ".github/workflows/ios-device-release.yml").read_text(encoding="utf-8")
        for secret in (
            "IOS_DISTRIBUTION_CERTIFICATE_BASE64",
            "IOS_DISTRIBUTION_CERTIFICATE_PASSWORD",
            "IOS_APP_STORE_PROFILE_BASE64",
            "IOS_TEAM_ID",
        ):
            self.assertIn(secret, workflow)
        self.assertLess(workflow.index("Validate signing inputs"), workflow.index("Archive for physical iOS devices"))
        self.assertIn("Configure IOS_DISTRIBUTION_CERTIFICATE_BASE64", workflow)

    def test_release_workflow_runs_preflight_and_post_export_verifier(self) -> None:
        root = Path(__file__).resolve().parents[2]
        workflow = (root / ".github/workflows/ios-device-release.yml").read_text(encoding="utf-8")
        verifier = (root / "scripts/ios/verify_signed_ipa.py").read_text(encoding="utf-8")
        self.assertIn("--profile", workflow)
        self.assertIn("--app", workflow)
        self.assertIn("--report-path", workflow)
        self.assertIn("security", verifier)
        self.assertIn("verify-cert", verifier)
        self.assertIn("codesign", verifier)
        self.assertIn("--deep", verifier)
        self.assertIn("--strict", verifier)
        self.assertIn("DeveloperCertificates", verifier)
        self.assertIn("ExpirationDate", verifier)

    def test_signed_artifact_contains_verification_report_and_checksum(self) -> None:
        root = Path(__file__).resolve().parents[2]
        workflow = (root / ".github/workflows/ios-device-release.yml").read_text(encoding="utf-8")
        self.assertIn("SIGNING-VERIFICATION.json", workflow)
        self.assertIn("BUILD-INFO.txt", workflow)
        self.assertIn("*.sha256", workflow)
        self.assertIn("*.ipa", workflow)

    def test_signing_material_cleanup_runs_even_after_failure(self) -> None:
        root = Path(__file__).resolve().parents[2]
        workflow = (root / ".github/workflows/ios-device-release.yml").read_text(encoding="utf-8")
        cleanup = workflow[workflow.index("      - name: Remove signing material"):]
        self.assertIn("if: always()", cleanup)
        for path in (
            "distribution.p12",
            "app-store.mobileprovision",
            "profile.plist",
            "apple-distribution.pem",
            "ios-release.keychain-db",
        ):
            self.assertIn(path, cleanup)

    def test_rejects_enterprise_or_ad_hoc_profile_for_app_store_connect(self) -> None:
        profile, _, _ = valid_fixtures()
        profile["ProvisionedDevices"] = ["device-udid"]
        with self.assertRaisesRegex(VerificationError, "device allowlist"):
            self.verify(profile=profile)


if __name__ == "__main__":
    unittest.main()

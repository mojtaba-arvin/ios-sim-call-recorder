from __future__ import annotations

import os
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from tools.twilio_live_acceptance import (
    HarnessError,
    _E164,
    _NoRedirectHandler,
    _S3OnlyRedirectHandler,
    _validate_media_url,
    _validate_staging_base_url,
    run,
)


class TwilioLiveHarnessTests(unittest.TestCase):
    def test_dry_run_is_inert_without_environment_or_network(self):
        with patch.dict(os.environ, {}, clear=True):
            result = run(SimpleNamespace(execute=False))
        self.assertEqual(result["status"], "dry-run")
        self.assertIn("No API request", result["message"])

    def test_e164_validation_accepts_international_numbers_only(self):
        self.assertTrue(_E164.fullmatch("+14155550123"))
        self.assertTrue(_E164.fullmatch("+442079460123"))
        self.assertFalse(_E164.fullmatch("4155550123"))
        self.assertFalse(_E164.fullmatch("+0123456789"))
        self.assertFalse(_E164.fullmatch("+14155550123456789"))

    def test_media_url_requires_https_aws_s3_endpoint(self):
        _validate_media_url("https://bucket.s3.us-east-1.amazonaws.com/object?signature=redacted")
        _validate_media_url("https://s3.amazonaws.com/bucket/object?signature=redacted")
        _validate_media_url("https://bucket.s3.dualstack.eu-central-1.amazonaws.com/object")
        _validate_media_url("https://bucket.s3-accelerate.amazonaws.com/object")
        for url in (
            "http://bucket.s3.us-east-1.amazonaws.com/object",
            "https://example.com/object",
            "https://bucket.s3.us-east-1.amazonaws.com.evil.example/object",
            "https://s3.attacker.amazonaws.com/object",
            "https://bucket.s3.attacker.amazonaws.com/object",
            "https://bucket.s3-control.us-east-1.amazonaws.com/object",
            "https://user:pass@bucket.s3.us-east-1.amazonaws.com/object",
            "https://bucket.s3.us-east-1.amazonaws.com:8443/object",
            "https://bucket.s3.us-east-1.amazonaws.com/object#fragment",
        ):
            with self.subTest(url=url), self.assertRaises(HarnessError):
                _validate_media_url(url)

    def test_authenticated_api_redirects_are_never_followed(self):
        handler = _NoRedirectHandler()
        redirected = handler.redirect_request(
            None, None, 302, "Found", {}, "https://attacker.example.test/collect"
        )
        self.assertIsNone(redirected)

    def test_media_redirect_rejects_non_s3_or_downgrade_targets(self):
        handler = _S3OnlyRedirectHandler()
        for target in (
            "http://bucket.s3.us-east-1.amazonaws.com/object",
            "https://example.com/object",
        ):
            with self.subTest(target=target), self.assertRaises(HarnessError):
                handler.redirect_request(None, None, 302, "Found", {}, target)

    def test_live_execution_requires_explicit_staging_approval(self):
        with patch.dict(os.environ, {"BRIDGE_ENVIRONMENT": "production"}, clear=True):
            with self.assertRaisesRegex(HarnessError, "staging"):
                run(SimpleNamespace(execute=True, timeout_seconds=900, expect_state="completed"))

    def test_staging_api_origin_must_exactly_match_approved_staging_host(self):
        _validate_staging_base_url("https://bridge-staging.example.test", "bridge-staging.example.test")
        _validate_staging_base_url("https://api.staging.example.test/", "api.staging.example.test")

    def test_staging_api_origin_rejects_unapproved_hosts_and_url_components(self):
        invalid = (
            ("https://staging.attacker.example.test", "staging.example.test"),
            ("https://staging.example.test.evil.example", "staging.example.test"),
            ("https://production.example.test", "production.example.test"),
            ("https://staging-prod.example.test", "staging-prod.example.test"),
            ("http://staging.example.test", "staging.example.test"),
            ("https://user:pass@staging.example.test", "staging.example.test"),
            ("https://staging.example.test:8443", "staging.example.test"),
            ("https://staging.example.test/path", "staging.example.test"),
            ("https://staging.example.test?next=evil", "staging.example.test"),
            ("https://staging.example.test#fragment", "staging.example.test"),
        )
        for base_url, expected_host in invalid:
            with self.subTest(base_url=base_url), self.assertRaises(HarnessError):
                _validate_staging_base_url(base_url, expected_host)

    def test_live_execution_requires_approved_staging_hostname(self):
        with patch.dict(os.environ, {
            "BRIDGE_ENVIRONMENT": "staging",
            "TWILIO_LIVE_TEST_APPROVED": "true",
            "BRIDGE_BASE_URL": "https://staging.attacker.example.test",
            "BRIDGE_STAGING_HOST": "staging.example.test",
        }, clear=True):
            with self.assertRaisesRegex(HarnessError, "exactly match"):
                run(SimpleNamespace(execute=True, timeout_seconds=900, expect_state="completed"))

    def test_live_execution_requires_separate_approval_flag(self):
        with patch.dict(os.environ, {
            "BRIDGE_ENVIRONMENT": "staging",
            "TWILIO_LIVE_TEST_APPROVED": "false",
        }, clear=True):
            with self.assertRaisesRegex(HarnessError, "TWILIO_LIVE_TEST_APPROVED"):
                run(SimpleNamespace(execute=True, timeout_seconds=900, expect_state="completed"))


if __name__ == "__main__":
    unittest.main()

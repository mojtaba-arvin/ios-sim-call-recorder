from __future__ import annotations

import os
import unittest
from unittest.mock import patch

from bridge_core.config import (
    bounded_float_from_env,
    twilio_api_credentials_from_env,
    twilio_auth_tokens_from_env,
)


class BoundedFloatFromEnvTests(unittest.TestCase):
    def test_uses_default_when_setting_is_absent(self):
        with patch.dict(os.environ, {}, clear=True):
            self.assertEqual(
                bounded_float_from_env(
                    "TWILIO_REQUEST_TIMEOUT_SECONDS",
                    10.0,
                    minimum=1.0,
                    maximum=12.0,
                ),
                10.0,
            )

    def test_reads_valid_override(self):
        with patch.dict(os.environ, {"TWILIO_REQUEST_TIMEOUT_SECONDS": "4.5"}, clear=True):
            self.assertEqual(
                bounded_float_from_env(
                    "TWILIO_REQUEST_TIMEOUT_SECONDS",
                    10.0,
                    minimum=1.0,
                    maximum=12.0,
                ),
                4.5,
            )

    def test_requires_a_dedicated_twilio_api_key_pair(self):
        with patch.dict(
            os.environ,
            {"TWILIO_API_KEY": "SKsynthetic", "TWILIO_API_SECRET": "synthetic-secret"},
            clear=True,
        ):
            self.assertEqual(
                twilio_api_credentials_from_env(),
                ("SKsynthetic", "synthetic-secret"),
            )
        with patch.dict(os.environ, {"TWILIO_API_KEY": "SKsynthetic"}, clear=True):
            with self.assertRaises(RuntimeError):
                twilio_api_credentials_from_env()

    def test_reads_single_legacy_auth_token(self):
        with patch.dict(os.environ, {"TWILIO_AUTH_TOKEN": "synthetic-old-token"}, clear=True):
            self.assertEqual(twilio_auth_tokens_from_env(), ("synthetic-old-token",))

    def test_reads_overlapping_auth_tokens_from_json_array(self):
        with patch.dict(
            os.environ,
            {"TWILIO_AUTH_TOKENS_JSON": '["synthetic-old-token", "synthetic-new-token"]'},
            clear=True,
        ):
            self.assertEqual(
                twilio_auth_tokens_from_env(),
                ("synthetic-old-token", "synthetic-new-token"),
            )

    def test_rejects_malformed_empty_and_duplicate_auth_token_sets(self):
        invalid_values = (
            "not-json",
            "[]",
            '["one", " "]',
            '["same", "same"]',
            '["one", "two", "three"]',
        )
        for raw in invalid_values:
            with self.subTest(value=raw):
                with patch.dict(os.environ, {"TWILIO_AUTH_TOKENS_JSON": raw}, clear=True):
                    with self.assertRaises(RuntimeError):
                        twilio_auth_tokens_from_env()

    def test_rejects_non_numeric_and_out_of_range_values(self):
        for raw in ("not-a-number", "0.9", "12.1", "nan", "inf"):
            with self.subTest(value=raw):
                with patch.dict(os.environ, {"TWILIO_REQUEST_TIMEOUT_SECONDS": raw}, clear=True):
                    with self.assertRaises(RuntimeError):
                        bounded_float_from_env(
                            "TWILIO_REQUEST_TIMEOUT_SECONDS",
                            10.0,
                            minimum=1.0,
                            maximum=12.0,
                        )


if __name__ == "__main__":
    unittest.main()

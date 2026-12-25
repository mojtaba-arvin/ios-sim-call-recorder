from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class TwilioCredentialRotationContractTests(unittest.TestCase):
    def test_all_runtime_entrypoints_use_dedicated_rest_api_keys(self) -> None:
        for relative in (
            "backend/asgi.py",
            "backend/worker_main.py",
            "backend/retention_main.py",
        ):
            source = (ROOT / relative).read_text(encoding="utf-8")
            with self.subTest(entrypoint=relative):
                self.assertIn("twilio_api_credentials_from_env", source)
                self.assertNotIn("TWILIO_AUTH_TOKEN", source)

    def test_config_contract_separates_rest_and_webhook_credentials(self) -> None:
        source = (ROOT / "backend/bridge_core/config.py").read_text(encoding="utf-8")
        self.assertIn('os.environ.get("TWILIO_API_KEY"', source)
        self.assertIn('os.environ.get("TWILIO_API_SECRET"', source)
        self.assertIn('os.environ.get("TWILIO_AUTH_TOKENS_JSON"', source)
        self.assertIn("len(values) > 2", source)
        self.assertIn("TWILIO_AUTH_TOKEN", source)

    def test_ecs_uses_secret_json_key_references_without_secret_values(self) -> None:
        source = (ROOT / "infra/aws/main.tf").read_text(encoding="utf-8")
        for key in ("TWILIO_API_KEY", "TWILIO_API_SECRET"):
            self.assertIn(f'"{key}"', source)
        api_keys = source.split("api_provider_secret_keys = [", 1)[1].split("]", 1)[0]
        worker_keys = source.split("worker_provider_secret_keys = [", 1)[1].split("]", 1)[0]
        retention_keys = source.split("retention_provider_secret_keys = [", 1)[1].split("]", 1)[0]
        self.assertIn('"TWILIO_AUTH_TOKENS_JSON"', api_keys)
        self.assertNotIn('"TWILIO_AUTH_TOKENS_JSON"', worker_keys)
        self.assertNotIn('"TWILIO_AUTH_TOKENS_JSON"', retention_keys)
        for keys in (api_keys, worker_keys, retention_keys):
            self.assertIn('"TWILIO_API_KEY"', keys)
            self.assertIn('"TWILIO_API_SECRET"', keys)
        self.assertIn('valueFrom = "${var.application_secret_arn}:${key}::"', source)
        self.assertNotIn('resource "aws_secretsmanager_secret_version"', source)
        self.assertNotIn("secret_string =", source)

    def test_rotation_runbook_defines_policy_owners_emergency_and_rollback(self) -> None:
        runbook = (ROOT / "docs/operations/twilio-credential-rotation.md").read_text(encoding="utf-8")
        for required in (
            "90 days",
            "24 hours",
            "Twilio Account Administrator",
            "AWS Account Operator",
            "Service Maintainer",
            "Emergency revocation",
            "Rollback",
            "Issue #149",
            "sanitized evidence",
        ):
            with self.subTest(required=required):
                self.assertIn(required, runbook)

    def test_backend_readme_points_to_the_current_credential_contract(self) -> None:
        readme = (ROOT / "backend/README.md").read_text(encoding="utf-8")
        self.assertIn("TWILIO_API_KEY", readme)
        self.assertIn("TWILIO_API_SECRET", readme)
        self.assertIn("TWILIO_AUTH_TOKENS_JSON", readme)
        self.assertIn("Twilio credential rotation", readme)


if __name__ == "__main__":
    unittest.main()

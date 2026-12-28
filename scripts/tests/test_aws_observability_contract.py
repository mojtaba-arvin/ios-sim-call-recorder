from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class AWSObservabilityContractTests(unittest.TestCase):
    def setUp(self):
        self.terraform = (ROOT / "infra/aws/main.tf").read_text(encoding="utf-8")
        self.readme = (ROOT / "infra/aws/README.md").read_text(encoding="utf-8")
        self.api = (ROOT / "backend/bridge_core/http_api.py").read_text(encoding="utf-8")
        self.api_tests = (ROOT / "backend/tests/test_http_api.py").read_text(encoding="utf-8")
        self.worker = (ROOT / "backend/bridge_core/worker.py").read_text(encoding="utf-8")
        self.worker_tests = (ROOT / "backend/tests/test_worker.py").read_text(encoding="utf-8")

    def test_existing_outbox_worker_provider_and_retention_metrics_share_one_dashboard(self):
        for metric in (
            "PendingCommands",
            "LeasedCommands",
            "DeadLetterCommands",
            "ExpiredLeases",
            "OldestPendingAgeSeconds",
            "DeferredCommands",
            "ReconciliationRequired",
            "WorkerCycleFailures",
            "WorkerHeartbeat",
            "WebhookAccepted",
            "WebhookSignatureRejected",
            "WebhookRateLimited",
            "WebhookAccountScopeRejected",
            "WebhookAdmissionUnavailable",
            "WebhookInternalErrors",
            "RecordingIngestionRejected",
            "RecordingIngestionRetries",
            "RetentionCycleFailures",
            "RetentionDeleteRetries",
            "RetentionCycleCompleted",
        ):
            with self.subTest(metric=metric):
                self.assertIn(f'"{metric}"', self.terraform)
        self.assertEqual(self.terraform.count('resource "aws_cloudwatch_dashboard"'), 1)
        self.assertIn('resource "aws_cloudwatch_dashboard" "operations"', self.terraform)

    def test_api_admission_metrics_are_in_the_existing_dashboard(self):
        for metric in (
            "APIRateLimitAllowed",
            "APIRateLimitRejected",
            "APIRateLimitUnavailable",
            "APIAuthenticationRejected",
            "APIRequestFailures",
        ):
            with self.subTest(metric=metric):
                self.assertIn(f'name          = "{metric}"', self.terraform)
                self.assertIn(f'"{metric}"', self.terraform)
        self.assertIn('resource "aws_cloudwatch_metric_alarm" "api_rate_limit_unavailable"', self.terraform)
        self.assertIn('resource "aws_cloudwatch_metric_alarm" "api_request_failures"', self.terraform)
        self.assertIn('title  = "API admission and failures"', self.terraform)

    def test_api_events_are_standalone_and_do_not_leak_request_identity(self):
        for event in (
            "api_authentication_rejected",
            "api_rate_limit_allowed",
            "api_rate_limit_rejected",
            "api_rate_limit_unavailable",
            "api_request_failed",
        ):
            with self.subTest(event=event):
                self.assertIn(event, self.api)
        self.assertIn('logging.Formatter("%(message)s")', self.api)
        self.assertIn("assertNotIn(self.token, captured.records[0].getMessage())", self.api_tests)
        self.assertIn('assertNotIn("tenant-a", captured.records[0].getMessage())', self.api_tests)

    def test_worker_error_metric_dimension_is_a_finite_allowlist(self):
        self.assertIn("KNOWN_ERROR_CODES = frozenset({", self.worker)
        self.assertIn("elif error_code not in KNOWN_ERROR_CODES:", self.worker)
        self.assertIn('error_code = "dispatcher_error_other"', self.worker)
        self.assertIn('ErrorCode = "$.error_code"', self.terraform)
        self.assertIn('Result("deferred", "provider_error_123456789")', self.worker_tests)
        self.assertIn('"error_code": "dispatcher_error_other"', self.worker_tests)

    def test_provider_worker_alarms_are_opt_in_and_notifications_are_optional(self):
        self.assertIn('count               = var.enable_live_twilio ? 1 : 0', self.terraform)
        self.assertIn('var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]', self.terraform)
        normalized_readme = " ".join(self.readme.split())
        self.assertIn("No metrics or alarms are deployed until an approved Terraform apply.", normalized_readme)
        self.assertIn("Confirm the SNS subscription", self.readme)

    def test_no_duplicate_dashboard_definition_was_added(self):
        self.assertFalse((ROOT / "infra/aws/observability.tf").exists())


if __name__ == "__main__":
    unittest.main()

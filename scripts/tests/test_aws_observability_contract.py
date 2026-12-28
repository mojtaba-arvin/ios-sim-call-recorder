from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class AWSObservabilityContractTests(unittest.TestCase):
    def setUp(self):
        self.terraform = (ROOT / "infra/aws/observability.tf").read_text(encoding="utf-8")
        self.variables = (ROOT / "infra/aws/variables.tf").read_text(encoding="utf-8")
        self.readme = (ROOT / "infra/aws/README.md").read_text(encoding="utf-8")
        self.api = (ROOT / "backend/bridge_core/http_api.py").read_text(encoding="utf-8")

    def test_outbox_and_worker_aggregate_metrics_are_exported(self):
        for metric in (
            "OutboxPending",
            "OutboxLeased",
            "OutboxDead",
            "OutboxExpiredLeases",
            "OutboxOldestPendingAgeSeconds",
            "WorkerCycleClaimed",
            "WorkerCycleAcknowledged",
            "WorkerCycleDeferred",
            "WorkerCycleReconciliationRequired",
            "WorkerCycleFailures",
            "WorkerHeartbeats",
        ):
            with self.subTest(metric=metric):
                self.assertIn(f'metric_name = "{metric}"', self.terraform)

    def test_provider_callback_and_api_admission_outcomes_are_exported(self):
        for metric in (
            "ProviderWebhookAccepted",
            "ProviderWebhookSignatureRejected",
            "ProviderWebhookAccountScopeRejected",
            "ProviderWebhookRateLimited",
            "ProviderWebhookFailures",
            "APIRateLimitRejected",
            "APIRateLimitUnavailable",
            "APIAuthenticationRejected",
            "APIRequestFailures",
        ):
            with self.subTest(metric=metric):
                self.assertIn(f'metric_name = "{metric}"', self.terraform)

    def test_dashboard_contains_operational_domains_and_no_high_cardinality_dimensions(self):
        for domain in ("Outbox queue health", "Worker delivery and liveness",
                       "Provider callback outcomes", "API admission and failures",
                       "Retention outcomes"):
            with self.subTest(domain=domain):
                self.assertIn(domain, self.terraform)
        self.assertIn('resource "aws_cloudwatch_dashboard" "staging_operations"', self.terraform)
        self.assertNotIn("dimensions =", self.terraform)
        self.assertIn("Aggregate metrics only", self.terraform)

    def test_alerts_are_bounded_optional_and_disabled_with_provider_path(self):
        self.assertIn('count               = var.enable_live_twilio ? 1 : 0', self.terraform)
        self.assertIn('var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]', self.terraform)
        self.assertIn('default     = 25', self.variables)
        self.assertIn('default     = 300', self.variables)
        self.assertIn('default     = 10', self.variables)
        self.assertIn('default     = 5', self.variables)
        self.assertIn('treat_missing_data  = "breaching"', self.terraform)
        self.assertIn('provider_webhook_min_failure_count', self.terraform)

    def test_api_operational_logs_are_aggregate_and_do_not_include_request_identity(self):
        for event in (
            "api_authentication_rejected",
            "api_rate_limit_rejected",
            "api_rate_limit_unavailable",
            "api_request_failed",
        ):
            with self.subTest(event=event):
                self.assertIn(event, self.api)
        self.assertIn('"bucket": bucket', self.api)
        self.assertIn('"status": 401', self.api)
        self.assertIn('"status": 429', self.api)
        self.assertIn('"status": 503', self.api)
        self.assertIn('"status": 500', self.api)

    def test_runbook_preserves_deployment_and_notification_evidence_boundary(self):
        self.assertIn("This is Terraform source, not deployment or alert-delivery evidence.", self.readme)
        self.assertIn("confirmed", self.readme)
        self.assertIn("#123", self.readme)
        self.assertIn("#122", self.readme)


if __name__ == "__main__":
    unittest.main()

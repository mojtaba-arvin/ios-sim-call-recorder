import json
import unittest
from pathlib import Path
from unittest.mock import patch

from bridge_core.worker import SupervisedOutboxWorker


class Result:
    def __init__(self, outcome, error_code=None):
        self.outcome = outcome
        self.error_code = error_code


class FakeDispatcher:
    def __init__(self, outcomes=(), worker=None, health=None):
        self.outcomes = outcomes
        self.worker = worker
        self.health = health
        self.calls = 0
        self.limits = []

    def dispatch_once(self, *, limit):
        self.calls += 1
        self.limits.append(limit)
        if self.worker and self.calls == 2:
            self.worker.stop()
        return self.outcomes[:limit]

    def outbox_health(self):
        if self.health is None:
            raise AssertionError("health should not be queried in this test")
        return self.health


class WorkerTests(unittest.TestCase):
    def test_worker_stops_after_signal_between_cycles(self):
        dispatcher = FakeDispatcher()
        worker = SupervisedOutboxWorker(
            dispatcher=dispatcher,
            worker_id="worker-test",
            poll_interval_seconds=0.1,
        )
        dispatcher.worker = worker
        worker.run_forever()
        self.assertEqual(dispatcher.calls, 2)

    def test_idle_worker_emits_periodic_structured_heartbeat(self):
        dispatcher = FakeDispatcher(worker=None)
        worker = SupervisedOutboxWorker(
            dispatcher=dispatcher,
            worker_id="worker-test",
            poll_interval_seconds=0.1,
        )
        dispatcher.worker = worker
        clock = iter((0, 1, 30_000_000_001, 30_000_000_002,
                      30_000_000_003, 30_000_000_004))
        with patch("bridge_core.worker.monotonic_ns", side_effect=lambda: next(clock)):
            with self.assertLogs("bridge.worker", level="INFO") as captured:
                worker.run_forever()
        events = [json.loads(line.split(":", 2)[-1].strip()) for line in captured.output]
        self.assertTrue(any(event.get("event") == "worker_heartbeat" for event in events))
        self.assertEqual(dispatcher.calls, 2)

    def test_health_snapshot_emits_only_aggregate_queue_fields(self):
        dispatcher = FakeDispatcher(
            health={
                "pending": 3,
                "leased": 1,
                "dead": 2,
                "expired_leases": 1,
                "oldest_pending_age_seconds": 42.5,
            }
        )
        worker = SupervisedOutboxWorker(
            dispatcher=dispatcher,
            worker_id="worker-private-hostname",
            poll_interval_seconds=0.1,
        )
        with self.assertLogs("bridge.worker", level="INFO") as captured:
            worker._emit_health_snapshot()
        event = json.loads(captured.output[0].split(":", 2)[-1].strip())
        self.assertEqual(event, {
            "event": "outbox_health",
            "pending": 3,
            "leased": 1,
            "dead": 2,
            "expired_leases": 1,
            "oldest_pending_age_seconds": 42.5,
        })
        self.assertNotIn("worker-private-hostname", captured.output[0])
        self.assertNotIn("injected text", " ".join(captured.output))

    def test_run_once_reports_and_logs_aggregate_outcomes(self):
        dispatcher = FakeDispatcher([
            Result("acknowledged"),
            Result("deferred"),
            Result("reconciliation_required"),
        ])
        worker = SupervisedOutboxWorker(
            dispatcher=dispatcher,
            worker_id="worker-test",
            batch_size=3,
        )
        with self.assertLogs("bridge.worker", level="INFO") as captured:
            cycle = worker.run_once()
        self.assertEqual(dispatcher.limits, [3])
        self.assertEqual(cycle.claimed, 3)
        self.assertEqual(cycle.acknowledged, 1)
        self.assertEqual(cycle.deferred, 1)
        self.assertEqual(cycle.reconciliation_required, 1)
        event = json.loads(captured.output[0].split(":", 2)[-1].strip())
        self.assertEqual(event["event"], "worker_cycle")
        self.assertNotIn("command_id", event)
        self.assertNotIn("session_id", event)

    def test_run_once_emits_aggregated_sanitized_error_categories(self):
        dispatcher = FakeDispatcher([
            Result("deferred", "twilio_temporarily_unavailable"),
            Result("deferred", "twilio_temporarily_unavailable"),
            Result("reconciliation_required", "provider_outcome_unknown"),
            Result("deferred", "invalid code\\nwith injected text"),
            Result("deferred", "provider_error_123456789"),
        ])
        worker = SupervisedOutboxWorker(
            dispatcher=dispatcher,
            worker_id="worker-private-hostname",
            batch_size=5,
        )
        with self.assertLogs("bridge.worker", level="INFO") as captured:
            worker.run_once()
        events = [json.loads(line.split(":", 2)[-1].strip()) for line in captured.output]
        categories = [event for event in events if event.get("event") == "worker_error_category"]
        self.assertEqual(categories, [
            {"event": "worker_error_category", "error_code": "dispatcher_error_code_invalid", "count": 1},
            {"event": "worker_error_category", "error_code": "dispatcher_error_other", "count": 1},
            {"event": "worker_error_category", "error_code": "provider_outcome_unknown", "count": 1},
            {"event": "worker_error_category", "error_code": "twilio_temporarily_unavailable", "count": 2},
        ])
        joined_logs = " ".join(captured.output)
        self.assertNotIn("worker-private-hostname", joined_logs)
        self.assertNotIn("injected text", joined_logs)
        self.assertNotIn("command_id", joined_logs)
        self.assertNotIn("session_id", joined_logs)

    def test_invalid_poll_interval_is_rejected(self):
        with self.assertRaises(ValueError):
            SupervisedOutboxWorker(
                dispatcher=FakeDispatcher(),
                worker_id="worker-test",
                poll_interval_seconds=0,
            )

    def test_empty_cycle_reports_zero_counts(self):
        worker = SupervisedOutboxWorker(
            dispatcher=FakeDispatcher(),
            worker_id="worker-test",
        )
        cycle = worker.run_once()
        self.assertEqual(cycle.claimed, 0)
        self.assertEqual(cycle.acknowledged, 0)
        self.assertEqual(cycle.deferred, 0)
        self.assertEqual(cycle.reconciliation_required, 0)
        self.assertGreaterEqual(cycle.duration_ms, 0)

    def test_production_entrypoint_defaults_batch_size_to_one(self):
        entrypoint = Path(__file__).resolve().parents[1] / "worker_main.py"
        source = entrypoint.read_text(encoding="utf-8")
        self.assertIn('os.environ.get("WORKER_BATCH_SIZE", "1")', source)
        self.assertIn('logging.basicConfig(level=logging.INFO, format="%(message)s")', source)

    def test_worker_entrypoint_requires_dedicated_twilio_api_credentials(self):
        entrypoint = Path(__file__).resolve().parents[1] / "worker_main.py"
        source = entrypoint.read_text(encoding="utf-8")
        self.assertIn("twilio_api_credentials_from_env()", source)
        self.assertNotIn("TWILIO_AUTH_TOKEN\"", source)
    def test_default_batch_size_is_single_command(self):
        worker = SupervisedOutboxWorker(
            dispatcher=FakeDispatcher(),
            worker_id="worker-test",
        )
        self.assertEqual(worker.batch_size, 1)

    def test_batch_size_is_bounded(self):
        for invalid in (0, 101):
            with self.subTest(batch_size=invalid):
                with self.assertRaises(ValueError):
                    SupervisedOutboxWorker(
                        dispatcher=FakeDispatcher(),
                        worker_id="worker-test",
                        batch_size=invalid,
                    )


if __name__ == "__main__":
    unittest.main()

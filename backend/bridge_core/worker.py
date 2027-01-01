"""Graceful, bounded polling loop with privacy-safe operational telemetry."""
from __future__ import annotations

import json
import logging
import threading
from dataclasses import dataclass
from time import monotonic_ns

LOGGER = logging.getLogger("bridge.worker")

KNOWN_ERROR_CODES = frozenset({
    "provider_adapter_unavailable",
    "outbox_payload_invalid",
    "participant_reference_invalid",
    "conference_recording_mode_invalid",
    "provider_reconciliation_invalid",
    "provider_outcome_unknown",
    "provider_conference_sid_missing",
    "provider_call_sid_missing",
    "provider_conference_or_participant_sid_missing",
    "dispatcher_internal_error",
    "participant_address_unavailable",
    "participant_address_invalid",
    "provider_participant_mapping_ambiguous",
    "provider_command_unsupported",
    "provider_conference_sid_invalid",
    "provider_call_sid_invalid",
    "twilio_temporarily_unavailable",
    "twilio_request_rejected",
    "twilio_transport_error",
})


@dataclass(frozen=True, slots=True)
class WorkerCycle:
    claimed: int
    acknowledged: int
    deferred: int
    reconciliation_required: int
    duration_ms: int


class SupervisedOutboxWorker:
    def __init__(
        self,
        *,
        dispatcher,
        worker_id: str,
        poll_interval_seconds: float = 1.0,
        batch_size: int = 1,
    ):
        if not worker_id or not worker_id.strip():
            raise ValueError("worker_id is required")
        if not 0.1 <= poll_interval_seconds <= 60:
            raise ValueError("poll interval must be between 0.1 and 60 seconds")
        if not 1 <= batch_size <= 100:
            raise ValueError("batch size must be between 1 and 100")
        self.dispatcher = dispatcher
        self.worker_id = worker_id
        self.poll_interval_seconds = poll_interval_seconds
        self.batch_size = batch_size
        self._stop = threading.Event()

    def stop(self) -> None:
        self._stop.set()

    def run_once(self) -> WorkerCycle:
        started_ns = monotonic_ns()
        results = self.dispatcher.dispatch_once(limit=self.batch_size)
        acknowledged = sum(1 for item in results if item.outcome == "acknowledged")
        deferred = sum(1 for item in results if item.outcome == "deferred")
        reconciliation_required = sum(
            1 for item in results if item.outcome == "reconciliation_required"
        )
        duration_ms = max(0, (monotonic_ns() - started_ns) // 1_000_000)
        cycle = WorkerCycle(
            claimed=len(results),
            acknowledged=acknowledged,
            deferred=deferred,
            reconciliation_required=reconciliation_required,
            duration_ms=duration_ms,
        )
        # JSON-only aggregate fields feed CloudWatch metric filters. Never emit
        # command IDs, session/tenant IDs, provider SIDs, payloads or exceptions.
        LOGGER.info(json.dumps({
            "event": "worker_cycle",
            "claimed": cycle.claimed,
            "acknowledged": cycle.acknowledged,
            "deferred": cycle.deferred,
            "reconciliation_required": cycle.reconciliation_required,
            "duration_ms": cycle.duration_ms,
        }, sort_keys=True))
        error_counts: dict[str, int] = {}
        for item in results:
            error_code = getattr(item, "error_code", None)
            if error_code is None:
                continue
            if (
                not isinstance(error_code, str)
                or not error_code
                or len(error_code) > 64
                or any(ch not in "abcdefghijklmnopqrstuvwxyz0123456789_.-" for ch in error_code)
            ):
                error_code = "dispatcher_error_code_invalid"
            elif error_code not in KNOWN_ERROR_CODES:
                # The CloudWatch ErrorCode dimension must stay finite even if a
                # future adapter returns an unfamiliar provider-specific value.
                error_code = "dispatcher_error_other"
            error_counts[error_code] = error_counts.get(error_code, 0) + 1
        for error_code, count in sorted(error_counts.items()):
            # Allowlisted, bounded error categories are useful for alert triage. Never
            # emit command/session IDs, provider responses or exception text.
            LOGGER.warning(json.dumps({
                "event": "worker_error_category",
                "error_code": error_code,
                "count": count,
            }, sort_keys=True))
        return cycle

    def _emit_health_snapshot(self) -> None:
        health_reader = getattr(self.dispatcher, "outbox_health", None)
        if not callable(health_reader):
            return
        try:
            health = health_reader()
            values = {
                "pending": int(health["pending"]),
                "leased": int(health["leased"]),
                "dead": int(health["dead"]),
                "expired_leases": int(health["expired_leases"]),
                "oldest_pending_age_seconds": float(health["oldest_pending_age_seconds"]),
            }
            if any(value < 0 for value in values.values()):
                raise ValueError("outbox health values must be non-negative")
        except Exception:
            LOGGER.error(json.dumps({"event": "outbox_health_failed"}))
            return
        LOGGER.info(json.dumps({"event": "outbox_health", **values}, sort_keys=True))

    def run_forever(self) -> None:
        heartbeat_interval_ns = 30_000_000_000
        last_heartbeat_ns = 0
        LOGGER.info(json.dumps({"event": "worker_started"}))
        while not self._stop.is_set():
            try:
                cycle = self.run_once()
                now_ns = monotonic_ns()
                if now_ns - last_heartbeat_ns >= heartbeat_interval_ns:
                    self._emit_health_snapshot()
                    LOGGER.info(json.dumps({
                        "event": "worker_heartbeat",
                        "idle": cycle.claimed == 0,
                    }, sort_keys=True))
                    last_heartbeat_ns = now_ns
            except Exception:
                # Do not emit exception text: adapters may accidentally include
                # provider request values in exceptions.
                LOGGER.error(json.dumps({"event": "worker_cycle_failed"}))
            self._stop.wait(self.poll_interval_seconds)
        LOGGER.info(json.dumps({"event": "worker_stopped"}))

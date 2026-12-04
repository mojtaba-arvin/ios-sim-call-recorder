"""Lease-based provider command dispatch with reconciliation before retries.

This module deliberately contains no HTTP client or provider credentials. Concrete
adapters must implement provider-native reconciliation and execute calls outside
database transactions. The dispatcher never blindly retries an uncertain side effect.
"""
from __future__ import annotations

from dataclasses import dataclass
from enum import StrEnum
from typing import Mapping, Protocol

from .persistence import LeasedCommand


class ReconciliationState(StrEnum):
    APPLIED = "applied"
    NOT_APPLIED = "not_applied"
    UNKNOWN = "unknown"


@dataclass(frozen=True, slots=True)
class ReconciliationResult:
    state: ReconciliationState
    conference_sid: str | None = None
    call_sid: str | None = None


@dataclass(frozen=True, slots=True)
class ProviderExecutionResult:
    conference_sid: str | None = None
    call_sid: str | None = None


class ProviderOperationError(RuntimeError):
    """Sanitized provider failure; message text must never contain request data."""

    def __init__(self, error_code: str, *, retryable: bool):
        if not error_code or len(error_code) > 64:
            raise ValueError("error_code must be a short stable identifier")
        if any(ch not in "abcdefghijklmnopqrstuvwxyz0123456789_.-" for ch in error_code):
            raise ValueError("error_code must be a stable identifier")
        self.error_code = error_code
        self.retryable = retryable
        super().__init__(error_code)


class ProviderCommandAdapter(Protocol):
    """A configured provider/account adapter; credentials remain inside the adapter.

    Implementations must bound network timeouts below the dispatcher lease duration,
    reconcile uncertain outcomes, and wrap failures in sanitized ProviderOperationError.
    A Twilio conference.create must use recording-from-start only after the session's
    complete pre-join consent gate; participant.add may only add pre-consented refs.
    Never log command payloads or raw provider responses.
    """

    def reconcile(self, command: LeasedCommand, *, conference_sid: str | None,
                  call_sid: str | None) -> ReconciliationResult: ...

    def execute(self, command: LeasedCommand, *, conference_sid: str | None,
                call_sid: str | None) -> ProviderExecutionResult: ...


class DispatchRepository(Protocol):
    def outbox_health(self) -> dict[str, int | float]: ...

    def claim_outbox(self, *, worker_id: str, limit: int = 10,
                     lease_seconds: int = 30) -> tuple[LeasedCommand, ...]: ...

    def acknowledge_outbox(self, command_id, lease_token) -> None: ...

    def fail_outbox(self, command_id, lease_token, *, error_code: str,
                    retry_delay_seconds: int, terminal: bool = False) -> str: ...

    def get_provider_resource(self, provider: str, provider_account_id: str,
                              session_id: str) -> str | None: ...

    def put_provider_resource(self, provider: str, provider_account_id: str,
                              session_id: str, conference_sid: str) -> None: ...

    def get_provider_participant_resource(self, provider: str, provider_account_id: str,
                                          session_id: str, participant_ref: str) -> str | None: ...

    def get_provider_consent_call_resource(self, provider: str, provider_account_id: str,
                                           session_id: str, participant_ref: str) -> str | None: ...

    def put_provider_participant_resource(self, provider: str, provider_account_id: str,
                                          session_id: str, participant_ref: str,
                                          call_sid: str) -> None: ...

    def put_provider_consent_call_resource(self, provider: str, provider_account_id: str,
                                           session_id: str, participant_ref: str,
                                           call_sid: str) -> None: ...


@dataclass(frozen=True, slots=True)
class DispatchResult:
    command_id: str
    outcome: str
    error_code: str | None = None


class OutboxCommandDispatcher:
    """Dispatch a claimed batch; every retry starts with provider reconciliation."""

    def __init__(self, *, repository: DispatchRepository,
                 adapters: Mapping[tuple[str, str], ProviderCommandAdapter],
                 worker_id: str, lease_seconds: int = 60,
                 retry_delay_seconds: int = 5):
        if not worker_id.strip():
            raise ValueError("worker_id must not be empty")
        if not 1 <= lease_seconds <= 3600:
            raise ValueError("lease_seconds must be between 1 and 3600")
        if not 0 <= retry_delay_seconds <= 86400:
            raise ValueError("retry_delay_seconds must be between 0 and 86400")
        self._repository = repository
        self._adapters = dict(adapters)
        self._worker_id = worker_id
        self._lease_seconds = lease_seconds
        self._retry_delay_seconds = retry_delay_seconds

    def outbox_health(self) -> dict[str, int | float]:
        """Return redacted aggregate queue health for operational telemetry."""
        return self._repository.outbox_health()

    def dispatch_once(self, *, limit: int = 10) -> tuple[DispatchResult, ...]:
        commands = self._repository.claim_outbox(
            worker_id=self._worker_id, limit=limit,
            lease_seconds=self._lease_seconds,
        )
        return tuple(self._dispatch(command) for command in commands)

    def _dispatch(self, command: LeasedCommand) -> DispatchResult:
        key = (command.provider, command.provider_account_id)
        adapter = self._adapters.get(key)
        if adapter is None:
            self._repository.fail_outbox(
                command.command_id, command.lease_token,
                error_code="provider_adapter_unavailable",
                retry_delay_seconds=86400,
            )
            return DispatchResult(str(command.command_id), "deferred", "provider_adapter_unavailable")

        try:
            participant_ref = command.payload.get("participant_ref")
            if command.command_type in {"consent.request", "consent.cancel", "conference.create", "participant.add"} and (
                not isinstance(participant_ref, str)
                or not participant_ref
                or participant_ref != participant_ref.strip()
                or any(character.isspace() for character in participant_ref)
                or len(participant_ref) > 128
            ):
                # Reject malformed references before any provider reconciliation or
                # side effect; otherwise an invalid command could create an orphan leg.
                raise ProviderOperationError("participant_reference_invalid", retryable=False)
            if command.command_type == "conference.create" and command.payload.get("recording_mode") != "from_start":
                raise ProviderOperationError("conference_recording_mode_invalid", retryable=False)

            # Provider I/O occurs after the outbox lease transaction has committed.
            # If the mapping is absent (crash after remote create), the adapter must
            # reconcile using the stable command correlation key before creating again.
            conference_sid = self._repository.get_provider_resource(
                command.provider, command.provider_account_id, command.session_id,
            )
            call_sid = None
            if isinstance(participant_ref, str):
                if command.command_type in {"consent.request", "consent.cancel"}:
                    call_sid = self._repository.get_provider_consent_call_resource(
                        command.provider, command.provider_account_id,
                        command.session_id, participant_ref,
                    )
                else:
                    call_sid = self._repository.get_provider_participant_resource(
                        command.provider, command.provider_account_id,
                        command.session_id, participant_ref,
                    )
            reconciliation = adapter.reconcile(
                command, conference_sid=conference_sid, call_sid=call_sid,
            )
            if (
                not isinstance(reconciliation, ReconciliationResult)
                or not isinstance(reconciliation.state, ReconciliationState)
            ):
                # Never treat an unknown/malformed enum value as APPLIED. That
                # would acknowledge a command without establishing provider state.
                raise ProviderOperationError("provider_reconciliation_invalid", retryable=True)

            if reconciliation.state is ReconciliationState.UNKNOWN:
                self._repository.fail_outbox(
                    command.command_id, command.lease_token,
                    error_code="provider_outcome_unknown",
                    retry_delay_seconds=self._retry_delay_seconds,
                )
                return DispatchResult(str(command.command_id), "reconciliation_required", "provider_outcome_unknown")

            if (
                command.command_type == "participant.add"
                and reconciliation.state is ReconciliationState.NOT_APPLIED
                and not conference_sid
            ):
                raise ProviderOperationError("provider_conference_sid_missing", retryable=True)

            if reconciliation.state is ReconciliationState.NOT_APPLIED:
                execution = adapter.execute(
                    command, conference_sid=conference_sid, call_sid=call_sid,
                )
                conference_sid = execution.conference_sid or conference_sid
                call_sid = execution.call_sid or call_sid
            else:
                conference_sid = reconciliation.conference_sid or conference_sid
                call_sid = reconciliation.call_sid or call_sid

            if command.command_type == "consent.request" and not call_sid:
                raise ProviderOperationError("provider_call_sid_missing", retryable=True)
            if command.command_type == "conference.create" and (not conference_sid or not call_sid):
                raise ProviderOperationError("provider_conference_or_participant_sid_missing", retryable=True)
            if command.command_type == "participant.add" and (not conference_sid or not call_sid):
                raise ProviderOperationError("provider_conference_or_participant_sid_missing", retryable=True)
            if conference_sid:
                self._repository.put_provider_resource(
                    command.provider, command.provider_account_id,
                    command.session_id, conference_sid,
                )
            if call_sid and isinstance(participant_ref, str):
                if command.command_type in {"consent.request", "consent.cancel"}:
                    self._repository.put_provider_consent_call_resource(
                        command.provider, command.provider_account_id,
                        command.session_id, participant_ref, call_sid,
                    )
                else:
                    self._repository.put_provider_participant_resource(
                        command.provider, command.provider_account_id,
                        command.session_id, participant_ref, call_sid,
                    )
            self._repository.acknowledge_outbox(command.command_id, command.lease_token)
            return DispatchResult(str(command.command_id), "acknowledged")

        except ProviderOperationError as exc:
            delay = self._retry_delay_seconds if exc.retryable else 86400
            self._repository.fail_outbox(
                command.command_id, command.lease_token,
                error_code=exc.error_code, retry_delay_seconds=delay,
                terminal=not exc.retryable,
            )
            return DispatchResult(str(command.command_id), "deferred", exc.error_code)
        except Exception:
            # Do not leak exception text (which may contain provider request data).
            # Best-effort release prevents one malformed adapter result from blocking
            # the rest of the claimed batch until lease expiry.
            self._repository.fail_outbox(
                command.command_id, command.lease_token,
                error_code="dispatcher_internal_error",
                retry_delay_seconds=self._retry_delay_seconds,
            )
            return DispatchResult(str(command.command_id), "deferred", "dispatcher_internal_error")

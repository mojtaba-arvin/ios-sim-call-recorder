"""Raw-body verification and deterministic provider-event reduction."""
from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from datetime import datetime

from .application import EventApplication, OutboxCommand
from .domain import (
    BridgeSession, EventType, InvalidParticipant, InvalidTransition, SessionState,
    validate_opaque_participant_ref,
)
from .ports import BridgeRepository, SignedWebhookRequest, WebhookSignatureVerifier


class InvalidWebhookSignature(PermissionError):
    pass


class UnknownSession(LookupError):
    pass


@dataclass(frozen=True, slots=True)
class NormalizedProviderEvent:
    provider: str
    event_id: str
    session_id: str
    event_type: EventType
    occurred_at: datetime
    participant_ref: str | None = None
    payload_digest: str = ""
    provider_account_id: str = "default"
    consent_policy_version: str | None = None
    consent_method: str | None = None

    def __post_init__(self):
        for name in ("provider", "provider_account_id", "event_id", "session_id"):
            value = getattr(self, name)
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"{name} must be a non-empty string")
        if self.occurred_at.tzinfo is None:
            raise ValueError("occurred_at must be timezone-aware")
        if self.event_type in {EventType.PARTICIPANT_JOINED, EventType.PARTICIPANT_CONSENTED, EventType.PARTICIPANT_DECLINED, EventType.PARTICIPANT_UNAVAILABLE}:
            try:
                validate_opaque_participant_ref(self.participant_ref)
            except InvalidParticipant:
                raise ValueError("participant event requires opaque participant_ref") from None
        if self.event_type is EventType.PARTICIPANT_CONSENTED:
            if not isinstance(self.consent_policy_version, str) or not self.consent_policy_version.strip():
                raise ValueError("consent event requires consent_policy_version")
            if not isinstance(self.consent_method, str) or not self.consent_method.strip():
                raise ValueError("consent event requires consent_method")
            if not isinstance(self.payload_digest, str) or not self.payload_digest:
                raise ValueError("consent event requires a signed payload digest")


class WebhookProcessor:
    """Verifies bytes BEFORE decoding, then delegates an atomic event application."""

    def __init__(self, *, verifier: WebhookSignatureVerifier, repository: BridgeRepository):
        self._verifier, self._repository = verifier, repository

    def process(
        self,
        *,
        request: SignedWebhookRequest,
        decode: Callable[[SignedWebhookRequest], NormalizedProviderEvent],
        before_decode: Callable[[SignedWebhookRequest], None] | None = None,
    ) -> bool:
        if not self._verifier.verify(request):
            raise InvalidWebhookSignature("provider webhook signature verification failed")
        # Admission controls run only after provider authentication and before
        # business decoding or persistence. They receive the exact signed request.
        if before_decode is not None:
            before_decode(request)
        # Pass the exact verified request object so form validators and event
        # decoders consume the same parsed parameters, avoiding parser drift.
        event = decode(request)

        def apply(session: BridgeSession) -> EventApplication:
            if session.session_id != event.session_id:
                raise UnknownSession(event.session_id)
            return self._reduce(session, event)

        try:
            return self._repository.apply_event_once(
                event.provider,
                event.event_id,
                event.session_id,
                apply,
                provider_account_id=event.provider_account_id,
                payload_digest=event.payload_digest,
            )
        except KeyError as exc:
            raise UnknownSession(event.session_id) from exc

    @staticmethod
    def _reduce(session: BridgeSession, event: NormalizedProviderEvent) -> EventApplication:
        at, kind = event.occurred_at, event.event_type
        if session.updated_at is not None and at < session.updated_at:
            raise InvalidTransition("stale provider event cannot move session state backwards")

        if kind is EventType.BRIDGE_RINGING:
            if session.state in {SessionState.PARTICIPANTS_JOINING, SessionState.RECORDING}:
                return EventApplication(session)
            return EventApplication(session.transition(SessionState.BRIDGE_LEG_RINGING, at=at))

        if kind is EventType.PROVIDER_STATUS:
            return EventApplication(session)

        if kind in {EventType.PARTICIPANT_CONSENTED, EventType.PARTICIPANT_DECLINED, EventType.PARTICIPANT_UNAVAILABLE} and session.state in {
            SessionState.FAILED, SessionState.CANCELLED, SessionState.DEGRADED, SessionState.COMPLETED,
        }:
            return EventApplication(session)

        if kind in {EventType.PARTICIPANT_DECLINED, EventType.PARTICIPANT_UNAVAILABLE}:
            if event.participant_ref in session.consented_participants:
                return EventApplication(session)
            if kind is EventType.PARTICIPANT_DECLINED:
                updated = session.participant_declined(event.participant_ref, at=at)
            else:
                updated = session.participant_unavailable(event.participant_ref, at=at)
            cancel_commands = tuple(
                OutboxCommand(
                    command_type="consent.cancel",
                    idempotency_key=(
                        f"consent-cancel:{event.provider}:{event.provider_account_id}:"
                        f"{event.session_id}:{participant_ref}"
                    ),
                    session_id=event.session_id,
                    provider=event.provider,
                    provider_account_id=event.provider_account_id,
                    payload={"participant_ref": participant_ref},
                )
                for participant_ref in sorted(session.expected_participant_refs)
                if participant_ref != event.participant_ref
            )
            return EventApplication(updated, cancel_commands)

        if kind is EventType.PARTICIPANT_CONSENTED:
            updated = session.participant_consented(
                event.participant_ref,
                provider=event.provider,
                provider_account_id=event.provider_account_id,
                event_id=event.event_id,
                policy_version=event.consent_policy_version,
                consent_method=event.consent_method,
                evidence_digest=event.payload_digest,
                at=at,
            )
            commands: tuple[OutboxCommand, ...] = ()
            if updated.all_participants_consented and not session.all_participants_consented:
                # Twilio creates a Conference when its first participant joins.
                # Configure recording-from-start on that first join; never emit
                # a post-join recording.start command for this provider flow.
                first_ref = sorted(updated.expected_participant_refs)[0]
                commands = (
                    OutboxCommand(
                        command_type="conference.create",
                        idempotency_key=(
                            f"conference-create:{event.provider}:"
                            f"{event.provider_account_id}:{event.session_id}"
                        ),
                        session_id=event.session_id,
                        provider=event.provider,
                        provider_account_id=event.provider_account_id,
                        payload={
                            "participant_ref": first_ref,
                            "recording_mode": "from_start",
                        },
                    ),
                )
            return EventApplication(updated, commands)

        if kind is EventType.PARTICIPANT_JOINED:
            updated = session.participant_joined(event.participant_ref, at=at)
            # The first conference participant has already created the
            # recording-enabled conference. Add every remaining pre-consented
            # participant with stable idempotency keys. Repeated join callbacks
            # can safely regenerate the same commands; the outbox deduplicates.
            commands = tuple(
                OutboxCommand(
                    command_type="participant.add",
                    idempotency_key=(
                        f"participant-add:{event.provider}:"
                        f"{event.provider_account_id}:{event.session_id}:{participant_ref}"
                    ),
                    session_id=event.session_id,
                    provider=event.provider,
                    provider_account_id=event.provider_account_id,
                    payload={"participant_ref": participant_ref},
                )
                for participant_ref in sorted(
                    updated.consented_participants - updated.joined_participants
                )
            )
            return EventApplication(updated, commands)

        if kind is EventType.RECORDING_STARTED:
            if session.state is SessionState.PARTICIPANTS_JOINING:
                return EventApplication(session.transition(SessionState.RECORDING, at=at))
            return EventApplication(session)

        if kind is EventType.CALL_ENDED:
            if session.state in {SessionState.PARTICIPANTS_JOINING, SessionState.RECORDING}:
                return EventApplication(session.transition(SessionState.FINALIZING, at=at))
            if session.state in {
                SessionState.FINALIZING, SessionState.VERIFYING,
                SessionState.COMPLETED, SessionState.DEGRADED,
                SessionState.FAILED, SessionState.CANCELLED,
            }:
                return EventApplication(session)
            return EventApplication(
                session.transition(
                    SessionState.FAILED,
                    failure_code="call_ended_before_recording",
                    at=at,
                )
            )

        if kind is EventType.RECORDING_READY:
            if session.state in {
                SessionState.PARTICIPANTS_JOINING, SessionState.RECORDING, SessionState.FINALIZING,
            }:
                return EventApplication(session.transition(SessionState.VERIFYING, at=at))
            return EventApplication(session)

        if kind is EventType.RECORDING_FAILED:
            if session.state in {
                SessionState.PARTICIPANTS_JOINING, SessionState.RECORDING,
                SessionState.FINALIZING, SessionState.VERIFYING,
            }:
                return EventApplication(
                    session.transition(SessionState.FAILED, failure_code="provider_recording_failed", at=at)
                )
            return EventApplication(session)

        raise InvalidTransition(f"unsupported provider event: {kind}")

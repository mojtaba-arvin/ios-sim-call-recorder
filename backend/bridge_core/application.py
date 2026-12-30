"""Atomic domain applications and provider-command outbox records."""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from typing import Mapping
from types import MappingProxyType
from uuid import UUID, uuid4
from .domain import BridgeSession

_COMMAND_PAYLOAD_FIELDS = {
    "consent.request": frozenset({"participant_ref"}),
    "consent.cancel": frozenset({"participant_ref"}),
    "conference.create": frozenset({"participant_ref", "recording_mode"}),
    "conference.close": frozenset(),
    "participant.add": frozenset({"participant_ref"}),
}
_REQUIRED_COMMAND_PAYLOAD_FIELDS = {
    "consent.request": frozenset({"participant_ref"}),
    "consent.cancel": frozenset({"participant_ref"}),
    "conference.create": frozenset({"participant_ref", "recording_mode"}),
    "conference.close": frozenset(),
    "participant.add": frozenset({"participant_ref"}),
}


class OutboxPayloadValidationError(ValueError):
    """A stable, redacted rejection reason for an unsafe outbox command."""

    def __init__(self, error_code: str, message: str):
        self.error_code = error_code
        super().__init__(message)


def validate_outbox_command_payload(
    command_type: str,
    payload: Mapping[str, object],
) -> None:
    """Fail closed on unknown command types or fields before provider I/O.

    The payload contract is intentionally scalar and command-specific. This
    prevents PII from being smuggled under innocuous nested keys such as
    `metadata`, `notes`, or `context`.
    """
    if not isinstance(command_type, str) or command_type not in _COMMAND_PAYLOAD_FIELDS:
        raise OutboxPayloadValidationError(
            "provider_command_unsupported",
            "outbox command type is not supported",
        )
    if not isinstance(payload, Mapping):
        raise OutboxPayloadValidationError(
            "outbox_payload_invalid",
            "outbox payload must be a mapping",
        )

    keys = set(payload.keys())
    if any(not isinstance(key, str) for key in keys):
        raise OutboxPayloadValidationError(
            "outbox_payload_invalid",
            "outbox payload keys must be strings",
        )
    allowed = _COMMAND_PAYLOAD_FIELDS[command_type]
    required = _REQUIRED_COMMAND_PAYLOAD_FIELDS[command_type]
    if keys - allowed or required - keys:
        raise OutboxPayloadValidationError(
            "outbox_payload_invalid",
            "outbox payload does not match the command allowlist",
        )

    if "participant_ref" in payload:
        participant_ref = payload["participant_ref"]
        if (
            not isinstance(participant_ref, str)
            or not participant_ref
            or participant_ref != participant_ref.strip()
            or any(character.isspace() for character in participant_ref)
            or any(character in "/?#" for character in participant_ref)
            or len(participant_ref) > 128
        ):
            raise OutboxPayloadValidationError(
                "participant_reference_invalid",
                "participant reference is invalid",
            )

    if command_type == "conference.create" and payload.get("recording_mode") != "from_start":
        raise OutboxPayloadValidationError(
            "conference_recording_mode_invalid",
            "conference recording mode is invalid",
        )


@dataclass(frozen=True, slots=True)
class OutboxCommand:
    command_type: str
    idempotency_key: str
    session_id: str
    provider: str
    provider_account_id: str = "default"
    payload: Mapping[str, object] = field(default_factory=dict)
    command_id: UUID = field(default_factory=uuid4)

    def __post_init__(self) -> None:
        for name in ("command_type", "idempotency_key", "session_id", "provider", "provider_account_id"):
            value = getattr(self, name)
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"{name} must be a non-empty string")
        if not isinstance(self.payload, Mapping):
            validate_outbox_command_payload(self.command_type, self.payload)
        payload = dict(self.payload)
        validate_outbox_command_payload(self.command_type, payload)
        try:
            json.dumps(payload, separators=(",", ":"), sort_keys=True)
        except (TypeError, ValueError) as exc:
            raise ValueError("outbox payload must be JSON serializable") from exc
        # The allowlist only admits immutable scalar values. Freeze a defensive
        # copy so callers cannot mutate the validated payload before persistence.
        object.__setattr__(self, "payload", MappingProxyType(payload))


@dataclass(frozen=True, slots=True)
class EventApplication:
    session: BridgeSession
    commands: tuple[OutboxCommand, ...] = ()

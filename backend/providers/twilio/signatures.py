"""Twilio webhook signature verification using the official helper library."""
from __future__ import annotations

from collections.abc import Sequence
from urllib.parse import parse_qs, urlsplit

from twilio.request_validator import RequestValidator

from bridge_core.ports import SignedWebhookRequest


class _FormParameterView(dict):
    """Adapt plain mappings to the multi-value interface expected by Twilio SDK."""

    def getall(self, key):
        value = self[key]
        return [value] if isinstance(value, str) else list(value)


class TwilioWebhookSignatureVerifier:
    """Validate Twilio callbacks against one or more overlapping Auth Tokens.

    Multiple tokens allow a bounded provider-supported rotation window. Form
    callbacks are validated with all parsed fields; JSON callbacks use the
    original UTF-8 body and bodySHA256 query parameter.
    """

    _FORM = "application/x-www-form-urlencoded"
    _JSON = "application/json"

    def __init__(self, auth_tokens: str | Sequence[str]) -> None:
        tokens = (auth_tokens,) if isinstance(auth_tokens, str) else tuple(auth_tokens)
        if (
            not tokens
            or len(tokens) > 2
            or any(not isinstance(token, str) or not token.strip() for token in tokens)
        ):
            raise ValueError("Twilio Auth Tokens must contain one or two secret values")
        normalized = tuple(token.strip() for token in tokens)
        if len(set(normalized)) != len(normalized):
            raise ValueError("Twilio Auth Tokens must be unique")
        self._validators = tuple(RequestValidator(token) for token in normalized)

    def verify(self, request: SignedWebhookRequest) -> bool:
        if request.method.upper() != "POST":
            return False

        signature = self._header(request.headers, "x-twilio-signature")
        if not signature:
            return False

        media_type = request.content_type.split(";", 1)[0].strip().lower()
        if media_type == self._FORM:
            if request.form_parameters is None:
                return False
            params: object = _FormParameterView(request.form_parameters)
        elif media_type == self._JSON:
            query = parse_qs(urlsplit(request.public_url).query, keep_blank_values=True)
            body_hash = query.get("bodySHA256", [])
            if len(body_hash) != 1 or not body_hash[0]:
                return False
            try:
                params = request.raw_body.decode("utf-8")
            except UnicodeDecodeError:
                return False
        else:
            return False

        # Evaluate every active validator so token position does not leak through
        # an early-return timing difference. The SDK owns the HMAC details.
        valid = False
        for validator in self._validators:
            try:
                valid = validator.validate(request.public_url, params, signature) or valid
            except (TypeError, ValueError, UnicodeError, KeyError):
                continue
        return valid

    @staticmethod
    def _header(headers, expected_name: str) -> str | None:
        for name, value in headers.items():
            if name.lower() == expected_name:
                return value
        return None

#!/usr/bin/env python3
"""Redact ephemeral GHif local-product credentials before CI artifacts are uploaded."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any


_FIXTURE_FIELDS = ("phone", "otp", "challenge_id")


def sanitize_text(content: str, fixture: dict[str, Any] | None = None) -> str:
    secrets: list[str] = []
    if fixture:
        for field in _FIXTURE_FIELDS:
            value = fixture.get(field)
            if isinstance(value, str) and value:
                secrets.append(value)

    for secret in sorted(set(secrets), key=len, reverse=True):
        content = content.replace(secret, "[REDACTED]")

    content = re.sub(
        r"(?i)(authorization\s*[:=]\s*bearer\s+)[A-Za-z0-9._~+/-]+=*",
        r"\1[REDACTED]",
        content,
    )
    content = re.sub(
        r"(?i)([\"']?(?:access_token|refresh_token|id_token|authorization|otp|challenge_id|phone)[\"']?\s*[:=]\s*)(?:\"[^\"]*\"|'[^']*'|[^,\r\n}\s]+)",
        r"\1\"[REDACTED]\"",
        content,
    )
    content = re.sub(
        r"(?i)([\"']?[A-Z0-9_]*(?:ACCESS[_-]?KEY|SECRET|PASSWORD|PEPPER|PRIVATE[_-]?KEY|TOKEN|API[_-]?KEY)[A-Z0-9_]*[\"']?\s*[:=]\s*)(?:\"[^\"]*\"|'[^']*'|[^,\r\n}\s]+)",
        r"\1\"[REDACTED]\"",
        content,
    )
    content = re.sub(
        r"(?i)([a-z][a-z0-9+.-]*://[^:/\s]+:)[^@\s/]+(@)",
        r"\1[REDACTED]\2",
        content,
    )
    content = re.sub(
        r"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b",
        "[REDACTED_JWT]",
        content,
    )
    content = re.sub(r"(?<![A-Za-z0-9._-])/Users/[^/\s]+(?:/[^\s]*)?", "/Users/[REDACTED]", content)
    content = re.sub(r"(?<![A-Za-z0-9._-])/private/var/folders/[^/\s]+(?:/[^\s]*)?", "/private/var/folders/[REDACTED]", content)
    content = re.sub(r"(?<![A-Za-z0-9._-])/var/folders/[^/\s]+(?:/[^\s]*)?", "/var/folders/[REDACTED]", content)
    content = re.sub(r"(?<![A-Za-z0-9._-])/Volumes/[^/\s]+(?:/[^\s]*)?", "/Volumes/[REDACTED]", content)
    return content


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--raw", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--fixture", type=Path)
    parser.add_argument("--stream", action="store_true")
    args = parser.parse_args()

    def load_fixture() -> dict[str, Any] | None:
        if args.fixture and args.fixture.is_file():
            try:
                return json.loads(args.fixture.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                return None
        return None

    if args.stream:
        for line in sys.stdin:
            current_fixture = load_fixture()
            sanitized_line = sanitize_text(line, current_fixture)
            if current_fixture:
                for field in _FIXTURE_FIELDS:
                    value = current_fixture.get(field)
                    if isinstance(value, str) and value and value in sanitized_line:
                        raise SystemExit(f"Sanitization failed for fixture field: {field}")
            sys.stdout.write(sanitized_line)
            sys.stdout.flush()
        print("Sanitized local-product diagnostics; fixture credentials and tokens redacted.")
        return 0

    if not args.raw or not args.output:
        parser.error("--raw and --output are required unless --stream is used")

    fixture = load_fixture()
    raw = args.raw.read_text(encoding="utf-8", errors="replace")
    sanitized = sanitize_text(raw, fixture)
    if fixture:
        for field in _FIXTURE_FIELDS:
            value = fixture.get(field)
            if isinstance(value, str) and value and value in sanitized:
                raise SystemExit(f"Sanitization failed for fixture field: {field}")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(sanitized, encoding="utf-8")
    args.output.chmod(0o600)
    print("Sanitized local-product diagnostics; fixture credentials and tokens redacted.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

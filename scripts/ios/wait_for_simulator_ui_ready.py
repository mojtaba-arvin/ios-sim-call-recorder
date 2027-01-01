#!/usr/bin/env python3
"""Wait for the selected iOS Simulator's system UI and accessibility processes."""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
import time
from typing import Callable

REQUIRED_PROCESSES = ("SpringBoard", "backboardd", "AccessibilityUIServer")


def parse_running_processes(output: str) -> set[str]:
    found: set[str] = set()
    for line in output.splitlines():
        command = line.strip()
        for name in REQUIRED_PROCESSES:
            if command == name or command.endswith("/" + name):
                found.add(name)
    return found


def _text(value: str | bytes | None) -> str:
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return value or ""


def wait_for_simulator_ui(
    device_id: str,
    timeout_seconds: int,
    *,
    run_fn: Callable = subprocess.run,
    sleep_fn: Callable = time.sleep,
    monotonic_fn: Callable = time.monotonic,
) -> set[str]:
    if not device_id:
        raise ValueError("device_id is required")
    if timeout_seconds < 30 or timeout_seconds > 900:
        raise ValueError("Simulator UI readiness timeout must be between 30 and 900 seconds")

    started = monotonic_fn()
    deadline = started + timeout_seconds
    last_output = ""
    last_error = ""
    found: set[str] = set()
    attempt = 0

    while True:
        remaining = deadline - monotonic_fn()
        if remaining <= 0:
            missing = sorted(set(REQUIRED_PROCESSES) - found)
            detail = last_output.strip()[-2000:] or last_error.strip()[-2000:] or "no process inventory"
            raise SystemExit(
                "Selected Simulator system UI did not become ready within "
                f"{timeout_seconds}s; missing={missing}; last_process_inventory={detail}"
            )

        attempt += 1
        command = ["xcrun", "simctl", "spawn", device_id, "ps", "-axo", "command"]
        try:
            result = run_fn(
                command,
                capture_output=True,
                text=True,
                timeout=max(1, min(10, int(remaining))),
                check=False,
            )
        except subprocess.TimeoutExpired as error:
            last_output = _text(error.stdout)
            last_error = _text(error.stderr) or "simulator process inventory timed out"
        else:
            last_output = _text(result.stdout)
            last_error = _text(result.stderr)
            if result.returncode == 0:
                found = parse_running_processes(last_output)
                if set(REQUIRED_PROCESSES).issubset(found):
                    elapsed = int(monotonic_fn() - started)
                    print(
                        "Selected Simulator system UI is ready "
                        f"after {elapsed}s: {', '.join(REQUIRED_PROCESSES)}",
                        flush=True,
                    )
                    return found

        missing = sorted(set(REQUIRED_PROCESSES) - found)
        print(
            f"Waiting for selected Simulator system UI (attempt={attempt}, missing={missing}).",
            flush=True,
        )
        sleep_fn(min(5, max(0, deadline - monotonic_fn())))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device-id", required=True)
    parser.add_argument("--timeout-seconds", required=True, type=int)
    args = parser.parse_args()
    wait_for_simulator_ui(args.device_id, args.timeout_seconds)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

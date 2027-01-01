#!/usr/bin/env python3
"""Boot only the already-selected iOS Simulator and launch its GUI."""
from __future__ import annotations

import re
import subprocess
import sys
from typing import Callable

_DEVICE_ID = re.compile(r"^[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$")


def _run(
    command: list[str],
    *,
    timeout_seconds: int,
    run_fn: Callable,
    capture_output: bool = False,
) -> subprocess.CompletedProcess:
    try:
        return run_fn(
            command,
            check=True,
            text=True,
            timeout=timeout_seconds,
            capture_output=capture_output,
        )
    except subprocess.TimeoutExpired as error:
        print(
            f"Selected Simulator command exceeded its {timeout_seconds}s hard timeout.",
            file=sys.stderr,
        )
        raise SystemExit(124) from error
    except subprocess.CalledProcessError as error:
        detail = error.stderr or error.stdout or ""
        if detail:
            print(str(detail)[-4000:], file=sys.stderr)
        print(
            f"Selected Simulator command failed with exit status {error.returncode}.",
            file=sys.stderr,
        )
        raise SystemExit(error.returncode or 1) from error


def boot_selected_simulator(
    device_id: str,
    *,
    run_fn: Callable | None = None,
) -> str:
    if not isinstance(device_id, str) or not _DEVICE_ID.fullmatch(device_id):
        raise SystemExit("A valid selected Simulator UDID is required.")

    runner = run_fn or subprocess.run
    inventory = _run(
        ["xcrun", "simctl", "list", "devices", "available"],
        timeout_seconds=30,
        run_fn=runner,
        capture_output=True,
    )
    matching = [
        line for line in (inventory.stdout or "").splitlines()
        if device_id in line
    ]
    if len(matching) != 1:
        raise SystemExit(
            "The previously selected Simulator UDID was not found exactly once "
            "in the available-device inventory."
        )

    state_line = matching[0]
    if "(Booted)" not in state_line:
        if "(Shutdown)" not in state_line:
            raise SystemExit(
                "The previously selected Simulator is in an unexpected state; "
                "refusing to select or boot another device."
            )
        _run(
            ["xcrun", "simctl", "boot", device_id],
            timeout_seconds=30,
            run_fn=runner,
        )

    _run(
        ["open", "-a", "Simulator"],
        timeout_seconds=30,
        run_fn=runner,
    )
    boot_status = _run(
        ["xcrun", "simctl", "bootstatus", device_id, "-b"],
        timeout_seconds=360,
        run_fn=runner,
        capture_output=True,
    )
    detail = boot_status.stdout or boot_status.stderr or ""
    if detail:
        print(str(detail)[-2000:], flush=True)
    print(
        f"Selected Simulator bootstatus completed for UDID {device_id}.",
        flush=True,
    )
    return device_id


def main() -> int:
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device-id", required=True)
    args = parser.parse_args()
    boot_selected_simulator(args.device_id)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Run the integrated GHif/VoxPipe startup with an inner deadline and process cleanup."""

from __future__ import annotations

import os
import signal
import subprocess
import sys
import time
from pathlib import Path


def main() -> int:
    timeout_seconds = int(os.environ.get("GHIF_PRODUCT_STARTUP_TIMEOUT_SECONDS", "1500"))
    if timeout_seconds < 60 or timeout_seconds > 1800:
        raise SystemExit("GHIF_PRODUCT_STARTUP_TIMEOUT_SECONDS must be between 60 and 1800.")

    command = [sys.executable, "scripts/product_dev.py", "up"]
    started = time.monotonic()
    print(f"Starting integrated backend; hard deadline={timeout_seconds}s.", flush=True)
    process = subprocess.Popen(command, cwd=Path.cwd(), start_new_session=True)
    try:
        return_code = process.wait(timeout=timeout_seconds)
    except subprocess.TimeoutExpired:
        elapsed = int(time.monotonic() - started)
        print(
            f"Integrated backend startup exceeded {timeout_seconds}s after {elapsed}s; "
            "terminating its process group so failure diagnostics can run.",
            file=sys.stderr,
            flush=True,
        )
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
        return_code = 124

    elapsed = time.monotonic() - started
    print(f"Integrated backend startup process finished in {elapsed:.1f}s (exit={return_code}).", flush=True)
    return return_code


if __name__ == "__main__":
    raise SystemExit(main())

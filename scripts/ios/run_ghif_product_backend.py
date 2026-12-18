#!/usr/bin/env python3
"""Run a backend build/start stage with an inner deadline and process-group cleanup."""

from __future__ import annotations

import os
import signal
import subprocess
import sys
import time
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in {"prepare", "start"}:
        raise SystemExit("Usage: run_ghif_product_backend.py prepare|start")
    stage = sys.argv[1]
    variable = "GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS" if stage == "prepare" else "GHIF_PRODUCT_START_TIMEOUT_SECONDS"
    default = "2400" if stage == "prepare" else "420"
    timeout_seconds = int(os.environ.get(variable, default))
    upper_bound = 2700 if stage == "prepare" else 600
    if timeout_seconds < 30 or timeout_seconds > upper_bound:
        raise SystemExit(f"{variable} must be between 30 and {upper_bound}.")

    script = Path(__file__).with_name(
        "prepare_ghif_product_backend.py" if stage == "prepare" else "start_ghif_product_backend.py"
    )
    command = [sys.executable, str(script)]
    started = time.monotonic()
    print(f"Integrated backend {stage} stage started; hard deadline={timeout_seconds}s.", flush=True)
    process = subprocess.Popen(command, cwd=Path.cwd(), start_new_session=True)
    try:
        return_code = process.wait(timeout=timeout_seconds)
    except subprocess.TimeoutExpired:
        elapsed = int(time.monotonic() - started)
        print(
            f"Integrated backend {stage} stage exceeded {timeout_seconds}s after {elapsed}s; "
            "terminating its process group so diagnostics can run.",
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
    print(f"Integrated backend {stage} stage finished in {elapsed:.1f}s (exit={return_code}).", flush=True)
    return return_code


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Run a command with a hard timeout while streaming its combined output."""

from __future__ import annotations

import argparse
import os
import signal
import subprocess
import sys
import threading


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout-seconds", type=int, required=True)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        parser.error("a command is required after --")
    if args.timeout_seconds < 1:
        parser.error("--timeout-seconds must be positive")

    print(f"Running {command[0]} with a {args.timeout_seconds}s hard timeout.", flush=True)
    try:
        process = subprocess.Popen(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            bufsize=1,
            start_new_session=True,
        )
    except OSError as exc:
        print(f"Could not start command: {exc}", file=sys.stderr, flush=True)
        return 127

    def stream_output() -> None:
        assert process.stdout is not None
        for line in process.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()

    output_thread = threading.Thread(target=stream_output, name="command-output", daemon=True)
    output_thread.start()

    try:
        return_code = process.wait(timeout=args.timeout_seconds)
    except subprocess.TimeoutExpired:
        print(
            f"Command exceeded {args.timeout_seconds}s; terminating its process group.",
            file=sys.stderr,
            flush=True,
        )
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=30)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
        output_thread.join(timeout=10)
        return 124

    output_thread.join()
    print(f"Command exited with status {return_code}.", flush=True)
    return return_code


if __name__ == "__main__":
    raise SystemExit(main())

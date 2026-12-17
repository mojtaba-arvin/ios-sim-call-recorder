#!/usr/bin/env python3
"""Capture bounded Docker Compose diagnostics for the GHif/VoxPipe iOS E2E."""

from __future__ import annotations

import argparse
import subprocess
from pathlib import Path
from typing import Sequence


_SERVICES = (
    "ghif-postgres",
    "voxpipe-postgres",
    "ghif-api",
    "ghif-worker",
    "voxpipe-api",
    "voxpipe-worker",
    "voxpipe-workflow-worker",
)


def _text(value: str | bytes | None) -> str:
    if value is None:
        return ""
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return value


def run_bounded(
    label: str,
    command: Sequence[str],
    *,
    cwd: Path,
    timeout: int,
) -> str:
    lines = [f"=== {label} ===", f"timeout_seconds={timeout}"]
    try:
        result = subprocess.run(
            list(command),
            cwd=cwd,
            check=False,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as exc:
        lines.append(f"command timed out after {timeout} seconds")
        partial = _text(exc.stdout) + _text(exc.stderr)
        if partial:
            lines.append(partial)
        return "\n".join(lines)
    except OSError as exc:
        lines.append(f"command could not be started: {type(exc).__name__}: {exc}")
        return "\n".join(lines)

    lines.append(f"exit_code={result.returncode}")
    output = (result.stdout or "") + (result.stderr or "")
    if output:
        lines.append(output.rstrip())
    return "\n".join(lines)


def capture_diagnostics(compose_dir: Path, per_command_timeout: int, logs_timeout: int) -> str:
    compose = [
        "docker",
        "compose",
        "--env-file",
        ".env.product.local",
        "-f",
        "compose.product.yaml",
    ]
    sections = [
        run_bounded(
            "Compose service snapshot",
            [*compose, "ps", "-a"],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
        run_bounded(
            "PostgreSQL and application service logs",
            [
                *compose,
                "logs",
                "--no-color",
                "--timestamps",
                "--tail=240",
                *_SERVICES,
            ],
            cwd=compose_dir,
            timeout=logs_timeout,
        ),
    ]

    inspect_format = (
        "service={{.Name}} status={{.State.Status}} exit_code={{.State.ExitCode}} "
        "oom_killed={{.State.OOMKilled}} restart_count={{.RestartCount}} "
        "started_at={{.State.StartedAt}} finished_at={{.State.FinishedAt}} "
        "health={{if .State.Health}}{{.State.Health.Status}}{{else}}not-configured{{end}}"
    )
    for service in _SERVICES:
        lookup = run_bounded(
            f"Find container for {service}",
            [*compose, "ps", "-aq", service],
            cwd=compose_dir,
            timeout=per_command_timeout,
        )
        sections.append(lookup)
        container_ids = [
            line.strip()
            for line in lookup.splitlines()
            if line.strip() and not line.startswith("===") and not line.startswith("timeout_seconds=")
            and not line.startswith("exit_code=") and not line.startswith("command ")
        ]
        if container_ids:
            sections.append(
                run_bounded(
                    f"Container lifecycle state for {service}",
                    ["docker", "inspect", f"--format={inspect_format}", container_ids[0]],
                    cwd=compose_dir,
                    timeout=per_command_timeout,
                )
            )
        else:
            sections.append(f"=== Container lifecycle state for {service} ===\ncontainer=missing")

    sections.extend(
        [
            run_bounded(
                "Docker storage summary",
                ["docker", "system", "df"],
                cwd=compose_dir,
                timeout=per_command_timeout,
            ),
            run_bounded(
                "Runner filesystem summary",
                ["df", "-h"],
                cwd=compose_dir,
                timeout=per_command_timeout,
            ),
        ]
    )
    return "\n\n".join(sections) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--compose-dir", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--timeout-seconds", type=int, default=20)
    parser.add_argument("--logs-timeout-seconds", type=int, default=45)
    args = parser.parse_args()

    if args.timeout_seconds < 1 or args.logs_timeout_seconds < 1:
        parser.error("timeouts must be positive")

    output = capture_diagnostics(
        args.compose_dir,
        args.timeout_seconds,
        args.logs_timeout_seconds,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(output, encoding="utf-8")
    args.output.chmod(0o600)
    print("Captured bounded Docker diagnostics; sanitization follows.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

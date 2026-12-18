#!/usr/bin/env python3
"""Capture bounded Docker diagnostics for the GHif/VoxPipe iOS E2E."""

from __future__ import annotations

import argparse
import re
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
_CONTAINER_ID = re.compile(r"^[0-9a-f]{12,64}$")
_CONTAINER_FORMAT = '{{.ID}}|{{.Names}}|{{.Status}}|{{.Label "com.docker.compose.service"}}'
_INSPECT_FORMAT = (
    'name={{.Name}} service={{index .Config.Labels "com.docker.compose.service"}} '
    "status={{.State.Status}} exit_code={{.State.ExitCode}} "
    "oom_killed={{.State.OOMKilled}} restart_count={{.RestartCount}} "
    "started_at={{.State.StartedAt}} finished_at={{.State.FinishedAt}} "
    "{{if .State.Health}}health={{.State.Health.Status}}{{else}}health=not-configured{{end}}"
)
_LOG_TAIL_LINES = 240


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


def _container_rows(snapshot: str) -> list[tuple[str, str, str, str]]:
    rows: list[tuple[str, str, str, str]] = []
    for line in snapshot.splitlines():
        fields = line.split("|", 3)
        if len(fields) != 4:
            continue
        container_id, name, status, service = (field.strip() for field in fields)
        if _CONTAINER_ID.fullmatch(container_id) and service in _SERVICES:
            rows.append((container_id, name, status, service))
    return rows


def capture_diagnostics(compose_dir: Path, per_command_timeout: int, logs_timeout: int) -> str:
    # Query Docker directly. Docker Compose CLI commands repeatedly hung on the
    # Intel runner during the OTP failure, preventing collection of DB logs.
    snapshot = run_bounded(
        "Docker Compose service snapshot",
        [
            "docker",
            "ps",
            "-a",
            "--no-trunc",
            "--filter",
            "label=com.docker.compose.project=ghif-product",
            "--format",
            _CONTAINER_FORMAT,
        ],
        cwd=compose_dir,
        timeout=per_command_timeout,
    )
    rows = _container_rows(snapshot)
    sections = [snapshot]

    container_ids = list(dict.fromkeys(row[0] for row in rows))
    if container_ids:
        sections.append(
            run_bounded(
                "Container lifecycle state",
                ["docker", "inspect", f"--format={_INSPECT_FORMAT}", *container_ids],
                cwd=compose_dir,
                timeout=per_command_timeout,
            )
        )

    for service in _SERVICES:
        service_rows = [row for row in rows if row[3] == service]
        if not service_rows:
            sections.append(f"=== Container logs for {service} ===\ncontainer=missing")
            continue
        for container_id, name, _status, _service in service_rows:
            sections.append(
                run_bounded(
                    f"Container logs for {service} ({name})",
                    ["docker", "logs", "--timestamps", f"--tail={_LOG_TAIL_LINES}", container_id],
                    cwd=compose_dir,
                    timeout=logs_timeout,
                )
            )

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
    parser.add_argument("--timeout-seconds", type=int, default=15)
    parser.add_argument("--logs-timeout-seconds", type=int, default=20)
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
    print("Captured bounded Docker daemon diagnostics; sanitization follows.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Capture bounded Docker Desktop diagnostics for the GHif/VoxPipe iOS E2E."""

from __future__ import annotations

import argparse
import re
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Sequence

_SERVICES = (
    "ghif-postgres", "ghif-minio", "ghif-minio-ready", "ghif-api", "ghif-worker",
    "voxpipe-postgres", "voxpipe-bootstrap", "voxpipe-storage-init",
    "voxpipe-model-volume-init", "voxpipe-model-init",
    "voxpipe-api", "voxpipe-worker", "voxpipe-workflow-worker", "voxpipe-fault-proxy",
)
_CONTAINER_ID = re.compile(r"^[0-9a-f]{12,64}$")
_CONTAINER_FORMAT = '{{.ID}}|{{.Names}}|{{.Status}}|{{.Label "com.docker.compose.service"}}|{{.Label "com.docker.compose.project"}}'
_INSPECT_FORMAT = (
    'name={{.Name}} service={{index .Config.Labels "com.docker.compose.service"}} '
    'project={{index .Config.Labels "com.docker.compose.project"}} '
    "status={{.State.Status}} exit_code={{.State.ExitCode}} "
    "oom_killed={{.State.OOMKilled}} restart_count={{.RestartCount}} "
    "started_at={{.State.StartedAt}} finished_at={{.State.FinishedAt}} "
    "{{if .State.Health}}health={{.State.Health.Status}} health_failing_streak={{.State.Health.FailingStreak}}{{else}}health=not-configured health_failing_streak=not-configured{{end}}"
)
_COMPOSE = (
    "docker", "compose", "--env-file", ".env.product.local",
    "-f", "compose.product.yaml", "-f", "compose.product.e2e.yaml",
    "-f", "compose.product.published-ghif-images.yaml",
)
_LOG_TAIL_LINES = 240
_EXPECTED_COMPOSE_PROJECT = "ghif-product"


def _text(value: str | bytes | None) -> str:
    if value is None:
        return ""
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return value


def run_bounded(label: str, command: Sequence[str], *, cwd: Path, timeout: int) -> str:
    lines = [f"=== {label} ===", f"timeout_seconds={timeout}"]
    try:
        result = subprocess.run(
            list(command), cwd=cwd, check=False, capture_output=True, text=True, timeout=timeout
        )
    except subprocess.TimeoutExpired as exc:
        lines.append(f"command timed out after {timeout} seconds")
        partial = _text(exc.stdout) + _text(exc.stderr)
        if partial:
            lines.append(partial)
        return "\n".join(lines)
    except OSError as exc:
        lines.append(f"command could not be started: {type(exc).__name__}")
        return "\n".join(lines)
    lines.append(f"exit_code={result.returncode}")
    output = (result.stdout or "") + (result.stderr or "")
    if output:
        lines.append(output.rstrip())
    return "\n".join(lines)


def _container_rows(snapshot: str) -> list[tuple[str, str, str, str, str]]:
    rows = []
    for line in snapshot.splitlines():
        fields = line.split("|", 4)
        if len(fields) != 5:
            continue
        container_id, name, status, service, project = (field.strip() for field in fields)
        if _CONTAINER_ID.fullmatch(container_id) and service in _SERVICES:
            rows.append((container_id, name, status, service, project))
    return rows


def capture_diagnostics(
    compose_dir: Path,
    per_command_timeout: int,
    logs_timeout: int,
    phase: str = "failure",
) -> str:
    sections = [f"=== Diagnostic phase: {phase} ===", f"compose_directory_exists={compose_dir.is_dir()}"]
    sections.extend([
        run_bounded(
            "Docker client/server version",
            ["docker", "version", "--format", "{{.Client.Version}}|{{.Server.Version}}|{{.Server.Os}}|{{.Server.Arch}}"],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
        run_bounded(
            "Docker daemon health and capacity",
            ["docker", "info", "--format", "{{.ServerVersion}}|{{.OperatingSystem}}|{{.OSType}}|{{.Architecture}}|{{.NCPU}}|{{.MemTotal}}"],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
        run_bounded("Docker context", ["docker", "context", "show"], cwd=compose_dir, timeout=per_command_timeout),
        run_bounded(
            "Runner process resource snapshot",
            ["ps", "-axo", "pid,ppid,%cpu,%mem,stat,etime,comm"],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
        run_bounded(
            "Simulator booted-device snapshot",
            ["xcrun", "simctl", "list", "devices", "booted"],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
        run_bounded(
            "Simulator runtime inventory",
            ["xcrun", "simctl", "list", "runtimes"],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
        run_bounded(
            "CoreAudio simulator migration logs",
            ["log", "show", "--last", "10m", "--style", "compact", "--info", "--predicate", 'process == "HAENDataMigrator" OR process == "com.apple.coreaudio.HAENDataMigrator"'],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
        run_bounded(
            "Booted Simulator CoreAudio migration logs",
            ["xcrun", "simctl", "spawn", "booted", "log", "show", "--last", "10m", "--style", "compact", "--info", "--predicate", 'process == "HAENDataMigrator" OR process == "com.apple.coreaudio.HAENDataMigrator"'],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
    ])

    compose_ids = run_bounded(
        "Docker Compose project container snapshot",
        [*_COMPOSE, "ps", "-a", "--format", "table {{.Name}}|{{.State}}|{{.Service}}"],
        cwd=compose_dir,
        timeout=per_command_timeout,
    )
    sections.append(compose_ids)

    snapshot = run_bounded(
        "Docker daemon container snapshot",
        ["docker", "ps", "-a", "--no-trunc", "--filter", "label=com.docker.compose.project=ghif-product", "--filter", "label=com.docker.compose.service", "--format", _CONTAINER_FORMAT],
        cwd=compose_dir,
        timeout=per_command_timeout,
    )
    rows = _container_rows(snapshot)
    sections.append(
        "=== GHif/VoxPipe container snapshot (IDs withheld) ===\n"
        + f"container_count={len(rows)}\n"
        + "\n".join(f"name={name} service={service} project={project} status={status}" for _id, name, status, service, project in rows)
    )
    container_ids = list(dict.fromkeys(row[0] for row in rows))
    if container_ids:
        sections.append(run_bounded(
            "Docker container resource snapshot",
            ["docker", "stats", "--no-stream", "--format", "{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}|{{.MemPerc}}", *container_ids],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ))
    else:
        sections.append("=== Docker container resource snapshot ===\ncontainer=missing")
    if container_ids:
        sections.append(run_bounded(
            "Container lifecycle state",
            ["docker", "inspect", f"--format={_INSPECT_FORMAT}", *container_ids],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ))
    for service in _SERVICES:
        service_rows = [row for row in rows if row[3] == service and row[4] == _EXPECTED_COMPOSE_PROJECT]
        if not service_rows:
            sections.append(f"=== Container logs for {service} ===\ncontainer=missing")
            continue
        for container_id, name, _status, _service, _project in service_rows:
            sections.append(run_bounded(
                f"Container logs for {service} ({name})",
                ["docker", "logs", "--timestamps", f"--tail={_LOG_TAIL_LINES}", container_id],
                cwd=compose_dir,
                timeout=logs_timeout,
            ))

    event_until = datetime.now(timezone.utc).isoformat(timespec="seconds")
    sections.extend([
        run_bounded(
            "Recent Docker container lifecycle events",
            ["docker", "events", "--since", "10m", "--until", event_until, "--filter", "type=container", "--filter", "label=com.docker.compose.project=ghif-product", "--format", "{{.Time}}|{{.Action}}|{{.Actor.Attributes.name}}|{{.Actor.Attributes.image}}"],
            cwd=compose_dir,
            timeout=per_command_timeout,
        ),
        run_bounded("Docker storage summary", ["docker", "system", "df"], cwd=compose_dir, timeout=per_command_timeout),
        run_bounded("Runner filesystem capacity", ["df", "-h"], cwd=compose_dir, timeout=per_command_timeout),
        run_bounded("Runner filesystem inode capacity", ["df", "-i"], cwd=compose_dir, timeout=per_command_timeout),
    ])
    return "\n\n".join(sections) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--compose-dir", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--phase", choices=("before-start", "before-otp", "after-otp", "failure"), default="failure")
    parser.add_argument("--timeout-seconds", type=int, default=15)
    parser.add_argument("--logs-timeout-seconds", type=int, default=20)
    args = parser.parse_args()
    if args.timeout_seconds < 1 or args.logs_timeout_seconds < 1:
        parser.error("timeouts must be positive")
    output = capture_diagnostics(args.compose_dir, args.timeout_seconds, args.logs_timeout_seconds, args.phase)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(output, encoding="utf-8")
    args.output.chmod(0o600)
    print(f"Captured bounded Docker Desktop diagnostics for phase={args.phase}; sanitization follows.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

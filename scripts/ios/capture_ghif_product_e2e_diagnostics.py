#!/usr/bin/env python3
"""Capture bounded, sanitized GHif/VoxPipe Compose and Docker diagnostics."""

from __future__ import annotations

import argparse
import json
import subprocess
from pathlib import Path

try:
    from .sanitize_ghif_product_e2e_log import sanitize_text
except ImportError:
    from sanitize_ghif_product_e2e_log import sanitize_text


def run(label: str, command: list[str], cwd: Path, timeout: int = 25) -> str:
    try:
        result = subprocess.run(
            command,
            cwd=cwd,
            check=False,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        output = (result.stdout or "") + (result.stderr or "")
        return f"## {label} (exit={result.returncode})\n{output[-80000:]}\n"
    except subprocess.TimeoutExpired:
        return f"## {label}\nCommand timed out after {timeout}s.\n"
    except OSError as error:
        return f"## {label}\nCommand unavailable: {type(error).__name__}.\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--compose-directory", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--fixture", type=Path)
    args = parser.parse_args()

    directory = args.compose_directory.resolve()
    if not directory.is_dir():
        raise SystemExit("Compose directory is missing.")

    compose = [
        "docker", "compose", "--env-file", ".env.product.local",
        "-f", "compose.product.yaml", "-f", "compose.product.e2e.yaml",
    ]
    sections = [
        "GHif + VoxPipe integrated product E2E failure diagnostics",
        run("Compose service state", compose + ["ps", "--all"], directory),
        run(
            "Compose service logs (including both PostgreSQL services)",
            compose + ["logs", "--no-color", "--tail=120"],
            directory,
            timeout=35,
        ),
        run(
            "Container lifecycle / restart / OOM state",
            [
                "sh", "-c",
                "ids=$(docker compose --env-file .env.product.local -f compose.product.yaml "
                "-f compose.product.e2e.yaml ps -aq); "
                "if [ -n \"$ids\" ]; then docker inspect --format "
                "'{{.Name}} status={{.State.Status}} exit={{.State.ExitCode}} "
                "oom={{.State.OOMKilled}} restarts={{.RestartCount}} "
                "started={{.State.StartedAt}} finished={{.State.FinishedAt}}' $ids; "
                "else echo 'No Compose containers found'; fi",
            ],
            directory,
        ),
        run(
            "Docker daemon capacity",
            ["docker", "info", "--format", "server={{.ServerVersion}} cpus={{.NCPU}} memory={{.MemTotal}}"],
            directory,
        ),
        run("Docker disk usage", ["docker", "system", "df"], directory),
        run("Runner filesystem capacity", ["df", "-h"], directory),
    ]

    fixture = None
    if args.fixture and args.fixture.is_file():
        try:
            fixture = json.loads(args.fixture.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            fixture = None

    sanitized = sanitize_text("\n".join(sections), fixture)
    if fixture:
        for field in ("phone", "otp", "challenge_id"):
            value = fixture.get(field)
            if isinstance(value, str) and value and value in sanitized:
                raise SystemExit(f"Sanitization failed for fixture field: {field}")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(sanitized, encoding="utf-8")
    args.output.chmod(0o600)
    print("Captured bounded, sanitized GHif/VoxPipe and Docker diagnostics.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

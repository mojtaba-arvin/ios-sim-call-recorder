#!/usr/bin/env python3
"""Start prebuilt GHif/VoxPipe services and verify every critical health check."""

from __future__ import annotations

import os
import subprocess
import sys
import time
from pathlib import Path


_REQUIRED_HEALTHY_SERVICES = (
    "ghif-postgres",
    "ghif-api",
    "ghif-worker",
    "voxpipe-postgres",
    "voxpipe-api",
    "voxpipe-workflow-worker",
)


def wait_for_compose_health(product_dev, timeout_seconds: int = 240) -> None:
    deadline = time.monotonic() + timeout_seconds
    last_states: dict[str, str] = {}

    while time.monotonic() < deadline:
        pending = []
        for service in _REQUIRED_HEALTHY_SERVICES:
            container = product_dev.compose("ps", "-q", service, check=False, capture_output=True, timeout_seconds=15).stdout.strip()
            if not container:
                last_states[service] = "container-missing"
                pending.append(service)
                continue
            result = subprocess.run(
                [
                    "docker", "inspect", "--format",
                    "{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}",
                    container,
                ],
                check=False,
                capture_output=True,
                text=True,
                timeout=10,
            )
            state = result.stdout.strip() if result.returncode == 0 else "inspect-failed"
            last_states[service] = state
            if state != "running healthy":
                pending.append(service)

        if not pending:
            return
        time.sleep(3)

    detail = ", ".join(f"{service}={last_states.get(service, 'unknown')}" for service in _REQUIRED_HEALTHY_SERVICES)
    raise TimeoutError(f"Integrated backend service health deadline exceeded ({timeout_seconds}s): {detail}")


def main() -> int:
    ghif_root = Path(os.environ.get("GHIF_PRODUCT_CHECKOUT", "ghif")).resolve()
    scripts = ghif_root / "scripts"
    if not (scripts / "product_dev.py").is_file():
        raise SystemExit("Pinned GHif product_dev.py checkout is missing.")
    sys.path.insert(0, str(scripts))
    import product_dev

    values = product_dev.write_environment_file()
    product_dev.compose("up", "--detach", "--no-build")
    wait_for_compose_health(product_dev, timeout_seconds=240)
    product_dev.wait_for_api(timeout_seconds=30)
    account_id, _device_id, _access_token = product_dev.provision_test_identity()
    if account_id == values["VOXPIPE_TENANT_ID"]:
        raise SystemExit("GHif account and VoxPipe tenant identifiers must remain independent.")
    print("Integrated GHif API, worker, both PostgreSQL services and VoxPipe workflow worker are healthy.", flush=True)
    print("Disposable OTP identity provisioned; no OTP, access token, service credential, or account identifier was printed.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

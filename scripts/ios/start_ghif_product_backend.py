#!/usr/bin/env python3
"""Start the GHif product stack in resource-aware, independently verified phases."""

from __future__ import annotations

import os
import subprocess
import sys
import time
from pathlib import Path


_CORE_HEALTHY_SERVICES = ("ghif-postgres", "ghif-api")
_CORE_COMPLETED_SERVICES = ("ghif-minio-ready",)
_PROCESSING_HEALTHY_SERVICES = (
    "voxpipe-postgres",
    "voxpipe-api",
    "voxpipe-workflow-worker",
    "voxpipe-fault-proxy",
    "ghif-worker",
)
_PROCESSING_COMPLETED_SERVICES = (
    "voxpipe-bootstrap",
    "voxpipe-storage-init",
    "voxpipe-model-volume-init",
    "voxpipe-model-init",
)

# Kept as a compatibility alias for the existing guardrail tests.
_REQUIRED_HEALTHY_SERVICES = _CORE_HEALTHY_SERVICES


def wait_for_compose_health(
    product_dev,
    timeout_seconds: int = 240,
    *,
    healthy_services: tuple[str, ...] = _CORE_HEALTHY_SERVICES,
    completed_services: tuple[str, ...] = _CORE_COMPLETED_SERVICES,
) -> None:
    deadline = time.monotonic() + timeout_seconds
    last_states: dict[str, str] = {}
    services = (*healthy_services, *completed_services)

    while time.monotonic() < deadline:
        pending = []
        remaining_seconds = max(1, int(deadline - time.monotonic()))
        try:
            # Query every Compose service in one Docker API request. Repeating
            # one "compose ps" request per service multiplied daemon latency
            # and could exhaust the readiness deadline on cold macOS runners.
            containers = product_dev.compose(
                "ps", "-a", "-q",
                check=False,
                capture_output=True,
                timeout_seconds=min(30, remaining_seconds),
            ).stdout.splitlines()
        except subprocess.TimeoutExpired:
            last_states = {service: "compose-query-timeout" for service in services}
            time.sleep(min(3, max(0, deadline - time.monotonic())))
            continue

        container_ids = [container.strip() for container in containers if container.strip()]
        state_by_service: dict[str, list[str]] = {}
        if container_ids:
            remaining_seconds = max(1, int(deadline - time.monotonic()))
            try:
                result = subprocess.run(
                    [
                        "docker", "inspect", "--format",
                        '{{ index .Config.Labels "com.docker.compose.service" }} '
                        '{{.State.Status}} '
                        '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.ExitCode}}{{end}}',
                        *container_ids,
                    ],
                    check=False,
                    capture_output=True,
                    text=True,
                    timeout=min(30, remaining_seconds),
                )
            except subprocess.TimeoutExpired:
                last_states = {service: "inspect-timeout" for service in services}
                time.sleep(min(3, max(0, deadline - time.monotonic())))
                continue

            if result.returncode == 0:
                for line in result.stdout.splitlines():
                    fields = line.strip().split(maxsplit=2)
                    if len(fields) == 3:
                        state_by_service.setdefault(fields[0], []).append(
                            f"{fields[1]} {fields[2]}"
                        )

        for service in services:
            observed = state_by_service.get(service, [])
            if not observed:
                last_states[service] = "container-missing"
                pending.append(service)
                continue
            expected_state = "running healthy" if service in healthy_services else "exited 0"
            last_states[service] = "|".join(observed)
            if any(state != expected_state for state in observed):
                pending.append(service)

        if not pending:
            return
        time.sleep(min(3, max(0, deadline - time.monotonic())))

    detail = ", ".join(f"{service}={last_states.get(service, 'unknown')}" for service in services)
    raise TimeoutError(
        f"Integrated backend service health deadline exceeded ({timeout_seconds}s): {detail}"
    )


def start_core_services(product_dev) -> None:
    # OTP/account flows need only GHif API, its database and MinIO. Keep the
    # CPU-heavy VoxPipe workflow and asynchronous GHif worker off until login.
    product_dev.compose(
        "up", "--detach", "--no-build",
        "ghif-api", "ghif-postgres", "ghif-minio-ready",
        timeout_seconds=600,
    )
    wait_for_compose_health(
        product_dev,
        timeout_seconds=240,
        healthy_services=_CORE_HEALTHY_SERVICES,
        completed_services=_CORE_COMPLETED_SERVICES,
    )
    product_dev.wait_for_api(timeout_seconds=30)
    account_id, _device_id, _access_token = product_dev.provision_test_identity()
    if account_id == product_dev.read_environment_file()["VOXPIPE_TENANT_ID"]:
        raise SystemExit("GHif account and VoxPipe tenant identifiers must remain independent.")
    print(
        "Core GHif API, PostgreSQL and MinIO are healthy; processing services remain stopped until OTP login.",
        flush=True,
    )
    print(
        "Disposable OTP identity provisioned; no OTP, access token, service credential, or account identifier was printed.",
        flush=True,
    )


def start_processing_services(product_dev, timeout_seconds: int = 600) -> None:
    if timeout_seconds < 60 or timeout_seconds > 600:
        raise ValueError("processing service startup timeout must be between 60 and 600 seconds")
    # Starting ghif-worker pulls in only its real processing dependencies:
    # VoxPipe DB/bootstrap/API/model/workflow worker and the E2E fault proxy.
    # The standalone VoxPipe worker is intentionally not part of this path.
    # Compose up waits for the full depends_on health/completion graph. Give
    # that graph 75% of the bounded startup budget, reserving the remainder
    # for explicit post-start health read-back and 60s for process teardown.
    phase_budget_seconds = max(60, timeout_seconds - 60)
    compose_timeout_seconds = max(
        30,
        min(phase_budget_seconds - 30, (phase_budget_seconds * 3) // 4),
    )
    health_timeout_seconds = phase_budget_seconds - compose_timeout_seconds
    product_dev.compose(
        "up", "--detach", "--no-build", "ghif-worker",
        timeout_seconds=compose_timeout_seconds,
    )
    wait_for_compose_health(
        product_dev,
        timeout_seconds=health_timeout_seconds,
        healthy_services=_PROCESSING_HEALTHY_SERVICES,
        completed_services=_PROCESSING_COMPLETED_SERVICES,
    )
    print(
        "VoxPipe API/workflow, E2E fault proxy and GHif processing worker are healthy.",
        flush=True,
    )


def load_product_dev(ghif_root: Path):
    scripts = ghif_root / "scripts"
    if not (scripts / "product_dev.py").is_file():
        raise SystemExit("Pinned GHif product_dev.py checkout is missing.")
    sys.path.insert(0, str(scripts))
    import product_dev
    return product_dev


def main() -> int:
    stage = sys.argv[1] if len(sys.argv) > 1 else "start"
    if stage not in {"start", "processing"}:
        raise SystemExit("Usage: start_ghif_product_backend.py start|processing")
    ghif_root = Path(os.environ.get("GHIF_PRODUCT_CHECKOUT", "ghif")).resolve()
    product_dev = load_product_dev(ghif_root)
    product_dev.write_environment_file()
    if stage == "start":
        start_core_services(product_dev)
    else:
        timeout_seconds = int(os.environ.get("GHIF_PRODUCT_PROCESSING_TIMEOUT_SECONDS", "600"))
        start_processing_services(product_dev, timeout_seconds=timeout_seconds)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

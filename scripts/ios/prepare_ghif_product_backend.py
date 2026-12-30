#!/usr/bin/env python3
"""Prepare secrets and build pinned services without weakening upstream compiler limits."""

from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path


def verify_ghif_dockerfile(path: Path) -> None:
    source = path.read_text(encoding="utf-8")
    if "GOGC=off GOMAXPROCS=1" not in source:
        raise SystemExit("Pinned GHif Dockerfile no longer declares its serial compiler guard; inspect upstream before building.")
    if "GOMAXPROCS=2" in source or "go build -p 2" in source:
        raise SystemExit("Pinned GHif Dockerfile contains the previously failing parallel compiler override; refusing to mutate or build it.")
    if source.count("go build") != 4:
        raise SystemExit("Pinned GHif Dockerfile build graph changed; review its compiler resource limits before building.")


_PREBUILT_VOXPIPE_IMAGE_ENV = {
    "voxpipe-postgres": "VOXPIPE_POSTGRES_IMAGE",
    "voxpipe-bootstrap": "VOXPIPE_WORKER_IMAGE",
    "voxpipe-api": "VOXPIPE_API_IMAGE",
    "voxpipe-worker": "VOXPIPE_WORKER_IMAGE",
    "voxpipe-model-init": "VOXPIPE_WORKFLOW_WORKER_IMAGE",
    "voxpipe-workflow-worker": "VOXPIPE_WORKFLOW_WORKER_IMAGE",
}


def expected_prebuilt_voxpipe_images(source_sha: str) -> dict[str, str]:
    if not re.fullmatch(r"[0-9a-f]{40}", source_sha):
        raise SystemExit("VOXPIPE_SOURCE_SHA must be a full lowercase commit SHA.")
    return {
        "VOXPIPE_API_IMAGE": f"voxpipe-api:ci-{source_sha}",
        "VOXPIPE_WORKER_IMAGE": f"voxpipe-worker:ci-{source_sha}",
        "VOXPIPE_POSTGRES_IMAGE": f"voxpipe-postgres:ci-{source_sha}",
        "VOXPIPE_WORKFLOW_WORKER_IMAGE": f"voxpipe-workflow-worker:ci-{source_sha}",
    }


def configure_prebuilt_fault_proxy_image(content: str) -> str:
    """Reuse the attested workflow-worker Python runtime instead of pulling a mutable base image."""
    lines = content.splitlines()
    try:
        start = lines.index("  voxpipe-fault-proxy:")
    except ValueError as error:
        raise SystemExit("Pinned GHif E2E Compose override is missing voxpipe-fault-proxy.") from error

    end = next(
        (index for index in range(start + 1, len(lines)) if re.match(r"^  [A-Za-z0-9_-]+:$", lines[index])),
        len(lines),
    )
    block = lines[start + 1:end]
    block = [
        line for line in block
        if not re.match(r"^    (image|build|entrypoint|command):", line)
    ]
    replacement = [
        "    image: ${VOXPIPE_WORKFLOW_WORKER_IMAGE:?}",
        "    build: !reset null",
        '    entrypoint: ["python", "-u", "/app/voxpipe_fault_proxy.py"]',
        "    command: !reset null",
    ]
    updated = lines[:start + 1] + replacement + block + lines[end:]
    result = "\n".join(updated).rstrip() + "\n"
    if "python:3.13-alpine" in result:
        raise SystemExit("Mutable Python fault-proxy image reference remains in the prebuilt E2E Compose override.")
    return result


def configure_resource_aware_e2e_polling(content: str) -> str:
    """Avoid aggressive background polling while a native Simulator shares the host."""
    scheduler_interval = '      VOXPIPE_WORKFLOW_SCHEDULER_INTERVAL_SECONDS: "5"'
    if scheduler_interval not in content:
        lease_setting = '      VOXPIPE_WORKFLOW_LEASE_SECONDS: "60"'
        if content.count(lease_setting) != 1:
            raise SystemExit("Pinned GHif E2E workflow-worker lease setting is ambiguous.")
        content = content.replace(lease_setting, lease_setting + "\\n" + scheduler_interval, 1)
    replacements = (
        ('      VOXPIPE_WORKFLOW_POLL_INTERVAL_SECONDS: "1"', '      VOXPIPE_WORKFLOW_POLL_INTERVAL_SECONDS: "5"'),
        ("      GHIF_PROCESSING_POLL_INTERVAL: 1s", "      GHIF_PROCESSING_POLL_INTERVAL: 5s"),
        ("      GHIF_PROCESSING_RETRY_BASE_DELAY: 1s", "      GHIF_PROCESSING_RETRY_BASE_DELAY: 5s"),
        ("      GHIF_PROCESSING_RETRY_MAX_DELAY: 5s", "      GHIF_PROCESSING_RETRY_MAX_DELAY: 15s"),
        ("      interval: 2s\n      timeout: 3s\n      retries: 30\n    restart: unless-stopped",
         "      interval: 10s\n      timeout: 3s\n      retries: 30\n    restart: unless-stopped"),
    )
    for original, replacement in replacements:
        if original in content:
            if content.count(original) != 1:
                raise SystemExit("Pinned GHif E2E polling configuration is ambiguous.")
            content = content.replace(original, replacement, 1)
        elif replacement not in content:
            raise SystemExit("Pinned GHif E2E polling configuration changed; inspect upstream before patching.")
    return content


def configure_prebuilt_voxpipe_images(ghif_root: Path) -> dict[str, str]:
    source_sha = os.environ.get("VOXPIPE_SOURCE_SHA", "")
    expected = expected_prebuilt_voxpipe_images(source_sha)
    for variable, reference in expected.items():
        if os.environ.get(variable) != reference:
            raise SystemExit(f"{variable} must match the exact pinned VoxPipe source SHA.")
    compose_path = ghif_root / "compose.product.e2e.yaml"
    if not compose_path.is_file():
        raise SystemExit("Pinned GHif product E2E Compose override is missing.")
    content = compose_path.read_text(encoding="utf-8")
    marker = "# iOS product E2E: exact-source Linux-built VoxPipe images"
    lines = content.splitlines()
    if marker in content:
        for service, variable in _PREBUILT_VOXPIPE_IMAGE_ENV.items():
            required = (
                f"    image: ${{{variable}:?}}",
                "    build: !reset null",
            )
            try:
                index = lines.index(f"  {service}:")
            except ValueError as error:
                raise SystemExit(f"Prebuilt VoxPipe service override is missing: {service}") from error
            if tuple(lines[index + 1:index + 3]) != required:
                raise SystemExit(f"Prebuilt VoxPipe service override is inconsistent: {service}")
        compose_path.write_text(
            configure_resource_aware_e2e_polling(configure_prebuilt_fault_proxy_image(content)),
            encoding="utf-8",
        )
        return expected

    if not lines or lines[0].strip() != "services:":
        raise SystemExit("GHif product E2E Compose override has an unexpected root structure.")
    lines.insert(1, f"  {marker}")
    for service, variable in _PREBUILT_VOXPIPE_IMAGE_ENV.items():
        header = f"  {service}:"
        required = [
            f"    image: ${{{variable}:?}}",
            "    build: !reset null",
        ]
        if header in lines:
            index = lines.index(header)
            existing = lines[index + 1:index + 3]
            if existing == required:
                continue
            if any(line.startswith("    image:") or line.startswith("    build:") for line in existing):
                raise SystemExit(f"Conflicting existing Compose image override: {service}")
            lines[index + 1:index + 1] = required
        else:
            lines.extend(["", header, *required])
    content = "\n".join(lines).rstrip() + "\n"
    content = configure_resource_aware_e2e_polling(configure_prebuilt_fault_proxy_image(content))
    compose_path.write_text(content, encoding="utf-8")
    for service, variable in _PREBUILT_VOXPIPE_IMAGE_ENV.items():
        if f"    image: ${{{variable}:?}}" not in content:
            raise SystemExit(f"Failed to write the exact-source VoxPipe image override: {service}")
    return expected


def verify_prebuilt_voxpipe_images(source_sha: str, image_references: dict[str, str]) -> None:
    expected_label = f"https://github.com/mojtaba-arvin/voxpipe|{source_sha}"
    for reference in sorted(set(image_references.values())):
        result = subprocess.run(
            [
                "docker", "image", "inspect", reference,
                "--format",
                '{{ index .Config.Labels "org.opencontainers.image.source" }}|'
                '{{ index .Config.Labels "org.opencontainers.image.revision" }}',
            ],
            check=False,
            capture_output=True,
            text=True,
            timeout=30,
        )
        if result.returncode != 0 or result.stdout.strip() != expected_label:
            raise SystemExit(f"Prebuilt VoxPipe image is missing or has the wrong source revision: {reference}")


def build_services(product_dev) -> None:
    if product_dev.pinned_ghif_images_enabled():
        expected_services = (
            "voxpipe-postgres",
            "voxpipe-bootstrap",
            "voxpipe-api",
            "voxpipe-worker",
            "voxpipe-model-init",
            "voxpipe-workflow-worker",
        )
        services = tuple(product_dev.VOXPIPE_BUILD_SERVICES)
        if services != expected_services:
            raise SystemExit("Pinned GHif image mode requires the exact six-service VoxPipe set.")
        if os.environ.get("VOXPIPE_IMAGES_PREBUILT") == "1":
            source_sha = os.environ.get("VOXPIPE_SOURCE_SHA", "")
            expected_images = expected_prebuilt_voxpipe_images(source_sha)
            references = {
                variable: os.environ.get(variable, "")
                for variable in expected_images
            }
            if references != expected_images:
                raise SystemExit("Prebuilt VoxPipe image references do not match the pinned source SHA.")
            verify_prebuilt_voxpipe_images(source_sha, references)
            print("Using attested GHif images and exact-source Linux-built VoxPipe images; skipping Intel Docker Desktop builds.", flush=True)
            return
        print("Using attested immutable GHif API/worker images; building only the pinned VoxPipe services.", flush=True)
        product_dev.compose("build", *services)
        return
    product_dev.compose("build", "--parallel")


def main() -> int:
    ghif_root = Path(os.environ.get("GHIF_PRODUCT_CHECKOUT", "ghif")).resolve()
    dockerfile = ghif_root / "Dockerfile"
    if not dockerfile.is_file():
        raise SystemExit("Pinned GHif Dockerfile is missing.")
    verify_ghif_dockerfile(dockerfile)
    print("Verified upstream GHif compiler settings; Dockerfile is left unchanged.", flush=True)

    scripts = ghif_root / "scripts"
    if not (scripts / "product_dev.py").is_file():
        raise SystemExit("Pinned GHif product_dev.py checkout is missing.")
    if os.environ.get("VOXPIPE_IMAGES_PREBUILT") == "1":
        configure_prebuilt_voxpipe_images(ghif_root)
    sys.path.insert(0, str(scripts))
    import product_dev

    product_dev.write_environment_file()
    product_dev.ensure_minio_image()
    product_dev.compose("config", "--quiet", capture_output=True)
    if os.environ.get("VOXPIPE_IMAGES_PREBUILT") == "1":
        print("Compose configuration validated; selecting exact-source Linux-built VoxPipe images without a Docker Desktop build.", flush=True)
    else:
        print("Compose configuration validated; building the exact checked-out product services.", flush=True)
    build_services(product_dev)
    print("Integrated GHif/VoxPipe image preparation completed.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

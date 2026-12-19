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
    if marker in content:
        for reference in expected.values():
            if reference not in content:
                raise SystemExit("Existing VoxPipe image override does not match the pinned source SHA.")
        return expected

    for service, variable in _PREBUILT_VOXPIPE_IMAGE_ENV.items():
        reference = expected[variable]
        header = f"  {service}:"
        if re.search(rf"(?m)^{re.escape(header)}\\s*$", content):
            content = re.sub(
                rf"(?m)^{re.escape(header)}\\s*$",
                f"{header}\\n    image: \${{{variable}:?}}\\n    build: !reset null",
                content,
                count=1,
            )
        else:
            content = content.rstrip() + f"\\n{header}\\n    image: \${{{variable}:?}}\\n    build: !reset null\\n"
    if marker not in content:
        content = content.replace("services:\\n", f"services:\\n  {marker}\\n", 1)
    compose_path.write_text(content, encoding="utf-8")
    for reference in expected.values():
        if reference not in content and f"${{{next(key for key, value in expected.items() if value == reference)}:?}}" not in content:
            raise SystemExit("Failed to write the exact-source VoxPipe Compose image override.")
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
    print("Compose configuration validated; building the exact checked-out product services with PR-scoped BuildKit cache.", flush=True)
    build_services(product_dev)
    print("Integrated GHif/VoxPipe image preparation completed.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

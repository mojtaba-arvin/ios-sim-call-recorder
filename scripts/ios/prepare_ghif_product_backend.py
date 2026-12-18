#!/usr/bin/env python3
"""Prepare secrets and build pinned services without weakening upstream compiler limits."""

from __future__ import annotations

import os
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


def build_services(product_dev) -> None:
    if product_dev.pinned_ghif_images_enabled():
        expected = (
            "voxpipe-postgres",
            "voxpipe-bootstrap",
            "voxpipe-api",
            "voxpipe-worker",
            "voxpipe-model-init",
            "voxpipe-workflow-worker",
        )
        services = tuple(product_dev.VOXPIPE_BUILD_SERVICES)
        if services != expected:
            raise SystemExit("Pinned GHif image mode requires the exact six-service VoxPipe build set.")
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

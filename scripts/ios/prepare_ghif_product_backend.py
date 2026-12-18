#!/usr/bin/env python3
"""Prepare secrets, pull immutable utility images and build the pinned product stack."""

from __future__ import annotations

import os
import sys
from pathlib import Path


def patch_ghif_dockerfile(path: Path) -> None:
    source = path.read_text(encoding="utf-8")
    old = (
        "RUN mkdir -p /out/tmp /out/independent && chown 65532:65532 /out/tmp && \\\n"
        "    GOGC=off GOMAXPROCS=1 GOARCH=${TARGETARCH} go build"
    )
    if source.count(old) != 1:
        raise SystemExit("Pinned GHif Dockerfile build command changed; review its resource limits before patching.")
    source = source.replace(
        old,
        "RUN export GOGC=100 GOMAXPROCS=2 && mkdir -p /out/tmp /out/independent && chown 65532:65532 /out/tmp && \\\n"
        "    GOARCH=${TARGETARCH} go build",
        1,
    )
    source = source.replace(
        "GOARCH=${TARGETARCH} go build ",
        "GOARCH=${TARGETARCH} go build -p 2 ",
    )
    source = source.replace("go build -p 2 -p 2", "go build -p 2")
    if "GOGC=off" in source or source.count("go build -p 2") != 4:
        raise SystemExit("GHif Dockerfile resource patch did not cover all four Go binaries.")
    path.write_text(source, encoding="utf-8")

def main() -> int:
    ghif_root = Path(os.environ.get("GHIF_PRODUCT_CHECKOUT", "ghif")).resolve()
    dockerfile = ghif_root / "Dockerfile"
    if not dockerfile.is_file():
        raise SystemExit("Pinned GHif Dockerfile is missing.")
    patch_ghif_dockerfile(dockerfile)
    print("Applied bounded two-way Go compilation to the pinned GHif image build.", flush=True)
    scripts = ghif_root / "scripts"
    if not (scripts / "product_dev.py").is_file():
        raise SystemExit("Pinned GHif product_dev.py checkout is missing.")
    sys.path.insert(0, str(scripts))
    import product_dev

    product_dev.write_environment_file()
    product_dev.ensure_minio_image()
    product_dev.compose("config", "--quiet", capture_output=True)
    print("Compose configuration validated; building the exact checked-out GHif/VoxPipe services with PR-scoped BuildKit cache.", flush=True)
    product_dev.compose("build", "--parallel")
    print("Integrated GHif/VoxPipe image build completed.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

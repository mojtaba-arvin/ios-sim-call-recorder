#!/usr/bin/env python3
"""Prepare secrets, pull immutable utility images and build the pinned product stack."""

from __future__ import annotations

import os
import sys
from pathlib import Path


def main() -> int:
    ghif_root = Path(os.environ.get("GHIF_PRODUCT_CHECKOUT", "ghif")).resolve()
    scripts = ghif_root / "scripts"
    if not (scripts / "product_dev.py").is_file():
        raise SystemExit("Pinned GHif product_dev.py checkout is missing.")
    sys.path.insert(0, str(scripts))
    import product_dev

    product_dev.write_environment_file()
    product_dev.ensure_minio_image()
    product_dev.compose("config", "--quiet", capture_output=True)
    print("Compose configuration validated; building the exact checked-out GHif/VoxPipe services with PR-scoped BuildKit cache.", flush=True)
    product_dev.compose("build", "--parallel", "2")
    print("Integrated GHif/VoxPipe image build completed.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

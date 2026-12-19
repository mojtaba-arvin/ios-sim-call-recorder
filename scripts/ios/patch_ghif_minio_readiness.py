#!/usr/bin/env python3
"""Apply bounded MinIO readiness and optional per-image BuildKit cache overlays."""

from __future__ import annotations

import os
import re
from pathlib import Path


def add_build_cache(source: str) -> str:
    if "# CI BuildKit cache configuration" in source:
        return source

    services = {
        "ghif-api": "ghif-api",
        "ghif-worker": "ghif-worker",
        "voxpipe-postgres": "voxpipe-postgres",
        "voxpipe-bootstrap": "voxpipe-bootstrap",
        "voxpipe-api": "voxpipe-api",
        "voxpipe-worker": "voxpipe-worker",
        "voxpipe-model-init": "voxpipe-model-init",
        "voxpipe-workflow-worker": "voxpipe-workflow-worker",
    }

    def block(service: str, scope: str) -> str:
        return (
            f"  {service}:\n"
            "    build:\n"
            "      cache_from:\n"
            f"        - type=gha,scope=ghif-product-e2e-{scope}-${{GHIF_PRODUCT_E2E_CACHE_SCOPE:?set a PR-scoped cache scope}},timeout=3m\n"
            "      cache_to:\n"
            f"        - type=gha,scope=ghif-product-e2e-{scope}-${{GHIF_PRODUCT_E2E_CACHE_SCOPE:?set a PR-scoped cache scope}},mode=max,timeout=5m,ignore-error=true\n"
        )

    existing = {"ghif-worker", "voxpipe-api", "voxpipe-workflow-worker"}
    for service in existing:
        pattern = rf"(?m)^  {re.escape(service)}:\n"
        source, count = re.subn(pattern, block(service, services[service]), source, count=1)
        if count != 1:
            raise SystemExit(f"Expected exactly one {service} service in GHif E2E Compose overlay.")

    missing = [block(service, scope) for service, scope in services.items() if service not in existing]
    source = source.rstrip() + "\n\n# CI BuildKit cache configuration\n" + "".join(missing)
    return source


compose_file = Path("ghif/compose.yaml")
if not compose_file.is_file():
    raise SystemExit(f"Expected GHif compose file not found: {compose_file}")

source = compose_file.read_text(encoding="utf-8")
old = '    command: ["until wget -q -O /dev/null http://minio:9000/minio/health/live; do sleep 2; done"]'
dollar_escape = chr(36) * 2
new = (
    '    command: ["attempt=0; until wget -q -O /dev/null http://minio:9000/minio/health/live; '
    'do attempt=' + dollar_escape + '((' + dollar_escape + 'attempt + 1)); if [ ' + dollar_escape
    + "attempt -ge 90 ]; then echo 'MinIO did not become ready within 180 seconds' >&2; exit 1; fi; sleep 2; done\"]"
)
if old in source:
    source = source.replace(old, new, 1)
elif new not in source:
    raise SystemExit("Expected exactly one upstream MinIO readiness loop or its already-patched form.")
compose_file.write_text(source, encoding="utf-8")

e2e_compose_file = Path("ghif/compose.product.e2e.yaml")
if not e2e_compose_file.is_file():
    raise SystemExit(f"Expected GHif E2E Compose overlay not found: {e2e_compose_file}")
e2e_source = e2e_compose_file.read_text(encoding="utf-8")
use_prebuilt_images = (
    os.environ.get("VOXPIPE_IMAGES_PREBUILT") == "1"
    and bool(os.environ.get("GHIF_API_IMAGE", "").strip())
    and bool(os.environ.get("GHIF_WORKER_IMAGE", "").strip())
)
if use_prebuilt_images:
    e2e_compose_file.write_text(e2e_source, encoding="utf-8")
    print("Applied bounded MinIO readiness; all GHif/VoxPipe images are prebuilt and cache/build overlays are omitted.")
else:
    e2e_compose_file.write_text(add_build_cache(e2e_source), encoding="utf-8")
    print("Applied bounded 180-second MinIO readiness and PR-scoped BuildKit GHA caches to all eight built services.")

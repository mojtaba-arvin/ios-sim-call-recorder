#!/usr/bin/env python3
"""Apply a bounded MinIO readiness override to the pinned GHif E2E checkout."""

from pathlib import Path
import sys

compose_file = Path("ghif/compose.yaml")
if not compose_file.is_file():
    raise SystemExit(f"Expected GHif compose file not found: {compose_file}")

source = compose_file.read_text(encoding="utf-8")
old = '    command: ["until wget -q -O /dev/null http://minio:9000/minio/health/live; do sleep 2; done"]'
new = (
    '    command: ["attempt=0; until wget -q -O /dev/null http://minio:9000/minio/health/live; '
    "do attempt=$((attempt + 1)); if [ $attempt -ge 90 ]; then "
    "echo 'MinIO did not become ready within 180 seconds' >&2; exit 1; fi; sleep 2; done"]"
)
count = source.count(old)
if count != 1:
    raise SystemExit(
        "Expected exactly one upstream MinIO readiness loop to patch; "
        f"found {count}. Review the pinned GHif compose file before proceeding."
    )

compose_file.write_text(source.replace(old, new, 1), encoding="utf-8")
print("Applied bounded 180-second MinIO readiness override to the GHif E2E checkout.")

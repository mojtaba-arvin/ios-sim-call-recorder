#!/usr/bin/env python3
"""Pin GHif's local MinIO dependency to its published Linux/amd64 manifest."""

from __future__ import annotations

import os
import re
import subprocess
from pathlib import Path

EXPECTED_GHIF_SOURCE_SHA = "ca3bac746fd28566b8c4ec94a9407994fe6f8423"
OLD_MINIO_IMAGE = (
    "ghcr.io/coollabsio/minio@sha256:"
    "69b55a1c1c5dc285ce04db96689f5b2102317fc77a50680a1874ca6efd1c87f9"
)
NEW_MINIO_IMAGE = (
    "ghcr.io/coollabsio/minio@sha256:"
    "4f75fd76598afa23919555d1363e1fb13c632d9bcd4ce8edcf21d3cca2ed0579"
)
_IMAGE_REFERENCE = re.compile(r"^ghcr\.io/coollabsio/minio@sha256:[0-9a-f]{64}$")


def _replace_exact_image(source: str, *, context: str) -> str:
    old_count = source.count(OLD_MINIO_IMAGE)
    new_count = source.count(NEW_MINIO_IMAGE)
    if old_count == 1 and new_count == 0:
        return source.replace(OLD_MINIO_IMAGE, NEW_MINIO_IMAGE, 1)
    if old_count == 0 and new_count == 1:
        return source
    raise SystemExit(
        f"{context}: expected exactly one old or already-patched MinIO image "
        f"reference; found old={old_count}, new={new_count}"
    )


def patch_checkout(ghif_root: Path, source_sha: str, runner_arch: str) -> bool:
    if source_sha != EXPECTED_GHIF_SOURCE_SHA:
        raise SystemExit(
            "Refusing to patch an unexpected GHif source revision: "
            f"expected={EXPECTED_GHIF_SOURCE_SHA}, actual={source_sha}"
        )
    if runner_arch != "X64":
        raise SystemExit(
            "The pinned MinIO manifest is Linux/amd64 only; "
            f"GitHub runner architecture was {runner_arch!r}"
        )
    if not _IMAGE_REFERENCE.fullmatch(NEW_MINIO_IMAGE):
        raise SystemExit("The replacement MinIO image is not an immutable digest reference.")

    compose_file = ghif_root / "compose.yaml"
    product_dev_file = ghif_root / "scripts" / "product_dev.py"
    if not compose_file.is_file() or not product_dev_file.is_file():
        raise SystemExit("The exact GHif checkout is missing the expected MinIO source files.")

    compose_source = compose_file.read_text(encoding="utf-8")
    product_dev_source = product_dev_file.read_text(encoding="utf-8")
    patched_compose = _replace_exact_image(compose_source, context="ghif/compose.yaml")
    patched_product_dev = _replace_exact_image(
        product_dev_source,
        context="ghif/scripts/product_dev.py",
    )

    changed = (
        patched_compose != compose_source
        or patched_product_dev != product_dev_source
    )
    if changed:
        compose_file.write_text(patched_compose, encoding="utf-8")
        product_dev_file.write_text(patched_product_dev, encoding="utf-8")
    return changed


def main() -> None:
    workspace = Path(os.environ.get("GITHUB_WORKSPACE", Path.cwd()))
    ghif_root = workspace / "ghif"
    expected_source_sha = os.environ.get("GHIF_SOURCE_SHA", "").strip()
    runner_arch = os.environ.get("RUNNER_ARCH", "").strip()
    actual_source_sha = subprocess.run(
        ["git", "-C", str(ghif_root), "rev-parse", "HEAD"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()
    if expected_source_sha != EXPECTED_GHIF_SOURCE_SHA:
        raise SystemExit(
            "Workflow GHIF_SOURCE_SHA does not match the reviewed MinIO overlay pin."
        )
    if actual_source_sha != expected_source_sha:
        raise SystemExit(
            "GHif checkout moved before the MinIO image overlay: "
            f"expected={expected_source_sha}, actual={actual_source_sha}"
        )

    changed = patch_checkout(ghif_root, actual_source_sha, runner_arch)
    github_env = os.environ.get("GITHUB_ENV")
    if not github_env:
        raise SystemExit("GITHUB_ENV is required to record the pinned MinIO image.")
    with Path(github_env).open("a", encoding="utf-8") as handle:
        handle.write(f"GHIF_PRODUCT_MINIO_IMAGE={NEW_MINIO_IMAGE}\n")

    summary = (
        "## GHif MinIO image pin\n"
        f"- GHif source SHA: `{actual_source_sha}`\n"
        f"- MinIO image: `{NEW_MINIO_IMAGE}`\n"
        "- Platform: `linux/amd64` (immutable digest; no floating tag)\n"
        f"- Overlay applied: `{str(changed).lower()}`\n"
    )
    step_summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if step_summary:
        with Path(step_summary).open("a", encoding="utf-8") as handle:
            handle.write(summary)
    print(
        "GHif MinIO image pin verified: "
        f"source={actual_source_sha}, image={NEW_MINIO_IMAGE}, "
        f"platform=linux/amd64, overlay_applied={str(changed).lower()}"
    )


if __name__ == "__main__":
    main()

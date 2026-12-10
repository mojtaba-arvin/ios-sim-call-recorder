#!/usr/bin/env python3
"""Validate Bootstrap manifest structure and independently recorded file hashes."""
from __future__ import annotations

import hashlib
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SHA1 = re.compile(r"^[0-9a-f]{40}$")
SHA256 = re.compile(r"^[0-9a-f]{64}$")
OWNERS = {"bootstrap-managed", "repository-owned", "owner-managed", "externally-managed"}
VERIFIED = {"VERIFIED", "VERIFIED_WITH_DOCUMENTED_ADAPTATIONS"}


def fail(message: str) -> None:
    print(f"ERROR: {message}", file=sys.stderr)
    raise SystemExit(1)


def main() -> None:
    manifest_path = ROOT / "bootstrap-manifest.json"
    if not manifest_path.is_file():
        print("No Bootstrap manifest; adoption verification is not applicable.")
        return

    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as error:
        fail(f"bootstrap-manifest.json is unreadable or invalid JSON: {error}")

    if manifest.get("schema_version") != 2:
        fail("only Bootstrap Manifest schema_version 2 is supported")
    expected_repo = os.environ.get("GITHUB_REPOSITORY")
    if expected_repo and manifest.get("repository") != expected_repo:
        fail(
            "manifest repository does not match checkout: "
            f"{manifest.get('repository')!r} != {expected_repo!r}"
        )

    source_sha = manifest.get("template_provenance", {}).get("source_commit")
    if not isinstance(source_sha, str) or not SHA1.fullmatch(source_sha):
        fail("template_provenance.source_commit must be a full 40-character commit SHA")

    managed = manifest.get("desired_state", {}).get("managed_paths")
    if not isinstance(managed, dict) or not managed:
        fail("desired_state.managed_paths must be a non-empty object")

    bootstrap_paths: dict[str, str] = {}
    for path, entry in managed.items():
        if not isinstance(path, str) or not isinstance(entry, dict):
            fail(f"invalid managed path entry: {path!r}")
        owner = entry.get("owner")
        if owner not in OWNERS:
            fail(f"{path}: unsupported ownership class {owner!r}")
        if owner == "bootstrap-managed":
            digest = entry.get("sha256")
            if not isinstance(digest, str) or not SHA256.fullmatch(digest):
                fail(f"{path}: bootstrap-managed entry requires a lowercase SHA-256")
            if path.endswith("/") or Path(path).is_absolute() or ".." in Path(path).parts:
                fail(f"{path}: managed file path must be a safe regular-file path")
            bootstrap_paths[path] = digest

    if not bootstrap_paths:
        fail("manifest contains no bootstrap-managed files")

    observed = manifest.get("observed_state", {})
    status = observed.get("status", "NOT_OBSERVED")
    if status == "NOT_OBSERVED":
        print(
            "Manifest structure valid; no independent read-back is claimed "
            f"({len(bootstrap_paths)} bootstrap-managed paths)."
        )
        return
    if status not in VERIFIED:
        fail(f"unsupported observed_state.status: {status!r}")

    evidence = observed.get("managed_paths", {}).get("bootstrap_managed", {})
    recorded = evidence.get("hashes")
    if not isinstance(recorded, dict):
        fail("verified observed_state must contain bootstrap_managed.hashes")
    if set(recorded) != set(bootstrap_paths):
        missing = sorted(set(bootstrap_paths) - set(recorded))
        extra = sorted(set(recorded) - set(bootstrap_paths))
        fail(f"observed hash inventory differs; missing={missing}, extra={extra}")

    verified = 0
    for path, expected in bootstrap_paths.items():
        recorded_hash = recorded.get(path)
        if recorded_hash != expected:
            fail(f"{path}: observed hash does not match desired_state SHA-256")
        target = ROOT / path
        if target.is_symlink() or not target.is_file():
            fail(f"{path}: expected a regular file, not a symlink or missing path")
        actual = hashlib.sha256(target.read_bytes()).hexdigest()
        if actual != expected:
            fail(f"{path}: SHA-256 mismatch; expected={expected}, actual={actual}")
        verified += 1

    expected_count = evidence.get("expected_count")
    verified_count = evidence.get("sha256_verified_count")
    mismatches = evidence.get("hash_mismatches")
    if expected_count != len(bootstrap_paths):
        fail(f"expected_count={expected_count!r}; actual={len(bootstrap_paths)}")
    if verified_count != verified:
        fail(f"sha256_verified_count={verified_count!r}; actual={verified}")
    if mismatches != []:
        fail(f"hash_mismatches must be empty; observed={mismatches!r}")

    print(
        f"Bootstrap manifest verified: schema=v2, status={status}, "
        f"SHA-256={verified}/{len(bootstrap_paths)}, mismatches=0."
    )


if __name__ == "__main__":
    main()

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
SCHEMA_OBSERVATION_STATUSES = {"NOT_OBSERVED", "OBSERVED", "PARTIAL"}
LEGACY_VERIFIED_STATUSES = {"VERIFIED", "VERIFIED_WITH_DOCUMENTED_ADAPTATIONS"}


def fail(message: str) -> None:
    print(f"ERROR: {message}", file=sys.stderr)
    raise SystemExit(1)


def bootstrap_managed_paths(manifest: dict) -> dict[str, str]:
    managed = manifest.get("desired_state", {}).get("managed_paths")
    if not isinstance(managed, dict) or not managed:
        fail("desired_state.managed_paths must be a non-empty object")

    paths: dict[str, str] = {}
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
            paths[path] = digest

    if not paths:
        fail("manifest contains no bootstrap-managed files")
    return paths


def verify_actual_files(paths: dict[str, str]) -> int:
    verified = 0
    for path, expected in paths.items():
        target = ROOT / path
        if target.is_symlink() or not target.is_file():
            fail(f"{path}: expected a regular file, not a symlink or missing path")
        actual = hashlib.sha256(target.read_bytes()).hexdigest()
        if actual != expected:
            fail(f"{path}: SHA-256 mismatch; expected={expected}, actual={actual}")
        verified += 1
    return verified


def verify_legacy_observation(observed: dict, paths: dict[str, str]) -> int:
    evidence = observed.get("managed_paths", {}).get("bootstrap_managed", {})
    recorded = evidence.get("hashes")
    if not isinstance(recorded, dict):
        fail("legacy verified observed_state must contain bootstrap_managed.hashes")
    if set(recorded) != set(paths):
        missing = sorted(set(paths) - set(recorded))
        extra = sorted(set(recorded) - set(paths))
        fail(f"observed hash inventory differs; missing={missing}, extra={extra}")

    for path, expected in paths.items():
        if recorded.get(path) != expected:
            fail(f"{path}: observed hash does not match desired_state SHA-256")

    verified = verify_actual_files(paths)
    if evidence.get("expected_count") != len(paths):
        fail(f"expected_count={evidence.get('expected_count')!r}; actual={len(paths)}")
    if evidence.get("sha256_verified_count") != verified:
        fail(f"sha256_verified_count={evidence.get('sha256_verified_count')!r}; actual={verified}")
    if evidence.get("hash_mismatches") != []:
        fail(f"hash_mismatches must be empty; observed={evidence.get('hash_mismatches')!r}")
    return verified


def verify_schema_observation(observed: dict, paths: dict[str, str], manifest: dict) -> int:
    recorded = observed.get("managed_paths")
    if not isinstance(recorded, dict):
        fail("schema-v2 observed_state.managed_paths must be an object keyed by repository path")
    if set(recorded) != set(paths):
        missing = sorted(set(paths) - set(recorded))
        extra = sorted(set(recorded) - set(paths))
        fail(f"observed path inventory differs; missing={missing}, extra={extra}")

    for path, expected in paths.items():
        entry = recorded.get(path)
        if not isinstance(entry, dict):
            fail(f"{path}: observed path entry must be an object")
        if entry.get("exists") is not True:
            fail(f"{path}: observed path must have exists=true")
        if entry.get("readable") is not True:
            fail(f"{path}: observed path must have readable=true")
        if entry.get("sha256") != expected:
            fail(f"{path}: observed SHA-256 does not match desired_state")

    verification = manifest.get("verification", {})
    if verification.get("state") == "AVAILABLE_VERIFIED":
        if len(recorded) != len(paths):
            fail("AVAILABLE_VERIFIED requires every bootstrap-managed path to be observed")
    return verify_actual_files(paths)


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

    paths = bootstrap_managed_paths(manifest)
    observed = manifest.get("observed_state", {})
    if not isinstance(observed, dict):
        fail("observed_state must be an object")
    status = observed.get("status", "NOT_OBSERVED")

    if status == "NOT_OBSERVED":
        print(
            "Manifest structure valid; no independent read-back is claimed "
            f"({len(paths)} bootstrap-managed paths)."
        )
        return

    if status in LEGACY_VERIFIED_STATUSES:
        verified = verify_legacy_observation(observed, paths)
    elif status in {"OBSERVED", "PARTIAL"}:
        verified = verify_schema_observation(observed, paths, manifest)
    elif status in SCHEMA_OBSERVATION_STATUSES:
        fail(f"unsupported observation handling for status {status!r}")
    else:
        fail(f"unsupported observed_state.status: {status!r}")

    print(
        f"Bootstrap manifest verified: schema=v2, observation={status}, "
        f"SHA-256={verified}/{len(paths)}, mismatches=0."
    )


if __name__ == "__main__":
    main()

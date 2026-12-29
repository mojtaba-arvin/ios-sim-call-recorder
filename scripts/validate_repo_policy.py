#!/usr/bin/env python3
"""Dependency-free guardrails for GitHub Actions workflow definitions."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS = sorted((ROOT / ".github" / "workflows").glob("*.yml"))
SHA = re.compile(r"^[0-9a-f]{40}$", re.IGNORECASE)
ERRORS: list[str] = []

# Narrow, documented exceptions: the staging deploy workflow needs the OIDC
# token to assume its short-lived AWS role. It must not be cancelled mid-migration
# or mid-rollout by a second manual deployment.
WRITE_PERMISSION_EXCEPTIONS = {
    ".github/workflows/deploy-staging.yml": {
        "id-token": "AWS deployment uses GitHub OIDC; no long-lived AWS credentials are stored."
    },
    ".github/workflows/bootstrap-cancel-closed-pr-runs.yml": {
        "actions": "Cancels only workflow runs attached to the exact closed pull request after checking their pull request association."
    },
    ".github/workflows/pending-actions-manual.yml": {
        "issues": "Publishes the machine-maintained bootstrap:state issue after a verified repository inventory."
    },
    ".github/workflows/pending-actions.yml": {
        "issues": "Publishes the machine-maintained bootstrap:state issue after a verified repository inventory."
    },
}
JOB_WRITE_PERMISSION_EXCEPTIONS = {
    ".github/workflows/ghif-product-e2e.yml": {
        "attest-voxpipe-images": {
            "id-token": "Only the protected-main attestation job may request OIDC to sign the exact-source image bundle.",
            "attestations": "Only the protected-main attestation job may publish provenance for the exact-source image bundle."
        }
    }
}
NON_CANCELLABLE_WORKFLOWS = {
    ".github/workflows/deploy-staging.yml":
        "Do not interrupt ordered database migrations or an ECS rollout.",
    ".github/workflows/bootstrap-cancel-closed-pr-runs.yml":
        "Finish bounded cancellation of obsolete runs for the exact closed pull request.",
    ".github/workflows/pending-actions-manual.yml":
        "Finish the serialized manual pending-work snapshot to avoid partial publication.",
    ".github/workflows/pending-actions.yml":
        "Finish the serialized pending-work snapshot to avoid partial publication."
}
JOB_LEVEL_QUEUE_WORKFLOWS = {
    ".github/workflows/pending-actions-manual.yml",
    ".github/workflows/pending-actions.yml",
}

if not WORKFLOWS:
    ERRORS.append(".github/workflows: no .yml workflows found")

for path in WORKFLOWS:
    text = path.read_text(encoding="utf-8")
    rel = path.relative_to(ROOT)

    # Parse every workflow-level and job-level permissions mapping. GitHub
    # defaults are not accepted: permissions must be explicit and read-only.
    top_level_permissions_found = False
    lines = text.splitlines()
    in_jobs = False
    current_job: str | None = None
    for line_number, line in enumerate(lines):
        if re.match(r"^jobs:\s*$", line):
            in_jobs = True
            current_job = None
        elif line.strip() and not line.startswith(" ") and not line.startswith("#"):
            in_jobs = False
            current_job = None
        elif in_jobs:
            job_match = re.match(r"^  ([A-Za-z0-9_-]+):\s*$", line)
            if job_match:
                current_job = job_match.group(1)

        match = re.match(r"^( *)permissions:\s*(.*?)\s*$", line)
        if not match:
            continue

        indentation = len(match.group(1))
        inline_value = match.group(2)
        if indentation == 0:
            top_level_permissions_found = True

        if inline_value:
            if inline_value in {"read-all", "write-all"}:
                ERRORS.append(f"{rel}:{line_number + 1}: broad permissions are forbidden")
            else:
                ERRORS.append(
                    f"{rel}:{line_number + 1}: use an explicit permissions mapping, not inline YAML"
                )
            continue

        permission_count = 0
        child_index = line_number + 1
        while child_index < len(lines):
            child_line = lines[child_index]
            if not child_line.strip():
                child_index += 1
                continue

            child_indentation = len(child_line) - len(child_line.lstrip(" "))
            if child_indentation <= indentation:
                break

            if child_indentation == indentation + 2 and not child_line.lstrip().startswith("#"):
                permission = re.match(
                    r"^ *([A-Za-z0-9_-]+):\s*(read|write|none)\s*(?:#.*)?$",
                    child_line,
                )
                if permission:
                    permission_count += 1
                    if permission.group(2) == "write":
                        exception = WRITE_PERMISSION_EXCEPTIONS.get(str(rel), {}).get(permission.group(1))
                        if not exception and current_job:
                            exception = (
                                JOB_WRITE_PERMISSION_EXCEPTIONS.get(str(rel), {})
                                .get(current_job, {})
                                .get(permission.group(1))
                            )
                        if not exception:
                            ERRORS.append(
                                f"{rel}:{child_index + 1}: write permission "
                                f"({permission.group(1)}) requires an explicit security exception"
                            )
                else:
                    ERRORS.append(
                        f"{rel}:{child_index + 1}: unsupported permissions entry; "
                        "use a GitHub permission set to read or none"
                    )
            child_index += 1

        if indentation == 0 and permission_count == 0:
            ERRORS.append(f"{rel}:{line_number + 1}: top-level permissions mapping is empty")

    if not top_level_permissions_found:
        ERRORS.append(f"{rel}: explicit top-level least-privilege permissions block is required")

    if re.search(r"(?m)^\s*pull_request_target\s*:", text):
        ERRORS.append(f"{rel}: pull_request_target requires a separately reviewed threat model")

    if str(rel) in JOB_LEVEL_QUEUE_WORKFLOWS:
        # These two workflows share a single job-level writer queue. A
        # workflow-level cancel-in-progress group would cancel an active
        # refresh from the other workflow before the job queue can protect it.
        if re.search(r"(?m)^concurrency:\s*$", text):
            ERRORS.append(f"{rel}: workflow-level concurrency is forbidden; use the refresh job queue")
        if not re.search(r"(?m)^    concurrency:\s*$", text):
            ERRORS.append(f"{rel}: refresh job-level concurrency group is required")
        if not re.search(r"(?m)^      group: pending-actions-\$\{\{ github\.repository \}\}\s*$", text):
            ERRORS.append(f"{rel}: refresh job must use the repository-scoped pending-actions concurrency group")
        if not re.search(r"(?m)^      queue: single\s*$", text):
            ERRORS.append(f"{rel}: refresh job must preserve queue: single semantics")
        if not re.search(r"(?m)^      cancel-in-progress:\s*false\s*$", text):
            ERRORS.append(f"{rel}: refresh job must not cancel an active writer")
    else:
        if not re.search(r"(?m)^concurrency:\s*$", text):
            ERRORS.append(f"{rel}: workflow-level concurrency group is required")

        if not re.search(r"(?m)^  cancel-in-progress:\s*true\s*$", text):
            explicit_false = re.search(r"(?m)^  cancel-in-progress:\s*false\s*$", text)
            exception = NON_CANCELLABLE_WORKFLOWS.get(str(rel))
            if not (explicit_false and exception):
                ERRORS.append(f"{rel}: cancel-in-progress must be true unless a named non-cancellable workflow exception applies")

    uses = re.findall(r"(?m)^\s*uses:\s*([^\s#]+)", text)
    for action in uses:
        if "@" not in action:
            ERRORS.append(f"{rel}: action is not pinned to a ref: {action}")
            continue
        ref = action.rsplit("@", 1)[1]
        if not SHA.fullmatch(ref):
            ERRORS.append(f"{rel}: action must be pinned to a full 40-character SHA: {action}")

    jobs_section = text.split("jobs:", 1)[1] if "jobs:" in text else ""
    job_blocks = re.split(r"(?m)^  [A-Za-z0-9_-]+:\s*$", jobs_section)[1:]
    for index, block in enumerate(job_blocks, 1):
        if not re.search(r"(?m)^    timeout-minutes:\s*[1-9][0-9]*\s*$", block):
            ERRORS.append(f"{rel}: job block {index} is missing timeout-minutes")

if ERRORS:
    print("\n".join(f"ERROR: {item}" for item in ERRORS), file=sys.stderr)
    raise SystemExit(1)

print(f"Validated workflow guardrails in {len(WORKFLOWS)} workflow files.")

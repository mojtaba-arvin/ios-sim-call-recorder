# CI workflow separation

## Product CI

`.github/workflows/release-preflight.yml` remains the canonical product gate. It runs the PostgreSQL 16/17 integration matrix, Swift core tests, both iPhone simulator XCTest targets, audio-analyzer tests, Terraform validation, and repository policy checks for application, backend, infrastructure, workflow, and mixed-scope changes.

A small change-classification job reads the complete pull-request changed-file list from GitHub. Product CI is skipped only when every changed path belongs to the explicit Bootstrap-adoption scope. API errors, incomplete/empty file inventories, and unknown paths fail closed: the product matrix runs. The existing required repository-policy gate remains independent of the classifier.

## Bootstrap adoption CI

`.github/workflows/bootstrap-adoption.yml` runs for Bootstrap manifest, managed skills/policies, Gateway configuration, agent-task, and adoption documentation changes. Its `bootstrap-adoption` job runs `scripts/verify_bootstrap_manifest.py` to validate Manifest-v2 structure, ownership classes, immutable source SHA shape, and—when the manifest claims a verified read-back—the complete recorded SHA-256 inventory against the checked-out files.

The same validator is also part of the required `repository-policy` job in Product CI. Thus adoption-only changes retain the repository's existing required policy gate while avoiding unrelated app/backend/infrastructure matrices.

## Required checks and safety

The existing main ruleset's required status-check contexts are intentionally unchanged. Product-matrix jobs retain their existing context names and are skipped only for positively classified adoption-only changes; GitHub treats skipped jobs as successful checks. Commit-message, commit-identity, and repository-policy checks remain active. No branch protection, ruleset, permission, or merge-bypass setting is modified.

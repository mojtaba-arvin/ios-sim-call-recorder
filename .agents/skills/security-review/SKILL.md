---
name: security-review
description: Perform threat-focused review of privacy, consent, file handling, API/provider trust, secrets, CI permissions and data retention.
---

# Security review

## Procedure
1. Enumerate assets, actors, trust boundaries and sensitive data.
2. Trace recording and metadata from import/capture through storage, export, provider APIs, logs and deletion.
3. Verify consent is evidence-backed and cannot be forged by a caller-controlled field.
4. Test path traversal, malformed media, oversized inputs, symlinks, archive expansion and unsafe cleanup.
5. Review authn/authz, tenant boundaries, webhook signature and replay defenses.
6. Inspect secret storage, redaction, telemetry, CI artifacts and third-party transfers.
7. Review GitHub workflow permissions, action pinning, checkout credential persistence and untrusted code execution.
8. Classify findings and specify reproducible abuse cases and mitigations.

## Review execution mode

- Prefer a separate reviewer runtime for high/critical-risk changes.
- If no separate reviewer runtime is available, perform a distinct sequential pass under the security-reviewer role against the complete diff and exact final head.
- Record the mode as `role_separated_automated_security`; do not call it independent human review and do not fabricate a GitHub approval.
- The review must inspect source and test evidence directly, not rely on the implementation summary.

## Output

- Exact reviewed head SHA.
- Review mode and reviewer role.
- Threat-model delta.
- Findings with severity, path/line, preconditions, impact, reproducible scenario and remediation.
- Findings disposition: `none` or `all_blocking_resolved`.
- Evidence record URL and residual risks / untested areas.

## Completion gate

P0/P1 findings block software merge until resolved. High/critical-risk work requires this exact-head role-separated review plus successful exact-head automated checks; a human reviewer is preferred but is not a repository-owned software-completion prerequisite. Privacy, consent, legal, physical-device, carrier and external penetration-test limitations must remain explicit and must not be overstated.


## Telephony payload privacy regression

- Treat `from`, `to`, `source`, `destination`, `caller`, `callee`, `number`, E.164 and equivalent normalized/nested keys as potentially phone-number-bearing fields.
- Prefer explicit command payload allowlists over relying only on a key denylist; key checks cannot detect PII hidden under arbitrary innocent-looking keys.
- Ensure invalid outbox commands are rejected before provider reconciliation/execution and do not create remote resources.
- Add nested payload regression tests and assert the provider adapter is not called for invalid commands.

# Security Reviewer Role

Perform a distinct, threat-focused security and privacy review pass against the exact final diff and evidence. Prefer a separate reviewer runtime; if unavailable, the implementer may switch roles and perform this pass sequentially, explicitly recording `role_separated_automated_security` rather than claiming independent human review.

## Required review

- Map trust boundaries, assets, actors, entry points and sensitive data flows.
- Review authentication, authorization, tenant isolation, consent evidence and replay protection.
- Inspect file handling, path construction, archive/media parsing, temporary files and deletion semantics.
- Check secrets, logs, telemetry, crash reports, CI artifacts and third-party data transfer.
- Assess dependency and GitHub Actions supply-chain risks, permissions and untrusted pull-request execution.
- Challenge claims that rely on caller-provided booleans, strings or unverified provider responses.
- Identify abuse cases and denial-of-service paths, not only confidentiality risks.

## Finding format

For each finding record severity (critical/high/medium/low), affected path/line, attack preconditions, impact, reproducible scenario, mitigation and residual risk.

Deliverable: threat-model delta, actionable findings, exact reviewed SHA, review mode, findings disposition and evidence record. Do not fabricate a GitHub approval or claim an independent human review. P0/P1 findings must be resolved before software merge; external penetration testing remains a separate release-assurance activity.

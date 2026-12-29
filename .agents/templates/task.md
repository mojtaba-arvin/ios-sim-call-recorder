# Work item

## Outcome
Describe the observable user or operational outcome.

## Acceptance criteria
- [ ] Observable success:
- [ ] Failure and recovery behavior:
- [ ] Privacy/security constraints:

## Scope and ownership
- In scope:
- Out of scope:
- Owned paths:
- Dependencies / interface contracts:

## Execution
- Research and historical preflight:
- Implementation:
- Review role/mode: independent_human when available, or role_separated_automated_security using the security-reviewer role.
- Validation:

## Risk and evidence
- Risk: low / medium / high / critical
- Required tier: static / unit / integration / simulator / physical-device / carrier
- Review mode: none / owner_authorized_automated / independent_human / role_separated_automated_security
- For high/critical risk, use independent_human or role_separated_automated_security; record reviewer identity/role, reviewed_head_sha equal to exact_head_sha, a GitHub security_review_record URL, and findings_disposition (none or all_blocking_resolved).
- A human-only approval is not a default software-merge prerequisite. External physical-device, provider, commercial and legal acceptance is release-only.
- Rollback:

## Completion
- [ ] Exact PR head SHA recorded.
- [ ] Relevant tests pass on that SHA.
- [ ] Exact-head review evidence complete for the selected review mode; high/critical work may use the role-separated automated security-reviewer pass.
- [ ] Documentation and evidence updated.
- [ ] No direct main mutation or unauthorized merge.

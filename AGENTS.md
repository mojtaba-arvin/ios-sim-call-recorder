# Agent Engineering Contract

This repository may be changed by humans, coding agents, automated workflows and external contributors. These rules apply to all of them.

## Non-negotiable invariants

1. Never commit or push directly to `main`. Work on a task-scoped branch and submit a pull request.
2. Never force-push or rewrite shared history. The implementer may merge its own PR after exact-head required checks pass, acceptance evidence is complete, material review threads are resolved, and the branch is current and mergeable; no separate per-PR approval is required when the ruleset requires zero approvals. Never merge another contributor's PR without explicit authorization or change repository governance settings without owner authorization.
3. Never claim a feature, test, benchmark, device compatibility result or security property without reproducible evidence.
4. Never implement native cellular-call interception through private APIs or imply that CallKit grants access to the Phone app's audio.
5. Recording must fail closed when the required participant consent cannot be verified.
6. Do not store secrets, personal call content, raw phone numbers or unredacted provider payloads in source control, test fixtures or ordinary logs.
7. A successful build is not proof of physical-device behavior. Label simulator, unit, integration, carrier and physical-device evidence separately.

## Task lifecycle

Every non-trivial task follows this sequence:

1. **Discover:** read this file, relevant package instructions, open issues, active PRs, branch state and existing architecture decisions. Inspect the relevant commit/PR history and failed CI runs for repeated corrections or stale assumptions.
2. **Scope:** write the intended outcome, acceptance criteria, affected paths, risks and explicit non-goals before editing.
3. **Isolate:** search for and reuse a relevant open Issue, or create one before creating a branch. Create one task-scoped branch from the current intended base using the exact issue-linked naming contract below. Validate the name before publishing it.
4. **Implement:** make the smallest coherent change. Preserve adapter boundaries and backwards compatibility where practical.
5. **Verify:** run a preflight before the first commit where the local toolchain permits it, then focused tests, full relevant tests, static checks and security checks. Independently validate generated fixtures before using them. Record exact commands, toolchain versions and results.
6. **Review:** inspect the final diff as a reviewer, not only as the author. Check error paths, cancellation, actor reentrancy, concurrency, privacy and stale documentation.
7. **Publish:** open/update a PR with evidence, limitations, risks and linked issues. Keep it unmerged until exact-head required checks, acceptance evidence and the risk-based review requirement are satisfied. Low/medium-risk changes may use automated self-review. High/critical-risk changes require a role-separated security review of the exact final diff plus exact-head automated validation; prefer a separate reviewer runtime when available, but when none is available perform the security-review role sequentially and record it honestly as `role_separated_automated_security`. No human review is a prerequisite for repository-owned software merge. Resolve all P0/P1 findings before merge; do not claim independent human approval or external penetration-test evidence.
8. **Report:** re-read the current PR head SHA and state it with the PR URL, checks and remaining uncertainty. Inspect job steps and test summaries. A passing run on an earlier SHA, or a queued/pending/cancelled/skipped run, is not a pass. Never equate a build with a test pass.

## Agent roles and skills

Role contracts live in `.agents/roles/`; reusable, task-oriented skills live in `.agents/skills/<skill-name>/SKILL.md`. Before a task, select the relevant role and skills rather than copying generic instructions into each issue.

- Roles define responsibility, authority boundaries and deliverables.
- Skills define repeatable procedures, inputs, outputs and completion gates.
- Templates in `.agents/templates/` define task, ADR, research-report, independent PR-review and validation-report structure.
- Policies in `.agents/policies/` are the canonical privacy, branch and evidence rules.
- `scripts/validate_agent_assets.py` checks required role/skill/template/policy structure; it does not prove that an agent executed a skill correctly.
- `scripts/validate_agent_tasks.py` checks machine-readable task contracts, dependency existence/cycles and done-state evidence fields; it does not query GitHub or execute work.

## Multi-agent work allocation

Use the role contracts in `.agents/roles/`. Each task has one accountable implementer. Prefer a separate reviewer for high/critical-risk work; if no separate reviewer runtime is available, execute a distinct sequential review pass under the security-reviewer role. The report must disclose the review mode and must never represent a role-separated automated pass as independent human approval.

- Parallelize only work with disjoint path ownership and explicit interfaces.
- Assign a file/path ownership list to each worker before execution.
- A worker must not modify files outside its assignment without coordination.
- Shared branches are not shared workspaces: do not have multiple agents commit to the same branch concurrently.
- Integrate work through separate branches/PRs or sequential cherry-picks after validation.
- The reviewer must inspect the actual diff and test evidence; it must not rely on the implementer's summary.
- Record review evidence honestly: `independent_human`, `owner_authorized_automated`, and `role_separated_automated_security` are distinct modes. Never claim an automated or sequential role-separated review was independent human approval or fabricate a GitHub review.
- If no independent reviewer runtime is available, do not pretend one was spawned. Execute the role separation sequentially, inspect the actual diff and exact-head evidence, and document the limitation. This is valid repository software-review evidence and does not wait on a human.

## Git policy

- Human-authored task branches must match `^(main|(feat|fix|test|docs|refactor|perf|ci|build|chore|audit|quality)/issue-[0-9]+-[a-z0-9]+(-[a-z0-9]+)*)$`. `main` is the only exception and remains the default branch.
- Reuse or create a real relevant Issue in this repository before creating a task branch. Use `<type>/issue-<number>-<lowercase-kebab-slug>`; never use PR numbers, dates, command/session IDs, agent identities or arbitrary prefixes.
- Validate with `python3 scripts/validate_branch_name.py <branch-name>`. The Repository policy PR workflow validates the actual PR head after creation; it does not prevent arbitrary ref creation.
- Existing legacy branches and open PR heads are inventoried historical work, not naming-policy alternatives. Preserve their tips, commits, PRs and review history. Do not mass-rename/delete them or rewrite history; any open-PR migration requires a separate lossless plan and authorization. See [the canonical branch naming policy](docs/governance/branch-naming.md).
- Commit messages follow the canonical [commit message policy](docs/commit-message-policy.md); validate locally with the documented hook and validator.
- Keep commits focused; do not mix unrelated research, code and governance changes.
- Never commit generated build products, credentials, provisioning profiles, signing keys, recordings or personally identifiable test data.
- PRs target `main`, describe behavior and risk, link issues, and include test evidence.
- Rebase/merge updates only when the branch owner controls the branch and no other worker is using it. Never force-push shared branches.
- Do not enable auto-merge unless repository rules enforce all required checks and the user explicitly authorizes it.
- Do not merge merely because GitHub reports `mergeable: true`.

## CI and quality gates

- Workflows use least-privilege permissions, explicit job timeouts and immutable full-length commit SHAs for third-party actions.
- CI must be deterministic, run the required PR checks consistently, and avoid cancelling unrelated jobs. Do not use path filters on checks that are configured as required status checks.
- Required checks must correspond to stable job names.
- A check is passed only when the exact current PR head SHA has a completed successful run.
- A skipped workflow is not a passing check unless the ruleset intentionally makes that workflow optional for the changed paths.
- Any workflow change must itself be reviewed for token permissions, untrusted PR code, injection, artifact exposure and supply-chain risk.

## Recording-specific engineering

- Pathway adapters are independent. Failure or unavailability of one pathway must not prevent discovery of others.
- Capability decisions are scoped to an exact compatibility tuple.
- Consent evidence must be verified by a trusted component; a non-empty string supplied by a caller is not proof of consent.
- A media artifact is not complete merely because a provider returned a URL or file.
- Verify local and remote audio independently. One-sided or malformed artifacts are degraded, never successful.
- Every provider webhook must be authenticated, replay-safe, idempotent and privacy-redacted.
- Experimental, jailbreak and private-API work remains isolated from production/App Store targets.

## Completion definition

A task is complete only when its acceptance criteria are met, relevant checks pass on the final commit, the diff and risks are reviewed, documentation is accurate, and the PR is mergeable. High/critical-risk tasks additionally require a documented role-separated security review tied to the exact final SHA and successful exact-head automated checks, with all P0/P1 findings resolved. A separate human reviewer is preferred when available but is not a prerequisite for repository-owned software completion. External penetration testing, legal assessment, physical-device/carrier evidence and live-provider acceptance remain distinct release gates only where the product/release policy requires them.


## Commit message policy

Follow [docs/commit-message-policy.md](docs/commit-message-policy.md) for the canonical subject grammar, allowed types, scope rules, breaking-change syntax, local hook setup, and PR validation. This is separate from GitHub Issue title formatting and commit identity/attribution.


## Commit identity and attribution

Read [COMMIT_IDENTITY.md](COMMIT_IDENTITY.md) before creating, amending, or reviewing commits. Maintainer-directed AI-assisted work must use the verified maintainer author identity; preserve real human contributor identities; do not use AI/bot authors or bot co-author trailers. Follow the documented, narrowly approved genuine-automation exception. Do not rewrite historical commits.


## GitHub Issue title convention

Every GitHub Issue title must use `<type>(<scope>): <short, clear description>`. Use lowercase Conventional Commit types: `feat`, `fix`, `docs`, `refactor`, `test`, `build`, `ci`, `chore`, `perf`, or `revert`. Scope must be concise lowercase kebab-case and identify the affected domain or component. Keep priority, milestones, feature/command IDs, phase, dates, agent identity, and run metadata in labels, milestone fields, or the Issue body—not the title. Do not use bracketed prefixes, standalone priority codes, `Recover:`, or agent/supervisor identity prefixes. See [the canonical Issue title convention](docs/issue-title-convention.md).

<!-- github-repository-bootstrap:skill-catalog:start -->
## Bootstrap Agent Skills

The public Bootstrap Agent Skills catalog is at `.agents/skills/README.md`. Load only Skills whose explicit triggers match the current task. This catalog is additive guidance: repository-local instructions, security requirements, privacy rules, and stronger governance always take precedence. Shared Bootstrap updates arrive through reviewed pull requests; never overwrite local customizations.
<!-- github-repository-bootstrap:skill-catalog:end -->

<!-- github-agent-gateway:operation-routing:start -->
## Required operation routing — do not stop at Connector capability gaps

### Canonical Gateway lifecycle Skill

For an existing Gateway installation, first read `.github/agent-gateway-skill.json`. Resolve the configured source repository through the exact `repository_config` and `repository_field` in that lock; resolve the pin through `source.ref_field`, then load `source.path` at the exact immutable `source.ref`. Confirm that `source.ref` equals `.github/agent-gateway.json`'s `gateway_ref`, and that the lock's `version` matches `VERSION` at that same source commit. Never load a floating branch/tag or silently substitute a local copy. A missing lock is expected during first-time INSTALL: use only the already-loaded, immutable, qualified Skill source and the operator-selected Gateway repository, then create the lock in the installation PR. Never infer or silently default the source repository. If an existing lock, configured repository, or pin is inconsistent, report the exact audit state and do not perform an upgrade until source qualification succeeds.

This section is an installed consumer instruction. Follow it even when the canonical Gateway Skill is not loaded in the current conversation.

**Choose the execution path from the requested operation's meaning, not from the list of direct GitHub Connector actions.** A missing direct action for a privileged operation is a reason to use the central Gateway, not a reason to abandon the task or improvise a raw API/CLI mutation.

### Routing decision

1. Classify the requested action before checking tool availability:
   - Routine collaboration and ordinary reads (read files, inspect Issues/PRs, create/comment on Issues/PRs, apply an existing Issue label) may use the connected GitHub integration when supported and authorized.
   - Privileged repository administration (delete a branch/ref, change repository metadata/template flag, manage rulesets or milestones, manage Environments, dispatch an allowlisted workflow, or another operation in the Gateway catalog) must be evaluated against the central Gateway catalog first.
   - Repository-local inspect/test/build execution uses task-v1 only.
2. For a privileged operation, read `.github/agent-gateway.json`. Its `gateway_repository` is the operator-selected Gateway Issue Inbox. Do not infer it from the target owner, the current repository, a prior unrelated conversation, or the upstream author's repository. If it is null/missing/invalid, stop before any Inbox write and ask the operator for the exact `OWNER/REPOSITORY`; do not silently fall back to upstream.
3. Inspect the configured Gateway's live `docs/product/capabilities.md` and `gateway/api_contract.py`. If the exact operation is registered, continue through Gateway even when the active direct Connector does not expose a matching delete/admin action. Do not invent a direct tool name or report that the operation is impossible solely because the Connector lacks it.
4. Before creating an Issue, use the authenticated GitHub integration to read actual metadata and `visibility` for both the configured Gateway and exact target. A public Gateway may receive only a positively verified public target. For private/internal/unknown targets, do not disclose the target identifier, ref, SHA, or payload in a public Inbox. Use an authorized private Gateway if configured; otherwise stop with the precise privacy blocker. Never rely on post-submission redaction.
5. Confirm the target is included in the Gateway App installation, the current GitHub actor is trusted by that Gateway, and the App has the exact minimum permissions for the operation. Missing grants or unknown state fail closed; never broaden permissions or bypass target protections.
6. Create exactly one Issue in the configured Gateway repository using `gateway-request:v1`, the exact registered operation and parameters, and a unique request ID. Do not put credentials or actor identity in the body.
7. Read the same Issue until its `gateway-result:v1` comment contains the same request ID and a terminal result. A preview, dispatch, or queued workflow is not success. Do not create a duplicate request while the original outcome is pending or ambiguous.
8. Independently perform target read-back by reading the target resource after a mutation when supported. For workflow dispatch, correlate the exact target run and verify its terminal conclusion. Report the exact result and any remaining race/verification limitation.

If the exact operation is not in the live Gateway registry, state the missing capability precisely. Do not substitute a direct connector/API/CLI mutation unless the user explicitly authorizes that fallback or Gateway is ineligible and the operation is not required to pass through Gateway.

### Task-v1 is not the privileged Gateway

The installed target-local task-v1 workflow is limited to `inspect`, `test`, and `build`, with `contents: read` and no secrets. It cannot delete refs or perform repository administration. Never try to extend it for privileged operations.

The Gateway Issue Inbox is not a native ChatGPT tool or MCP endpoint. ChatGPT uses the authenticated GitHub integration to create/read Issues in the configured Gateway repository. If that integration cannot access the configured Inbox, report that exact transport blocker; do not claim the Gateway was invoked.
<!-- github-agent-gateway:operation-routing:end -->

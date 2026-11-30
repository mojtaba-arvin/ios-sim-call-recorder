# Release Readiness Roadmap — 2026-11-30

**Status date:** 2026-11-22  
**Release status:** BLOCKED — software foundation and repository CI exist; external acceptance and governance are incomplete.  
**Source of truth at last verified baseline:** `main` at `143b05017fb6eed610951c07e0e272f86d411835` after PR #59. PRs #57, #58 and #59 are merged. A follow-up CI correction is proposed in PR `fix/run-release-preflight-on-main-push-20261122`; it is not merged until its checks pass.

## 0. Latest execution update — 2026-11-30

- Current `main`: `12aa3d46154162573c809067af213bc97a37dfa9`.
- Latest mainline Release Preflight: [run 46398056047](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/46398056047), completed successfully.
- No open pull requests.
- Merged since the older roadmap snapshot: PR #130 (Issue #48 discovery execution kit), PR #131 (Issue #123 budget and anomaly alert configuration), PR #132 (Issue #122 digest-pinned ECS deployment workflow), and PR #136 (Issue #135 deterministic library sorting).
- Issues #48, #121, #122 and #123 remain open because their acceptance criteria require real customer/legal evidence, owner-controlled AWS approvals, actual staging deployment or authorized live-provider tests.
- Open issues: #2, #3, #18, #20, #48, #121, #122, #123, #127 and this roadmap-maintenance issue #137.
- The branch inventory contains seven non-main refs. None has an open PR; several are divergent legacy candidates and must not be merged blindly.
- CI, Terraform validation and source-level deployment changes do not prove AWS provisioning, live Twilio calls, physical SIM audio, customer demand or legal approval.

## 1. Verified baseline

- Default branch: `main`; exact head `12aa3d46154162573c809067af213bc97a37dfa9`.
- Mainline Release Preflight run `46398056047` completed with conclusion `success`.
- The current Release Preflight contract has eight matrix-expanded checks: PostgreSQL 16, PostgreSQL 17, Swift core, XCTest iPhone 16, XCTest iPhone 16 Pro, audio analyzer, Terraform validate and repository policy.
- PRs #130, #131, #132 and #136 are merged. Their implementation is on main; the external acceptance portions of #48, #123 and #122 remain open.
- No open PRs remain. The seven non-main branches are inventoried below.
- This baseline is software/CI evidence only. No physical iPhone/SIM compatibility, customer validation, legal sign-off, AWS deployment or live Twilio acceptance is claimed.


## 1. Verified baseline

- PR #52 merged at `c236a414ab4e922811cd95004aadc356be5395c3` (159 commits, 60 files).
- PR #52 head: `225e63bb0bef38dfb73dbf5a7a9f7560bc1f4212`.
- Six CI workflows on that head completed successfully: backend/PostgreSQL lifecycle, Swift core, iOS simulator build plus app-hosted XCTest, audio analyzer, Terraform validation, and repository policy.
- These results prove CI execution for that commit only. They do not prove live Twilio account acceptance, physical iPhone/SIM compatibility, AWS staging deployment, legal approval, or production readiness.
- Existing CI workflows are path-filtered and independently dispatched. The new `release-preflight.yml` provides one all-PR release gate and stable job identities.

## 2. Workstream map and execution waves

| Wave | Workstream | Issues | Dependency / exit condition |
|---|---|---|---|
| A | Product discovery and physical feasibility (parallel) | #48, #18, #3, #20 | #48 selects jurisdiction/segment; #18 proves or rejects SIM merge; #3 and #20 independently test accessory paths |
| B | Market-specific carrier evidence | #127, #2 | #127 requires #48 market selection and #4 protocol; #2 requires a viable #18 topology |
| C1 | AWS cost controls | #123 | Owner-approved ceilings/thresholds/recipients, Cost Explorer and confirmed alert delivery |
| C2 | Isolated staging | #122 | #123 plus approved account/region/role/DNS/ACM/Twilio/data-residency prerequisites; actual deploy and operational evidence |
| C3 | Live Twilio staging acceptance | #121 | #122 operational, dedicated staging account, authorized test numbers, consent/legal approval and explicit paid-call approval |
| D | Roadmap maintenance | #137 | Update roadmap documents against exact main SHA, open issues/PRs, branches and evidence |

The workstreams in Wave A can progress independently. Do not make #127 carrier-specific until #48 chooses a market. Do not start #2's full bridge acceptance before #18 establishes a physical topology. The staging chain #123 → #122 → #121 is sequential. No issue is complete merely because its implementation PR merged.


## 3. Release preflight CI contract

Workflow: `.github/workflows/release-preflight.yml`

| Required job | Execution | Evidence |
|---|---|---|
| `backend-postgres` | PostgreSQL 16/17 matrix, Python 3.13, backend unittest suite | Per-version test log artifact |
| `swift-core` | Swift 6.2 package tests | Swift test log artifact |
| `xctest` | iPhone 16 / iPhone 16 Pro simulator matrix; each job generates the project and builds/tests independently | Per-device log; `.xcresult` retained on failure |
| `audio-analyzer` | WAV analyzer unittest suite | Analyzer log artifact |
| `terraform-validate` | Terraform fmt, backendless init, validate | Job log |
| `repository-policy` | Policy tests, workflow/agent/docs validators | Job log |

Execution controls:
- `pull_request` to `main`, `push` to `main` and `release/**`, and `workflow_dispatch`. The `main` push trigger is proposed in PR #60 and becomes active only after merge.
- Concurrency group per PR/ref with `cancel-in-progress: true`.
- Bounded job timeouts and fail-fast matrices.
- All eight required check identities are produced by the workflow: PostgreSQL 16/17 matrix (two checks), Swift core, XCTest iPhone 16/iPhone 16 Pro matrix (two checks), audio analyzer, Terraform validation and repository policy. Each XCTest matrix job independently generates the project and builds/tests its own simulator destination; there is no separate `ios-sim-build` job.
- Python dependency cache through `setup-python`; test/build outputs uploaded as artifacts with 14-day retention.
- No live Twilio or AWS credentials are used by pull-request jobs. Live provider/deployment operations remain separately gated and opt-in.

## 4. Governance — required administrative state

The currently observed active Ruleset `protect main` (ID `27591151`) targets the default branch but contains only `deletion` and `non_fast_forward` rules. It does **not** currently require PRs, required status checks, or linear history.

Required end state:
1. Require a pull request before merging to `main`.
2. Require the eight stable Release Preflight checks: `backend-postgres (PostgreSQL 16)`, `backend-postgres (PostgreSQL 17)`, `swift-core`, `xctest (iPhone 16)`, `xctest (iPhone 16 Pro)`, `audio-analyzer`, `terraform-validate`, and `repository-policy`. Do not require the path-filtered `Backend staging integration` check globally; it is intentionally absent for unrelated PRs.
3. Require linear history.
4. Restrict force pushes.
5. Keep branch deletion restricted.
6. Do not configure bypass actors for routine development. Preserve only an explicitly documented emergency break-glass policy if organizationally required.

**Verification:** inspect the saved Ruleset after editing and confirm the exact rules, target ref and required-check names. PR #54 historically had nine checks including `ios-sim-build`; PR #57 removed that separate job and established the current eight-check set listed above. Do not require the retired `ios-sim-build` identity. A green workflow is not evidence that branch protection is enabled.

## 5. Branch hygiene inventory

Current branch inventory: `main` plus seven non-main refs. There are no open pull requests.

| Branch | Related issue / merged PR | Ahead / behind | Classification and action |
|---|---|---:|---|
| `ci/issue-118-enforce-commit-message-required-gate` | #118 closed; PR #119 merged from a different branch | 19 / 17 | Diverged; inspect unique commits, do not merge blindly |
| `feat/library-search-and-sorting-20261122` | #135 closed; PR #136 merged | 1 / 52 | Superseded candidate; verify unique commit before deletion |
| `feat/retention-cloudwatch-alerts-20261126-refresh` | #114 closed; PR #115 merged | 3 / 26 | Legacy; Terraform filter syntax predates current main |
| `feat/retention-cloudwatch-alerts-20261126` | #114 closed; PR #115 merged | 5 / 27 | Legacy duplicate; do not merge |
| `feat/tenant-api-rate-limits-20261122` | #133 closed; current main implements tenant-scoped rate limiting | 12 / 52 | Historical input only; do not merge |
| `feat/twilio-live-acceptance-harness-20261122` | Earlier PR #55 superseded by merged PR #58; related to #121 | 12 / 61 | Retain pending unique-content/reference review; live acceptance remains open |
| `feat/twilio-webhook-rate-limits-20261122` | #134 closed; current main implements webhook ingress rate limiting | 9 / 51 | Historical input only; do not merge |

Branch ancestry comparisons are against current `main`. Ahead/behind counts do not establish merge safety. The old tenant API and webhook branches are explicitly described in their closed issues as historical input, not merge candidates. The library sorting branch is superseded by #136. The retention branches contain older Terraform filter patterns than main. No refs were deleted because unique commits and external references have not all been audited. Never merge stale branches just to close completed issues.



## 6. Release blockers — measurable actions

| Blocker | Issue | Required action | Exit evidence |
|---|---|---|---|
| Product/market unknown | #48 | Select jurisdiction and buyer segment; complete 15–20 interviews, 10 observed prototype tests, five qualified paid-pilot/procurement commitments, unit economics and written legal/privacy review | Anonymized research records, commitments classified correctly, sourced economics and counsel decision |
| SIM merge/audio unproven | #18 | Test authorized physical iPhone/SIM/carrier topologies; independently verify local and remote speech and channel semantics | Exact compatibility tuple and repeatable sanitized two-way audio evidence |
| HFP accessory unproven | #3 | Select a concrete HFP accessory and validate both signal directions on a physical iPhone | Signal-path diagram, firmware/device tuple and repeatable audio evidence |
| Non-HFP/acoustic path unproven | #20 | Test named wired/contact/acoustic candidates and reject unsupported candidates explicitly | Three independent two-way calls for any positive candidate, or documented rejection |
| Carrier capability unselected | #127 | After #48 selects market, research official operator docs and perform authorized SIM forwarding checks | Dated operator/plan matrix, verified rollback and distinct forwarding/merge/recording claims |
| End-to-end bridge unproven | #2 | After #18 proves topology, validate consent-first merge, interruption and recording | Exact tuple, both-side intelligibility, affirmative consent and rollback evidence |
| AWS cost guardrails not accepted | #123 | Owner approves monthly/test-window budgets, anomaly threshold and monitored recipients; confirm Cost Explorer/SNS and delivery | Private approved values, confirmed subscriptions, test notification and teardown evidence; no public billing details |
| Staging not deployed | #122 | After #123, secure approvals and deploy isolated stack; verify TLS, network, IAM, migrations, monitoring, backups and rollback | Exact apply commit, sanitized resource inventory, synthetic smoke test and teardown proof |
| Twilio live acceptance incomplete | #121 | After #122, run the opt-in harness with approved staging account/numbers and consenting participants | Signed callback, consent/refusal/recovery, two-channel media, encryption, tenant access and deletion evidence |
| Roadmap stale | #137 | Synchronize both roadmap files with current GitHub state | Matching main SHA, issue/PR/branch inventory and accurate dependency waves |

**Current release decision: BLOCKED.** The source-level implementation and software CI are not substitutes for customer demand, physical audio proof, legal approval, AWS account-owner approval, a real staging deployment or authorized live Twilio acceptance.


## 7. Execution policy / timeboxes

- A1 CI and governance read-back: one focused implementation/review cycle; CI jobs have 5–30 minute hard timeouts.
- B Twilio harness: PR #58 merged a dry-run-by-default script with mandatory `--execute`, `BRIDGE_ENVIRONMENT=staging`, a staging host and `TWILIO_LIVE_TEST_APPROVED=true`; first perform zero-cost configuration/preflight; live PSTN scenarios only on the approved test account and explicit manual dispatch.
- C physical tests: batch by device/iOS/carrier and execute all independent combinations in one lab session; do not infer support from simulator results.
- D AWS: run plan and static checks in CI first; perform apply/deploy only in the protected staging environment.
- E security/legal/product/ops: parallel document reviews; legal approval is a hard release gate, not a coding task.
- Stop and report the first failing gate with its run URL/log/artifact. Do not rerun successful jobs unnecessarily.
- Never label a test, benchmark, live call, deployment, legal review or device combination Passed without a durable artifact or signed external evidence.
- Release remains blocked until all release-critical rows in section 6 are accepted.


## Historical execution record — 2026-11-22 (after PRs #60–#62)

**Current main:** `9f59fecd7a79834437ef57bee1488fd6b7991797` (PR #61 merge). PRs #60, #61 and #62 are merged. There are no open pull requests at this snapshot.

- PR #60 enabled the canonical Release Preflight on pushes to `main` as well as PRs and release branches. Its first mainline run on the #62 merge SHA (`45006994080`) was superseded/cancelled when the next main push arrived; four completed jobs passed and the two XCTest jobs were cancelled. Do not count that run as a full pass.
- PR #61 hardened the opt-in live Twilio acceptance harness: media retrieval and redirect targets are restricted to approved HTTPS AWS S3 endpoint forms. Final PR-head Release Preflight `45006749306` passed all 8 jobs and backend staging integration `45006749375` passed. Merged as `9f59fecd7a79834437ef57bee1488fd6b7991797`.
- PR #62 distinguishes explicit non-affirmative DTMF refusal from no-answer/busy/failed/canceled/unanswered outcomes. Generic `CallStatus=completed` is informational and cannot override authoritative Gather consent. Final PR-head Release Preflight `45004464750` passed all 8 jobs and backend staging integration `45004464735` passed. Merged as `46e44bc7f2b18b998e13cc519bce110e09ad0d10`.
- **Latest mainline verification:** Release Preflight run `45007294450` on exact current main SHA `9f59fecd7a79834437ef57bee1488fd6b7991797` completed with conclusion `success`; all 8 jobs passed: PostgreSQL 16, PostgreSQL 17, Swift core, XCTest iPhone 16, XCTest iPhone 16 Pro, audio analyzer, Terraform validate and repository policy. This is simulator/software CI evidence only.
- The previous mainline run `45006994080` completed as `cancelled` due to superseding push, not as a test failure and not as a full pass.
- Active Ruleset `protect main` (ID `27591151`) was read back again. It is active, targets `~DEFAULT_BRANCH`, has empty bypass actors, and still contains only `deletion` and `non_fast_forward`. It does **not** require PRs, the eight status checks, or linear history. The branch API reports `main` protected, but this does not establish that the required rules are configured. The connected GitHub actions expose ruleset reads but no ruleset administrative write action.
- Live branch inventory contains only `main` and stale branch `feat/twilio-live-acceptance-harness-20261122` at `834d8b91a30c547e67739cbe370bc2b46e0738a7`. PR #55 is closed/unmerged and the branch is superseded by merged PR #58. No branch-ref deletion action is exposed by the current GitHub connection; retain this as an admin/branch-cleanup action rather than claiming deletion.
- PR #56 remains open to track the privileged Ruleset update. It is not closed because the required administrative state has not been applied and verified.

### Current release decision

**Release remains BLOCKED.** The green mainline run proves the current repository software gates, not production readiness. Remaining independent gates are:

1. Privileged update and read-back of Ruleset #27591151: require PRs, all eight stable Release Preflight checks, linear history, force-push restriction, deletion restriction and no routine bypass actors.
2. Select and document one launch jurisdiction and intended product mode; obtain counsel approval for disclosure, lawful basis, vendor/data-transfer terms, retention and user rights. Keep `TWILIO_ENABLED=false` until approved.
3. Perform the opt-in staging Twilio acceptance only after the safety contract is satisfied: two authorized test participants, approved disclosure, dedicated staging account/numbers, spending cap, signed callbacks, positive consent, explicit refusal, no-answer, cancellation, media validation and independent Twilio/S3 deletion verification.
4. Provision AWS staging only after account/role/secrets/network/certificate ownership and a reviewed costed Terraform plan are available; then deploy, migrate, health-check and execute rollback evidence. No AWS resources have been applied.
5. Run physical iPhone/SIM/carrier/accessory tests for any native-call pathway claim. At least three repeats establish bounded feasibility only; the documented production-support threshold remains at least 20 consecutive successful core runs plus interruption/route-change scenarios. No physical-device or carrier acceptance is currently established.
6. Complete customer discovery, paid-pilot evidence, unit economics, support/incident readiness and App Store review before commercial release.

**Product boundary remains unchanged:** the Twilio route is an app-owned outbound two-party Conference, not capture or merge of an existing native SIM call and not access to Phone.app private audio. The companion/import path is the safe interim product mode while provider/legal gates remain closed.


## Historical execution record — 2026-11-22 (after PR #64)

**Current main SHA:** `4aff0d48b06b2bc6f47ce3e6129bdef3bf780477`.

- PR #63 merged as `d31d7df46809059224feb25b60f28ed3d1057a2e`; it refreshed the execution roadmap after PRs #60–#62.
- PR #64, **Constrain recording media redirects**, merged by squash as `4aff0d48b06b2bc6f47ce3e6129bdef3bf780477`. The final PR head was `991f27d8e6af67cef371976436249858d2b05eff`.
- PR #64 Release Preflight run `45009431882` completed successfully: all eight jobs passed, including PostgreSQL 16/17, Swift core, XCTest on iPhone 16 and iPhone 16 Pro simulators, audio analyzer, Terraform validation and repository policy. Backend staging integration run `45009431858` also passed. These are CI/simulated-stack results; no live Twilio media request, PSTN call, AWS operation or physical-device test occurred.
- Post-merge mainline Release Preflight run `45010887854` is attached to the exact main SHA above. At the time of this update, six of eight jobs had completed successfully; both simulator XCTest jobs were still in progress. Do not count this mainline run as a full pass until all eight jobs complete successfully.
- A new crash-consistency/idempotency finding is tracked in [Issue #65](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/65): S3 upload currently precedes the media row insert, and the insert conflict outcome is not used as the authoritative source for session finalization. The remediation requires a durable ingestion state/claim, authoritative duplicate resolution, reconciliation/compensation, and PostgreSQL-backed concurrency/failure tests. No speculative code change was made before designing that state machine.
- PR #64's redirect allowlist protects the Twilio credential-bearing request from arbitrary redirect targets. Continue to validate the actual S3 endpoint forms used by the approved Twilio account before any live acceptance.
- Release remains **BLOCKED**. Governance Ruleset #27591151 remains incomplete; physical iPhone/SIM/carrier acceptance, live Twilio staging acceptance, AWS deployment/rollback, legal/privacy approval and operational readiness remain unverified.

**Product boundary:** the Twilio path is an app-owned outbound two-party Conference, not recording or merging an existing native SIM/Phone.app call. The companion/import mode remains distinct.

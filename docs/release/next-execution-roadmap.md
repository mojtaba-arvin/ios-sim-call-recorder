# Release Readiness Roadmap — Post PR #52

**Status date:** 2026-12-01  
**Release status:** BLOCKED — software foundation and repository CI exist; external acceptance and governance are incomplete.  
**Historical baseline (2026-11-22):** `main` at `143b05017fb6eed610951c07e0e272f86d411835` after PR #59. The verified 2026-12-01 mainline snapshot below supersedes this historical record.

## Live reconciliation — 2026-12-14

Protected iOS `main` at this branch's base is `48f03e1b194e154e982be0aaf14fa8bfcedb7575`. The optional Ghif client lane has advanced without changing the local-companion product boundary:

- Ghif Mobile Client API is stable `1.0.0`, published in Ghif PR #291 at immutable commit `bd7773158754db477eca896da1f47b0eb8ffbf02`. This iOS package pin update records that exact source commit. Ghif telemetry remains `1.0.0-draft.1`; do not treat it as stable.
- iOS auth/session/device adapter PR #278 is merged. iOS telemetry sender PR #281 is merged at `9cb6af22b34002cda1fe245a0fb352130be727cc`; Release Preflight #49256102581 passed both iPhone 16 and iPhone 16 Pro simulator jobs after the cancelled Pro job was rerun.
- Android telemetry sender/queue PR #289 is merged. Android auth/device fixture pin update is pending in Android PR #294.
- iOS PR #284 (`feat/issue-282-ghif-telemetry-lifecycle`) is the remaining app-lifecycle integration review. It must preserve explicit opt-in, account-bound queue ownership and the offline recording/import boundary; do not merge until exact-head checks and review prove those invariants.
- Stable telemetry promotion remains open in Ghif #175 / Draft PR #273. No APNs/FCM delivery, store-install attribution, production telemetry activation or native SIM-call recording is claimed.

## 0. Latest execution update — 2026-11-22

- PR #59 merged at `143b05017fb6eed610951c07e0e272f86d411835`. Its pre-merge Release Preflight Run `45003000666` passed all eight checks, including XCTest on iPhone 16 and iPhone 16 Pro simulators after runtime provisioning.
- The post-merge commit was checked independently: no workflow run exists for the final main SHA. Root cause confirmed in `.github/workflows/release-preflight.yml`: `push` covered only `release/**`, not `main`.
- A focused follow-up proposes adding `main` to the canonical Release Preflight push branches so merge commits receive the same eight-check gate. This change must pass PR CI before merge; do not report it as active until merged and read back.
- A separate static security review found that the opt-in live Twilio harness accepted arbitrary HTTPS media URLs and unconstrained redirects. PR #61 proposes restricting downloads and redirects to HTTPS AWS S3 endpoints, with regression tests; it does not make provider calls.
- PR #62 corrects consent-event semantics: explicit non-affirmative DTMF is a refusal, while empty Gather and unavailable call outcomes are distinct; generic `CallStatus=completed` is informational. Regression tests and related backend/privacy/counsel documentation are included; CI is pending.
- For PR #60, only a completed run attached to the final PR head counts as validation; canceled runs from superseded commits are not evidence.

- PR #54 merged successfully as `dac0d409388af1623bbebd51306537ad0f842d56`.
- Final pre-merge PR head `7938c89c7053eee2ec0cc9b799f36b489aa9b00f` passed all nine matrix-expanded Release Preflight checks in Run `44995777499`; the separate infrastructure and repository-policy runs `44995777428` and `44995777383` also succeeded.
- Seven logical jobs are defined; PostgreSQL expands to two versions and XCTest to two simulator devices. All nine resulting checks passed on the same final PR head.
- PR #58 merged as `81b5d8c2cdfc947c2f3e2116831f519ab9035d6f`; final head `6766e6113fa7a26aa47a12406e491a1aa7388341` passed all eight Release Preflight checks and the unique Backend Compose lifecycle check (Runs `45000340766` and `45000340755`). The harness is dry-run by default; no live PSTN call has been made.
- PR #57 merged as `fe9748b08c63a3170d33910666fb350b2e1fd6e5`; its final head passed all eight Release Preflight checks (Run `44998126275`) and the unique Backend Compose lifecycle integration (Run `44998126244`).
- Ruleset ID `27591151` remains incomplete: only `deletion` and `non_fast_forward` are active. This connection exposes Ruleset GET but not administrative PUT/PATCH; do not claim governance is fixed.
- Post-merge live branch inventory contains only `main` and the superseded PR #55 branch `feat/twilio-live-acceptance-harness-20261122`. The former PR #53 branch and merged PR #58 branch are already absent.

## 1. Verified baseline

- PR #52 merged at `c236a414ab4e922811cd95004aadc356be5395c3` (159 commits, 60 files).
- PR #52 head: `225e63bb0bef38dfb73dbf5a7a9f7560bc1f4212`.
- Six CI workflows on that head completed successfully: backend/PostgreSQL lifecycle, Swift core, iOS simulator build plus app-hosted XCTest, audio analyzer, Terraform validation, and repository policy.
- These results prove CI execution for that commit only. They do not prove live Twilio account acceptance, physical iPhone/SIM compatibility, AWS staging deployment, legal approval, or production readiness.
- Existing CI workflows are path-filtered and independently dispatched. The new `release-preflight.yml` provides one all-PR release gate and stable job identities.

## 2. Workstream map and PR batches

Workstreams are ordered by release risk. Release Preflight jobs execute concurrently; the two XCTest device jobs each generate/build/test independently, with no serial simulator-build dependency. Backend staging lifecycle remains a separate path-filtered integration check.

| Batch | Workstream | PR scope | Dependency / exit condition |
|---|---|---|---|
| A1 | Governance + CI | `release-preflight.yml`, this roadmap, branch ruleset | CI jobs green; ruleset independently verified |
| A2 | Branch hygiene | Inventory stale refs and classify retention/deletion | No open PR, no deployment/release reference, no unique unmerged work |
| B | Twilio real-account harness | Opt-in staging harness, account/number preflight, consent and callback assertions, evidence bundle; merged implementation in PR #58 | PR #58 merged; credentials and approved test account still required for live acceptance |
| C | Physical iPhone/SIM protocol | Device/operator matrix, repeatable call/merge/import/route tests, evidence template | B is not a prerequisite for native-SIM tests; real devices/SIMs required |
| D | AWS staging | Terraform plan/apply gate, OIDC role, deploy, migration, service health and rollback evidence | A1 merged; AWS account, role, network and staging secrets configured |
| E1 | Security/privacy | Threat-model closure, key/retention/access review, dependency and callback security | B/D evidence available where relevant |
| E2 | Legal/product/operations | Counsel-approved disclosure, jurisdiction/product claims, support/incident/retention runbooks | External counsel and product owner sign-off |

**PR grouping:** A1 is one small CI/documentation PR. Ruleset changes are a separate administrative change, not hidden in a code PR. B, C, D and E are separate PRs or review batches; do not block independent documentation or protocol work on a live provider call.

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

The live branch inventory at this review contains five refs: `main`, `feat/twilio-live-acceptance-harness-20261122`, `fix/run-release-preflight-on-main-push-20261122` (PR #60), `fix/harden-live-harness-media-url-20261122` (PR #61), and `fix/distinguish-consent-decline-from-no-answer-20261122` (PR #62).

| Branch | Evidence | Classification | Action |
|---|---|---|---|
| `main` | Default branch | KEEP | Protected release base |
| `feat/twilio-live-acceptance-harness-20261122` | PR #55 closed/unmerged; no open PR references it. Compared with `main`, the harness script differs only by a one-character formatting/newline delta; README, backend README, harness tests and acceptance protocol are byte-identical. Its roadmap files are older than main. | DELETE CANDIDATE | Superseded by PR #58; retain until tags/deployment references are checked and the ref-deletion action is available |
| `fix/run-release-preflight-on-main-push-20261122` | Open PR #60; contains the `main` push trigger and roadmap reconciliation | KEEP | Active review branch; do not delete before PR #60 is resolved |
| `fix/harden-live-harness-media-url-20261122` | Open PR #61; hardens the opt-in media downloader and adds URL/redirect regression tests | KEEP | Active security review branch; do not delete before PR #61 is resolved |
| `fix/distinguish-consent-decline-from-no-answer-20261122` | Open PR #62; distinguishes explicit refusal from unavailable participants and aligns consent documentation | KEEP | Active consent-correctness review branch; do not delete before PR #62 is resolved |

Do not invent historical branch names. The PR #55 branch is 12 commits ahead and 3 behind by ancestry because the replacement PR was squash-merged; compare its actual file content before deletion. Current code/test/acceptance files are present on `main`; roadmap differences are stale historical text, not new implementation. Tags/deployment references were not verified through the available connector, and the connector exposes no ref-deletion action. Branch deletion is not a release gate and must not delay A1/B/C/D.

## 6. Release blockers — measurable actions

| Blocker | Action | Owner role | Acceptance criteria | CI / evidence |
|---|---|---|---|---|
| Governance incomplete | Apply the six governance requirements above | Repository admin | Ruleset read-back confirms PR, required checks, linear history, force-push restriction and deletion restriction | Ruleset JSON/screenshot + PR checks |
| CI gate optimization | PR #57 is merged; keep Release Preflight and unique Backend Compose lifecycle green on relevant PRs | CI owner | All eight matrix-expanded Release Preflight checks green on the same commit; Backend integration green when backend/Compose paths change | Actions run URLs + artifact IDs |
| Twilio unverified | Use `backend/tools/twilio_live_acceptance.py` (PR #58) in staging only; run consent accept/decline/no-answer, Conference lifecycle, recording-from-start, callback signature/account scope, retrieval, dual-channel validation and retention deletion | Backend/provider owner | Every scenario has expected terminal state; no cross-account callback acceptance; evidence includes sanitized call/Conference/Recording SIDs and timestamps | Manual workflow run, sanitized logs, test matrix; no secrets or phone numbers |
| Native SIM route unverified | Execute physical protocol on declared iPhone/iOS/carrier/SIM combinations; distinguish native SIM merge from app-owned Twilio Conference | iOS/device QA owner | Repeated runs per combination; record call topology, merge availability, import path, audio integrity, channel attribution, interruptions and failure modes | Signed device matrix, screen/video evidence where lawful, imported test files and analyzer report |
| AWS staging unverified | Provision staging with Terraform, OIDC, encrypted storage, migrations, API/worker/retention services, readiness and rollback | Cloud/platform owner | Deploy exact commit SHA; migration exit 0; ECS services stable; readiness passes; KMS/S3 access and retention deletion verified | Terraform plan/apply output, deployment run, ECS task/service output, health response, rollback record |
| Security/privacy review open | Review tenant isolation, callback auth, address encryption, logs, object lifecycle, IAM/KMS and data deletion | Security owner | Threat-model findings dispositioned; no secrets/PII in logs; key/retention controls demonstrated | Review checklist, policy tests, sanitized audit and deletion evidence |
| Legal approval open | Obtain jurisdiction-specific consent/disclosure and recording-law review; verify App Store/product claims | Legal counsel + product owner | Written counsel approval and approved disclosure copy; product wording does not claim universal native SIM recording | Signed legal decision and approved copy |
| Operations incomplete | Validate incident, failed-call, callback retry, queue recovery, retention and support runbooks | Operations owner | Each critical failure has detection, owner, recovery and evidence path | Runbook drill record and sanitized operational logs |

## 7. Execution policy / timeboxes

- A1 CI and governance read-back: one focused implementation/review cycle; CI jobs have 5–30 minute hard timeouts.
- B Twilio harness: PR #58 merged a dry-run-by-default script with mandatory `--execute`, `BRIDGE_ENVIRONMENT=staging`, a staging host and `TWILIO_LIVE_TEST_APPROVED=true`; first perform zero-cost configuration/preflight; live PSTN scenarios only on the approved test account and explicit manual dispatch.
- C physical tests: batch by device/iOS/carrier and execute all independent combinations in one lab session; do not infer support from simulator results.
- D AWS: run plan and static checks in CI first; perform apply/deploy only in the protected staging environment.
- E security/legal/product/ops: parallel document reviews; legal approval is a hard release gate, not a coding task.
- Stop and report the first failing gate with its run URL/log/artifact. Do not rerun successful jobs unnecessarily.
- Never label a test, benchmark, live call, deployment, legal review or device combination Passed without a durable artifact or signed external evidence.
- Release remains blocked until all release-critical rows in section 6 are accepted.


## Latest verified execution — 2026-11-22 (after PRs #60–#62)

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


## Latest verified execution — 2026-11-22 (after PR #64)

**Current main SHA:** `4aff0d48b06b2bc6f47ce3e6129bdef3bf780477`.

- PR #63 merged as `d31d7df46809059224feb25b60f28ed3d1057a2e`; it refreshed the execution roadmap after PRs #60–#62.
- PR #64, **Constrain recording media redirects**, merged by squash as `4aff0d48b06b2bc6f47ce3e6129bdef3bf780477`. The final PR head was `991f27d8e6af67cef371976436249858d2b05eff`.
- PR #64 Release Preflight run `45009431882` completed successfully: all eight jobs passed, including PostgreSQL 16/17, Swift core, XCTest on iPhone 16 and iPhone 16 Pro simulators, audio analyzer, Terraform validation and repository policy. Backend staging integration run `45009431858` also passed. These are CI/simulated-stack results; no live Twilio media request, PSTN call, AWS operation or physical-device test occurred.
- Post-merge mainline Release Preflight run `45010887854` is attached to the exact main SHA above. At the time of this update, six of eight jobs had completed successfully; both simulator XCTest jobs were still in progress. Do not count this mainline run as a full pass until all eight jobs complete successfully.
- A new crash-consistency/idempotency finding is tracked in [Issue #65](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/65): S3 upload currently precedes the media row insert, and the insert conflict outcome is not used as the authoritative source for session finalization. The remediation requires a durable ingestion state/claim, authoritative duplicate resolution, reconciliation/compensation, and PostgreSQL-backed concurrency/failure tests. No speculative code change was made before designing that state machine.
- PR #64's redirect allowlist protects the Twilio credential-bearing request from arbitrary redirect targets. Continue to validate the actual S3 endpoint forms used by the approved Twilio account before any live acceptance.
- Release remains **BLOCKED**. Governance Ruleset #27591151 remains incomplete; physical iPhone/SIM/carrier acceptance, live Twilio staging acceptance, AWS deployment/rollback, legal/privacy approval and operational readiness remain unverified.

**Product boundary:** the Twilio path is an app-owned outbound two-party Conference, not recording or merging an existing native SIM/Phone.app call. The companion/import mode remains distinct.

## Verified execution snapshot — 2026-12-01 (after PR #177)

**Current main:** `9421bd46352293e65d03c3f488ebbeb31e8e0ae7`.

- PR #177 merged the current-main Twilio acceptance-harness origin allowlist. Its exact-head Release Preflight, repository policy, commit identity and backend staging integration checks passed. The live harness remains opt-in and disabled absent an approved staging host, account, consent and explicit owner authorization.
- PR #179 refreshes product-validation evidence on current main without claiming interviews, paid commitments, legal approval or physical capture. Its Release Preflight is still running.
- PR #180 is the current-main roadmap reconciliation. It refreshes both roadmap documents against the verified issue, PR and branch inventory. Its Release Preflight is still running; Issue #137 remains open until merge.
- PR #181 reapplies the daily staging test-window budget alert changes on current main. Its Release Preflight is still running. Budget values and alert recipients remain unset pending account-owner approval; no AWS apply or paid resource is authorized by this change.
- Superseded PRs #175, #176 and #178 are closed; their original refs remain retained. Current-main replacements are #180, #181 and #179 respectively.
- PR #153 application-level outbox/provider observability and PR #154 provider credential-rotation software are merged. Issues #150 and #149 remain open for deployment and operational acceptance: CloudWatch alert routing/delivery, authorized credential cutover, old-key revocation and rollback.
- PR #169 signed iPhone artifact workflow and PR #173 unsigned marketplace archive workflow are merged. Issues #168 and #170 remain open for owner-provided signing, physical-device installation, SibApp Export compatibility, Sibche's confirmed current requirements and marketplace acceptance.
- Open issues: #2, #3, #18, #20, #48, #121, #122, #123, #127, #137, #149, #150, #168 and #170.
- The eight required Release Preflight identities remain enforced by the active `protect main` ruleset, including strict up-to-date status checks. PR branches must be based on current main; a green check on a stale base is not merge evidence.
- Dependencies: #2 requires a positive physical topology result from #18; #127 requires #48 to select the market/segment and lawful research basis; #121 requires approved budget/notifications (#123), isolated staging (#122), counsel-approved disclosure and authorized participants. Issues #3 and #20 remain independent physical accessory tracks.
- Active current-main branches: `docs/issue-48-refresh-20261201-product-evidence-mainline`, `docs/issue-137-reconcile-20261201-current-mainline` and `build/issue-123-daily-test-window-budget-rebase-20261201`. The #177 branch was automatically deleted after merge. Other stale refs for #121/#123/#137/#149/#150 are retained pending unique-commit/reference classification; do not delete them without confirming they are no longer needed.
- Product boundary: the companion app imports and manages audio files. The app-owned Twilio Conference path is separate and does not record or merge an existing native Phone.app/SIM call. No physical-device, carrier, accessory, customer, legal, AWS deployment, live-provider or marketplace acceptance is inferred from CI.

**Execution order:** merge #179, #180 and #181 only after all eight required checks pass on their exact current heads. Then pursue the approved #123/#122 staging prerequisites before any #121 live acceptance.


## Verified execution snapshot — 2026-12-01 (after PR #184)

**Current main:** \`0b7d7b6812a3450b48ca1778dec0cfa173e2b3ba\`.

- PR #184 merged the Issue #123 daily staging test-window budget guardrail. Exact PR head \`9f7bcb2840518f0b8a2856fd34a37c7d0504e08f\` passed Release Preflight run \`46671386874\` (all 10 jobs), Repository policy run \`46671386963\` and Commit identity run \`46671386723\`. The implementation requires a positive owner-approved daily USD budget, adds 50/80/100% actual-cost and 100% forecast alerts through the existing SNS topic, and documents that the recurring daily budget is not a hard spend cap and does not stop resources. No AWS resources were applied; no alert delivery is claimed.
- PR #182 (Issue #48 product-validation evidence refresh) and PR #180 (Issue #137 roadmap reconciliation) are merged. Issue #137 is closed. PR #177 (Issue #121 exact staging-origin harness hardening), #173 (Issue #170 unsigned iPhoneOS archive pipeline), #169 (Issue #168 signed IPA workflow), #154 (Issue #149 credential-rotation implementation) and #153 (Issue #150 observability implementation) are also merged.
- There are no open pull requests at this snapshot. The remaining open issues are #2, #3, #18, #20, #48, #121, #122, #123, #127, #149, #150, #168 and #170.
- The software portions of #123, #149 and #150 are implemented on main. Their external operational acceptance remains open: account-owner budget/anomaly/recipient approvals and verified SNS delivery (#123); isolated AWS staging deployment and operational checks (#122); deployed dashboards/alarms and synthetic notification delivery (#150); authorized secret rotation, task rollout, revocation and rollback (#149).
- Staging sequence: complete owner-controlled #123 approvals and notification verification before applying #122; only after staging, counsel disclosure, test numbers and participant authorization are established may #121 run live consent/media/deletion acceptance. No live Twilio calls or AWS apply occurred in this execution.
- Independent physical/product tracks: #3 (Bluetooth HFP), #18 (native SIM merge topology), and #20 (non-HFP/acoustic capture) can investigate independently with authorized hardware and consenting participants. #2 is downstream of a positive #18 topology result. #48 customer, commercial, legal and product go/no-go evidence can proceed independently; #127's selected-market carrier checks depend on #48 selecting the market, segment and lawful test basis.
- Distribution tracks: #168 has a merged signed-IPA workflow but still requires owner-provided Apple signing assets, a successful signed export, TestFlight processing and physical-iPhone installation evidence. #170 has a merged unsigned iPhoneOS archive pipeline but still requires SibApp Export compatibility testing, current written Sibche requirements, and separate marketplace/device acceptance.
- Retained branch refs for #121/#123/#137/#149/#150 are divergent from current main. Some are superseded attempts; the original #149 branch is a composite workspace with additional changes. No branch was deleted because the remaining divergent content has not been proven wholly redundant. Do not merge those refs wholesale or delete them without a per-branch content/reference audit.
- Product boundary remains unchanged: the iOS app is a local audio-import/library utility; the Twilio service is an app-owned two-party Conference. Neither proves native Phone.app/SIM call-audio capture. Simulator CI, Terraform validation and unsigned archives do not establish physical-device, carrier, AWS deployment, live-provider, legal, customer or marketplace acceptance.

**Next execution order:** (1) run the independent #3/#18/#20 hardware feasibility tracks and #48 customer/legal validation in parallel; (2) perform #127 only after #48 selects the launch market and lawful basis; (3) obtain owner approvals and verified alerts in #123, then provision and verify #122; (4) complete deployed #149/#150 operational acceptance and only then #121 live Twilio acceptance; (5) complete the separate Apple signing/device and marketplace acceptance tasks in #168/#170.


---

## Product-direction refresh — 2026-12-02

The current product separation, issue lanes, branch disposition, local companion release path and deferred service/research gates are documented in [iOS product direction and delivery plan](../PRODUCT_DIRECTION_2026-12.md). This addendum is the current cross-track decision record: local import/library distribution is the primary app path; Twilio/AWS is a separate optional service lane; native SIM/accessory capture remains research-only until exact physical evidence exists; Remote Vault is optional and contract-first.


## Current execution reconciliation — 2026-12-11

This section supersedes the older release-status, issue and branch snapshots above. The historical sections are retained as audit history, not as current instructions.

**Current main at reconciliation:** `3269f148234ea19b8b6761b6a94b226b40357e6e`. **Release decision:** no public release is scheduled; the local offline companion software foundation and unsigned archive pipeline are complete, while optional external acceptance remains owner-gated or explicitly not planned.

- **Versioning/releases:** `docs/release/versioning.md` remains authoritative. The repository has no GitHub Release and no semantic-version release tag. Existing `archive-*` tags are evidence/archive references, not product releases. Do not create `v0.x` or `v1.0.0` without a separate owner-approved release decision and exact-SHA acceptance evidence.
- **Unsigned archive:** Issue #170 is completed. Its owner-controlled follow-ups #168 (signed IPA), #218 (SibApp/device acceptance) and #219 (Sibche acceptance) are now closed with `not_planned`; no signed IPA, TestFlight, physical-device installation, SibApp export acceptance or Sibche submission acceptance is claimed or scheduled.
- **Local companion:** retain the product boundary as local audio-file import/library/playback/sharing. No native Phone.app/SIM call-audio capture is implemented or claimed. Native hardware/accessory tracks #2, #3, #18 and #20 remain deferred/owner-gated.
- **Twilio/AWS service lane:** #121, #122, #123, #127, #149 and #150 remain separate owner-gated operational tracks. Merged software and CI do not prove an AWS deployment, alert delivery, credential cutover, live PSTN call, legal approval or customer acceptance. Do not apply paid resources or use provider credentials without the corresponding owner authorization and reviewed evidence.
- **Remote Vault:** iOS client implementation PR #235 is merged. Ghif PR #179 merged at `2761e713ca2e66efc03294603b9b38084af21c62`; exact head `f497124684fc7a1e856fb666af0b14ebf8d2ec22` passed Go/Compose/container/policy run #48775979710 and live Kotlin/Swift conformance run #48775979915. The independent contract is still `1.0.0-draft.7` with no stable release/tag, so iOS issue #190 is deferred until stable v1 and exact-version conformance.
- **Optional Ghif client lane:** #247 records the same-source branded-build architecture; PR #249 records ADR-0004. PR #253 implements the first build-configuration slice but is not complete until exact-head CI passes and Ghif supplies its production bundle ID, registered App Group, icon assets and approved accent color. Ghif #174's auth/device API is now stable `1.0.0`; iOS PR #278 implements the adapter and this package pins the immutable stable source. Ghif #175's event-ingestion contract remains draft `1.0.0-draft.1`; Android PR #289 and iOS PR #281 implement the bounded queue/sender, while iOS PR #284 reviews opt-in app-lifecycle wiring. Do not invent endpoint or telemetry semantics. This optional lane must not make the offline companion depend on Ghif, APNs, telemetry or network access.
- **CI gate repair:** #251 is tracked by PR #252, which stabilizes required PostgreSQL/iPhone matrix check names for path-classified changes and avoids allocating macOS runners to skipped simulator suites. Merge only after all eight required checks pass on the exact PR head; no ruleset bypass or required-check weakening is allowed.
- **Current active PRs:** #253 (partial Ghif branded-build configuration), #255 (Bootstrap manifest schema repair prerequisite for #254), and #256 (architecture/roadmap docs). PR #252 merged at `53733429062ab3adf7e97e2c6d78092a250c921f`; PR #249 was closed as superseded by #256 after its unique documentation changes were copied onto a fresh branch based on current `main`. The remote inventory contains `main`, the three open PR heads, and one closed/superseded branch `docs/issue-247-ghif-branded-client` at `e90da49ac96d9cb998f7708253d8ca4ff44cb5d5`. Its work is preserved in #256; deletion remains pending because the available GitHub operations in this session do not expose delete-ref. No other unassociated branch exists.
- **Branch-lifecycle skill:** the target consumer manifest does not yet include `branch-lifecycle`; this gap is tracked in [#254](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/254). This review follows the Bootstrap-published skill at commit `b4b801c73d60da822adf207815f9d1627efd7de8` (skill blob `95fbe162a2060200c402b5ed64e8550aeaffa7d1`); the target's bootstrap-managed files were not changed as part of this release reconciliation.

**Execution rule:** finish the active CI/architecture/build PRs in dependency order. Keep #247 open until real Ghif-owned inputs are present. Keep #248 and #190 deferred until their external versioned contracts are stable. Do not create a release tag, sign an IPA, submit to a marketplace, make live provider calls or deploy AWS resources as an implied consequence of this roadmap refresh.

## Current execution reconciliation — 2026-12-12

This section supersedes the 2026-12-11 reconciliation above. Historical sections remain audit history, not current execution instructions.

**Main at reconciliation:** `742d4e2144506ab09f159f9bb6820e420fd29c02`. **Release decision:** no public release is scheduled; no semantic-version product release tag has been created.

- **Branch lifecycle:** PR #263 installed the Bootstrap-pinned `branch-lifecycle` skill and playbook; PR #264 added its repository-owned catalog entry and refreshed manifest verification evidence. Issue #254 is closed. The read-only task-v1 inspect smoke passed on the exact skill-install merge SHA `90a90f5c1e951bc5604c878077fd4ddb9fb59586` in run [#48946086800](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/48946086800), using `contents:read` and reporting a clean working tree.
- **Branch inventory:** after PR #264, complete branch/PR pagination showed only `main`, zero open PRs and no orphan/unassociated branches. The PR #260, #263 and #264 heads were deleted after merge.
- **Ghif branded build — #247:** PR #260 merged the isolated Ghif Xcode configuration and scheme at `ac74c519c01db68a57eed1e53652ef5022778310`. Keep #247 open only for Ghif-owned production bundle ID, App Group/Keychain group, URL scheme/entitlements, icon/logo assets and approved accent color. No production identity or branded acceptance is inferred.
- **Ghif account/services — #248:** still depends on Ghif #174 (mobile session/device API contract) and #175 (product-event ingestion contract), both still open. Do not invent endpoints, event names or properties.
- **Remote Vault — #190:** the independent contract remains `1.0.0-draft.7`; no stable v1 release/tag exists. Keep the optional iOS sync client deferred until stable immutable v1 and exact-version conformance.
- **Local companion boundary:** the app remains a local audio-file import/library/playback/sharing utility. Native Phone.app/SIM call-audio capture is not implemented or claimed.
- **Release/distribution:** #170 unsigned archive pipeline is complete; #168 signed IPA and #218/#219 marketplace/device tracks are `not_planned`. No signed IPA, TestFlight, physical-device, SibApp or Sibche acceptance is claimed.
- **Service/operations lanes:** #121, #122, #123, #127, #149 and #150 remain separate owner-gated Twilio/AWS work. No paid resources, live PSTN calls, provider credential use, AWS deployment or customer acceptance is implied.
- **Next READY work:** none is currently identified in the local app. Keep umbrella #200 open and deferred until a specific non-owner-controlled implementation slice becomes READY; preserve the owner-input and external-contract blockers above.


## Verified execution reconciliation — after PR #266 (2026-12-12)

**Current protected main:** `2de39330c91aa7ba225b93e104a60670d18db30c`.

- PR #260 merged the optional Ghif Xcode scheme/configuration at `ac74c519c01db68a57eed1e53652ef5022778310`. Exact PR head `bbf21ca26c01ac57f6e7d77f9360f5853f4539a9` passed Release Preflight run #48835878055 across all required checks, including both simulator XCTest jobs, Swift core, PostgreSQL 16/17, Terraform, audio analyzer, repository policy and commit validation. The separate unsigned archive and signing-fixture runs #48835878083 and #48835877999 passed. Post-merge Release Preflight #48943794092 passed on the merge commit.
- PR #266 merged the canonical Ghif brand-profile and JSON Schema links into the iOS build guide. The profile contract is Ghif-owned; production identifiers, namespaces, approved palette and real assets must come from Ghif.
- Main's latest push run #48968683016 passed as a documentation-only run. Simulator, Swift, backend and Terraform suites were correctly skipped by path classification; this run is not fresh product-test evidence.
- Before this roadmap refresh, the complete branch/PR inventory contained only protected `main` and no open PRs. The current complete inventory contains `main` plus this PR #267 branch; direct ref read-back matches the PR head SHA and the pinned reconciler returns `MATCHED`. There are no orphan refs; this documentation PR is the only active non-main work.
- #247 remains blocked on real Ghif production inputs; #248 remains blocked on Ghif #174/#175 stable API/event contracts; #190 remains deferred pending Remote Vault stable v1.
- No READY local-companion implementation slice is currently identified. Keep #200 open/deferred. Physical iPhone, carrier, signing, marketplace, live Twilio, AWS and legal/customer acceptance remain separate evidence gates; none is inferred from simulator CI.

No release tag was created, no paid infrastructure or provider calls were initiated, and no protected-branch or CI control was bypassed.


## Live release reconciliation — 2026-12-13

**Source snapshot:** `bbd875b9b774aad4b87ca7a499cb01b2fb6cf3e0` on protected `main`. No public release is scheduled.

### Product/version identity

- The repository policy is Semantic Versioning. The first release, if explicitly approved, is a limited `0.1.0-alpha.N` product release; the stable `v0.1.0` tag is not implied by the Xcode build setting `MARKETING_VERSION=0.1.0`.
- No semantic product release tag or GitHub Release is currently published. Existing archive/evidence references, if present, are not product releases.
- Do not create a tag or Release until the exact candidate has a reviewed changelog entry, exact-SHA required checks, release notes with explicit limitations, and owner-approved release intent.

### Three separate distribution artifacts/gates

1. **Unsigned marketplace archive (#170):** the manual/CI archive workflow builds an unsigned iPhoneOS `.xcarchive`, validates app/Share Extension identity, App Group and arm64 platform, and emits provenance/checksum. It is not an IPA, not signed, not proof of SibApp Export compatibility and not marketplace acceptance. The repository-owned archive workflow is complete.
2. **Signed IPA (#168):** `.github/workflows/ios-device-release.yml` is manual-only and restricted to `main`; it requires owner-provided Apple Distribution certificate/password, App Store provisioning profile and Team ID secrets. The signing verifier fixture workflow tests validation logic only. No successful signed IPA export, TestFlight processing or physical install is evidenced. #168 is `not_planned` until a deliberate owner-operated release request supplies signing assets.
3. **Marketplace publication (#218/#219):** SibApp GUI export/device registration and Sibche publisher requirements/submission are separate from archive generation and core app completion. Both issues are `not_planned`; no publisher account action, physical installation or marketplace approval is claimed.

### Current evidence and product claims

- PR #268 merged native Phone handoff/platform boundary research; PR #269 merged HFP candidate research; PR #271 merged non-HFP candidate ranking. Their Release Preflight results are software/documentation validation only, not hardware acceptance.
- The product remains a local audio-import/library companion. No native Phone.app interception, universal SIM-call recording, carrier compatibility or accessory capture is claimed.
- App-owned Twilio Conference is a separate optional service path and does not establish SIM-call capture. No AWS staging, live Twilio/PSTN call, paid provider use, legal approval or production deployment is claimed.
- The local companion can be developed and tested independently of signed distribution, marketplace packaging, Ghif, Remote Vault, AWS and Twilio.

**Publication decision:** no tag, GitHub Release, signed IPA, TestFlight upload, SibApp export or Sibche submission was created or triggered in this reconciliation.


### Next execution order — 2026-12-13

1. **PR #273 / Issue #247:** Release Preflight is green on exact synchronized head `dbd1b00c95e48b450c7d508dbd23588ba3b0193f` against main `fdfe6a48e8d62f778a16f3451d132bf4eab4a6bf` (run [#49126733711](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49126733711), all 11 jobs passed). The PR is mergeable and has `behind_by=0`, but has no submitted reviews. `.github/CODEOWNERS` assigns the entire repository only to `@mojtaba-arvin`, who is also the PR author. Keep the PR open until a different authorized human performs and records an independent security review on this exact head; merge only if that review and all required checks remain valid.
2. **Ghif branded build:** obtain the actual Ghif-owned bundle ID, App Group/Keychain/background-session identifiers, relevant URL/APNs entitlements, logo/icon archive and SHA-256, approved accent colors, and approved runtime API base URL/client ID. Then run the pinned profile builder and record the exact resulting build evidence. Do not substitute invented production values.
3. **Ghif integration / Issue #248:** wait for stable, versioned Ghif #174/#175 contracts before implementing auth/device/event adapters. Preserve the offline path and do not infer routes or telemetry semantics from draft documentation.
4. **Accessory research / Issues #3 and #20:** keep both deferred until authorized physical iPhone/accessory test tuples are available. Run repeatable local/remote speech checks and preserve device, firmware, route and diagnostic evidence; do not claim hardware acceptance from simulator CI.
5. **Remote Vault / Issue #190:** keep production sync disabled until stable immutable v1 is published, then re-pin and rerun exact-version conformance.
6. **Distribution:** no signing, TestFlight, SibApp/Sibche publication or release tag is authorized by these engineering changes. Those remain separate owner-operated decisions.

## Live execution reconciliation — 2026-12-17

This snapshot supersedes the 2026-12-14 execution reconciliation above. Historical sections remain audit history, not current execution instructions.

**Protected default branch:** main at 72cddf36f7d44754220636d1da95014f28f0901e. **Release decision:** no public product release is scheduled; no semantic-version product release tag, signed IPA, TestFlight upload or marketplace submission is authorized or evidenced.

### Current implementation and exact upstream pins

- **Primary product boundary:** the iOS app remains a standalone Local Companion for user-mediated audio import, private library, playback, export/share, delete and recovery. It must remain usable without Ghif, Remote Vault, AWS, Twilio or network access.
- **Native SIM/Phone.app audio capture:** not implemented or claimed. CallKit/Phone handoff and accessory research remain separate evidence tracks. App-owned VoIP/Conference is a distinct optional service path and must never be described as native SIM-call recording.
- **GHif product E2E:** [PR #293](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/293) consolidates the local product E2E, the native GHif published-image Compose overlay, immutable source/image verification and bounded backend startup. It checks out current protected GHif main 966d61853aa6d08c02ec803f9fb04b12614e0fef, uses API image ghcr.io/mojtaba-arvin/ghif-api@sha256:084dc2f083833133536dfc46694f3bba17d98aa72f435a434ddd75e1efb707f9 and worker image ghcr.io/mojtaba-arvin/ghif-worker@sha256:b2f481c11078889026682f0c28febb874406f5286b74565c77c4de0e01c1487c, both published from that exact GHif source by [run #49994241876](https://github.com/mojtaba-arvin/ghif/actions/runs/49994241876). VoxPipe is pinned to current protected main a628cc403e6ddd468d925789df91ecf8082df145.
- The E2E builds VoxPipe's source-controlled PostgreSQL/pgBackRest and processing services, then starts the complete stack using GHif's native published-image Compose overlay and product_dev.py up. The backend startup step is bounded at 60 minutes and the whole Intel macOS job at 120 minutes; no build, health, authentication, upload, transcript, restart or evidence assertion is skipped to obtain a green check.
- PR #293's earlier exact-head Release Preflight [#50005245548](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/50005245548) passed. Live E2E [#50005232832](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/50005232832) had reached integrated backend startup on the pre-roadmap commit. This documentation commit advances the PR head, so that run is not final-head acceptance evidence; require fresh Release Preflight (including commit identity) and live E2E on the new exact head.
- Acceptance requires the native Simulator app to authenticate with a disposable OTP, upload a real synthetic WAV through GHif, show the actual VoxPipe transcript, restore session/transcript state after app restart, upload sanitized evidence, and tear down disposable services. No simulator-only build, backend health check, skipped/cancelled stage or earlier-head run is sufficient.

### Optional Ghif client and review gate

- [PR #292](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/292) contains the optional authenticated push-token registration/revocation client and session-safe logout handling. It does not acquire OS APNs/FCM tokens, request notification permission, deliver pushes or establish provider delivery.
- This is a high-risk session/logout lifecycle change and requires an actual independent human review. .github/CODEOWNERS currently assigns the repository only to @mojtaba-arvin; no independent review has been submitted. Keep PR #292 open and do not merge it until an authorized reviewer outside the author reviews the exact current diff. Its passing Release Preflight does not replace that review.

### Complete branch and PR inventory

The paginated live inventory contains exactly five refs:

| Ref | PR / state | Disposition |
|---|---|---|
| main | Default branch | Keep |
| feat/issue-248-push-token-client | PR #292 open | Preserve pending independent human review |
| fix/pin-ghif-product-e2e-images | PR #293 open | Active implementation; merge only after exact-head E2E and all required checks pass |
| test/issue-295-retest-ghif-product-e2e-current-voxpipe | PR #296 closed as superseded | Its upstream pin change is retained in PR #293; preserve until #293 merges and Issue #295 closes, then retire through Gateway GH-005 |
| fix/issue-376-pin-published-ghif-images | PR #297 closed as superseded | Its immutable-image verification and regression coverage are retained in PR #293; retire through Gateway GH-005 only after all workflows on its exact head are terminal |

PR #296 and PR #297 were closed as superseded, not merged. Their useful changes were consolidated into PR #293 with newer protected upstream pins. No force-push, direct-main push or ruleset bypass was used. The #376 branch is not yet deleted: its old Release Preflight run [#50003975215](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/50003975215) was still active at this snapshot. Gateway GH-005 must independently recheck the exact branch SHA, default-branch SHA, open PR/Issue references, active workflows and changed-path disposition before deleting it. The Gateway GH-002 cancellation executor defect is tracked separately in [Gateway issue #7793](https://github.com/mojtaba-arvin/github-agent-gateway/issues/7793); no direct ref/API fallback is permitted.

### Remaining execution order

1. Finish PR #293 on its final exact head. Merge only after fresh Release Preflight, commit-identity validation, the complete native Simulator E2E and sanitized evidence all pass. Issue #295 closes through the merged PR.
2. After #293 merges and #295 is closed, retire the superseded #296 branch through Gateway GH-005 with exact-SHA and no-linked-work read-back.
3. After the old #297 workflow is terminal, retire fix/issue-376-pin-published-ghif-images through Gateway GH-005; verify the ref is absent afterward.
4. Keep PR #292 open for independent human review. Do not bypass the high-risk review gate or claim APNs/FCM delivery.
5. Keep parent Issue #248 open until the native product E2E and any remaining stable Ghif contract integration are accepted. Keep upstream GHif issues #376 and #310 open until the consumer E2E and sanitized evidence are complete.

No live PSTN call, AWS deployment, paid provider operation, signing operation, physical SIM-call capture, legal approval or public product release is inferred from this roadmap or CI.


## Live correction — 2026-12-17 upstream pin and branch audit

This section supersedes the earlier same-day execution snapshots above. A fresh live audit found that the earlier GHif 966d / image 084 + b2 and VoxPipe a628 pins were stale; they must not be used as current acceptance evidence.

### Exact upstream code and image provenance

- GHif protected main HEAD is 7bbf65a0b274ca8801d8508e71b9e750238a53a2. Its only difference from code revision 4b4b9b13d1a4ace97550189857f0197619bf17de is docs/ROADMAP.md; the product code and published-image build inputs are unchanged. The iOS workflow pins the exact code revision used by the published images so their revision labels and provenance match.
- Successful GHif multi-architecture API/worker publication, SBOM, BuildKit provenance and GitHub attestations: [run #50003164085](https://github.com/mojtaba-arvin/ghif/actions/runs/50003164085).
- API image: ghcr.io/mojtaba-arvin/ghif-api@sha256:e69e1b0f4514cf95038fa116fc9ad702df879fca79dcf512b30a3b6b2626f9a0.
- Worker image: ghcr.io/mojtaba-arvin/ghif-worker@sha256:dd6a8bdece2eac4966d61aa2ec53fd62571757f34feb86acbde73e121d24dbdf.
- VoxPipe protected main: ff485988955025011ca3d72c9efca37fdc195af0.
- The iOS E2E workflow is now pinned to GHif code revision 4b4b9b13d1a4ace97550189857f0197619bf17de, those exact API/worker digests, and VoxPipe ff485988955025011ca3d72c9efca37fdc195af0. It uses GHif's native published-image Compose overlay and product_dev.py up; it builds VoxPipe from the pinned source checkout and verifies runtime image RepoDigests and revision labels.
- Earlier E2E run #50006185759 used the stale GHif/VoxPipe pins and was cancelled. It is not acceptance evidence. The subsequent corrected-pin run on the previous PR head is also superseded by this final documentation/workflow reconciliation; require a fresh exact-head E2E after this section's commit.

### Completed integration work and contract state

- Merged iOS PRs #278, #281, #284, #286, #287, #290, #291 and #294 deliver the stable Ghif Mobile Client API consumer, authenticated bounded telemetry sender, explicit opt-in/session-bound lifecycle, recording upload/transcript UI, local product E2E workflow, stable telemetry consumer pin and profile-driven branded simulator build.
- Ghif #174 and #175 are closed; stable Mobile Client API 1.0.0 and telemetry 1.0.0 contracts and exact-version iOS consumer implementations are complete. Telemetry remains explicit opt-in and off by default. The current Ghif brand profile still sets identityDevice, telemetry, push and Remote Vault disabled; the iOS profile helper still fails closed until profile-to-runtime feature wiring receives a separate reviewed implementation and owner approval.
- Ghif #310 and #376 remain open only for final native iOS E2E and published-image/product-stack acceptance; they are not reasons to retain the deleted iOS implementation branch.

### Live PR and branch inventory

The complete live iOS branch inventory now contains exactly four refs:

| Ref | PR / state | Disposition |
|---|---|---|
| main | Protected default | Keep |
| feat/issue-248-push-token-client | PR #292 open | Preserve; independent human review required |
| fix/pin-ghif-product-e2e-images | PR #293 open | Active corrected exact-head E2E implementation |
| test/issue-295-retest-ghif-product-e2e-current-voxpipe | PR #296 closed as superseded | Retain only until PR #293 merges and Issue #295 closes, then delete through Gateway GH-005 |

The superseded fix/issue-376-pin-published-ghif-images ref at SHA a549434f93f887987c8c4583c959cf0f16927933 was deleted through Gateway GH-005 request [#7798](https://github.com/mojtaba-arvin/github-agent-gateway/issues/7798). Gateway verified the expected branch/default SHAs, no open PR or linked target-issue work, no active workflows and complete inventories; a fresh paginated branch inventory confirmed the ref is absent. Its upstream GHif issue #376 remains open for acceptance, not because the iOS branch is needed.

### Remaining execution order

1. Complete a fresh exact-head Release Preflight (including commit identity) and the corrected native Intel macOS E2E. Require OTP authentication, GHif-only synthetic WAV upload, real VoxPipe transcript projection through Ghif, app-restart restoration, sanitized evidence upload and cleanup. Merge PR #293 only after all required checks and assertions pass; Issue #295 closes through the merge.
2. After #293 merges and #295 closes, delete the superseded #296 test branch through Gateway GH-005 with exact-SHA and post-delete read-back.
3. Keep PR #292 open until an independent authorized human reviews the exact current diff. Do not bypass the P1 session/logout review gate; this optional client does not block the offline companion.
4. Keep Remote Vault #190 separate and deferred until its independent contract publishes stable immutable v1. Physical SIM/accessory research and carrier/legal/distribution work remain separate owner/evidence gates.

No native Phone.app/SIM call-audio capture, live PSTN call, production push delivery, production telemetry activation, signed IPA, TestFlight, marketplace approval or public product release is inferred from this CI.

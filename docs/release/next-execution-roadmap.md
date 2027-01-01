# Live reconciliation — 2027-01-01 (authoritative; GitHub read-back at current PR head)

**Protected `main`:** `a3cdbfc2c411de7d15f4d41fa3feda9a8801efc3`. **Release decision:** no public product release, AWS staging deployment, live Twilio/PSTN call, physical-device acceptance, or legal approval is claimed.

### Merged implementation and exact merge SHAs

| PR | Merge SHA | Verified scope |
|---|---|---|
| [#409](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/409) | `8d7efcbcefe05ae30a15d7580b7b647b81bc92da` | Trusted-event-only image provenance signing and integration of the preceding CI/Simulator implementation branches. |
| [#412](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/412) | `56118bf8cb689ca56b45bbe3b633e36e0937e94b` | Bounded cold Simulator boot budget; 60–900 second validation remains enforced. |
| [#419](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/419) | `c4dc4aa84857dc5fae3342fdecdf79f5b8d32d5b` | Previous live-roadmap reconciliation; superseded by this current section. |
| [#424](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/424) | `a3cdbfc2c411de7d15f4d41fa3feda9a8801efc3` | Destination branch policy attestation and repository branch-policy integration. |

### Current PR and exact-head validation

- **Only open PR:** [#421](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/421), `fix/issue-411-minio-image-pin`.
- **Current head:** `89b0615ecf56eaf8ec90d2ecf159b1072b49b0bd`; parent chain includes the Simulator preboot correction at `405e9134a90b396c1bbd12cecfb7a162c70dc9bb` and owner-authored test-only guardrail commits `13d4568` and `b61ac0e`.
- The branch is 31 commits ahead of protected `main`, 0 behind. Gateway GH-020 [request #20388](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20388) performed the non-force branch synchronization; exact branch/base read-back confirmed no behind commits.
- Branch Name Enforcement [#53173955930](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/53173955930): **queued**.
- Current-head Release Preflight [#53173955907](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/53173955907): **pending**; the preceding run on `05baae7` [#53173529961](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/53173529961) remains in progress.
- Current-head PR-event Product E2E [#53173955990](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/53173955990): **pending**; the preceding run on `b61ac0e` [#53169724634](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/53169724634) remains in progress.
- Gateway GH-001 request [#20411](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20411) dispatched exact-head workflow-dispatch run [#53171154053](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/53171154053) on `b61ac0e`; that run **failed** because the selected Simulator never exposed SpringBoard/backboardd/AccessibilityUIServer and xcodebuild timed out waiting for the destination. GH-001 request [#20421](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20421) was closed `not_planned` without creating another run; it was not retried. No exact-head Product E2E pass is claimed.
- The runtime correction starts cold Simulator boot on the already-selected UDID, then waits for `xcrun simctl bootstatus <UDID> -b` with a 360-second hard timeout before launching the system-UI readiness monitor and native build. The monitor runs concurrently with `xcodebuild` under a 900-second hard deadline and requires `SpringBoard`, `backboardd` and `AccessibilityUIServer`; the final E2E phase still revalidates the same UDID. This bootstatus gate was added after the exact-head dispatch run on `b61ac0e` showed that `simctl spawn` could not reach the selected device and Xcode timed out. Owner-authored test commits `13d4568` and `b61ac0e` align the boot/UI guardrails, `05baae7` replaces the brittle private share-sheet identifier assertion with visible action assertions, and `89b0615` adds bootstatus verification plus bounded-timeout tests.
- Earlier exact-head runs on `a1bf4af`, `405e913`, `13d4568`, `b61ac0e` and `05baae7` are superseded; none is current-head acceptance evidence. Release Preflight [#53169059574](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/53169059574) on `405e913` failed because an older Simulator-destination test still asserted deferred boot (`GHIF_PRODUCT_E2E_BOOT_SIMULATOR=false`). The owner-authored `05baae7` follow-up updates the share-sheet test to assert visible actions rather than a private UIKit identifier. The current head `89b0615` includes both fixes.
- The stale Product E2E run [#53151456086](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/53151456086) on superseded SHA `3a48be037113c93061332aa4b51042816e1c609c` is now terminal `cancelled`. Gateway GH-002 [request #20395](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20395) had received HTTP 202 but bounded read-back was previously `in_progress`; Gateway finalized it as `RESULT_UNCONFIRMED` with `retry_authorized=false`. The run later reached `cancelled`; no cancellation retry was issued. It is not acceptance evidence.

### Current branch inventory and preservation

There are **16 non-default code refs** at this read-back. The separate documentation branch for this issue is also present, so the repository currently has **17 non-default refs** (main excluded).

| Non-default code ref | Exact current SHA | Content replacement |
|---|---|---|
| `feat/issue-248-push-token-client-mainline` | `4b4d3d230bc966164e375d1b299d7fbbfacd1403` | PR #409 |
| `feat/issue-248-push-token-client-mainline-v2` | `006608b817822ab43aaad034d38a3341eb30e79e` | PR #409 |
| `fix/issue-299-otp-bridge-startup` | `1cf29af84de5efb3f2ee4f6b467493d05b8766aa` | PR #409 |
| `fix/issue-299-otp-bridge-startup-v2` | `bd7ffb7198b4a7cbd6bd6b252272dd7bb939a466` | PR #409 |
| `fix/issue-353-xctest-main-actor` | `dc7707efa41a4f02039e4d373a85c9cd8fb7ab1b` | PR #409 |
| `fix/issue-353-xctest-main-actor-v2` | `5a4505e8f7db428604e770fa2929290c88787649` | PR #409 |
| `fix/issue-361-resolve-ios-simulator-destination` | `65922bdf75564836ed24e90071db136dd5709699` | PR #409 |
| `fix/issue-361-xcode-valid-simulator-stacked` | `c2b0e12af0b229f1aed22ed8f3c81cbaf68ff1c6` | PR #409 |
| `fix/issue-361-xcode-valid-simulator-stacked-v2` | `3bde10461db6bd03452553911b51d74f962e3780` | PR #409 |
| `fix/issue-369-reuse-verified-python-image` | `a140587358f1520d03765b25b2aaccbea05079b1` | PR #409 |
| `fix/issue-369-reuse-verified-python-image-v2` | `79de8ed625c996818925ea36951dbeeb14bc5fe0` | PR #409 |
| `fix/issue-371-bound-simctl-inventory-timeout` | `45844b7cace9ccf906877d106d4a3cbcddce4eb2` | PR #409 |
| `fix/issue-371-bound-simctl-inventory-timeout-v2` | `a73edd6d3adb38feb8d2b0d2bf2bd314d8c3e5e3` | PR #409 |
| `fix/issue-382-extend-voxpipe-image-load-timeout` | `35169c8e386aac80d28c8be8c2735aa6a557867f` | PR #409 |
| `fix/issue-411-compose-exited-init-health` | `ee0c6b23f2407e7689a25ddbfdddb9965f106b91` | PR #421 |
| `fix/issue-411-minio-image-pin` | `89b0615ecf56eaf8ec90d2ecf159b1072b49b0bd` | PR #421 |

- Fifteen historical annotated archive tags already exist and were read back against their exact branch-tip commits. No new archive tag is planned for the active PR branch: the current branch-lifecycle policy says not to create redundant tags when the useful content is integrated through a merged PR and the source SHA remains recorded in the PR/Issue.
- No GH-005 branch deletion has been performed yet. After PR #421 merges and merged-main Product E2E passes, close the repository-owned implementation issues, then retire each code ref through Gateway GH-005 using exact-SHA/tree/PR/Issue/workflow preflight and per-ref read-after-delete HTTP 404. Do not discard unique content; integrate it or leave that ref unresolved.
- The documentation branch `docs/issue-413-reconcile-live-integration-and-branch-lifecycle` carries this reconciliation. It is to be merged after the final per-ref cleanup evidence is appended, then itself retired through GH-005. Final expected inventory: `main` only.
- Repository setting `delete_branch_on_merge` is temporarily `false` (original value `true`) to prevent implicit deletion before GH-005 evidence. Restore `true` through Gateway GH-024 after explicit cleanup. `allow_auto_merge` remains `true`.

### Gateway qualification and operation boundary

- Gateway App ID: `6081322`; pinned Gateway ref: `1adf15e1a814099b07c9430b4a83ce0162de8e26`; Skill version: `0.4.0`.
- GH-022 branch-retirement qualification [#20403](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20403) is closed and qualified the GH-005 read/write boundary. Extended metadata-read qualification [#20398](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20398) is also closed.
- GH-022 workflow-dispatch qualification [#19891](https://github.com/mojtaba-arvin/github-agent-gateway/issues/19891) is closed with `actions:write` and `contents:read`; GH-001 request [#20411](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20411) dispatched exact-head run #53171154053, which failed on simulator boot readiness. GH-001 request [#20421](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20421) was closed `not_planned` without a target run and was not retried. GH-022 workflow-cancellation qualification [#20391](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20391) is closed with `actions:write`; GH-002 cancellation request #20395 remains `RESULT_UNCONFIRMED`, although its target run later reached terminal `cancelled`.
- GH-020 branch-sync qualification [#20387](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20387) and request #20388 are closed; PR #421 is synchronized at 0 behind.
- GH-024 request [#20303](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20303) set `delete_branch_on_merge=false`; restore the original `true` after the GH-005 pass.
- GH-005 is owner-standing for this target and is the only permitted branch-ref deletion path. Its GitHub delete-ref operation is non-atomic; exact-SHA preflight plus read-after-delete verification are mandatory.

### Open issue and release-evidence boundary

The current read-back contains **27 open Issues and 1 open PR (#421)**. Do not edit machine-maintained Issue #334.

- Repository-owned implementation issues awaiting exact-head/main verification before closure: **13** — #248, #299, #313, #319, #353, #361, #364, #369, #371, #382, #399, #408, #411.
- Documentation reconciliation: **1** — #413 (this work).
- Machine-maintained index: **1** — #334 (do not edit manually).
- Execution tracker: **1** — #200.
- External/product-release evidence: **11** — #2, #3, #18, #20, #48, #121, #122, #123, #127, #149, #190. These require physical SIM/device/Bluetooth/call/acoustic/Data Protection evidence, customer/carrier/pilot evidence, authorized provider credentials/alerts/rotation, or a stable immutable Remote Vault v1 contract. Simulator CI does not satisfy these gates.

### Remaining execution order

1. Finish current-head Branch Name Enforcement #53173955930, Release Preflight #53173955907 and Product E2E #53173955990; resolve failures without weakening checks. The earlier dispatch run #53171154053 failed before the bootstatus fix and is not acceptance evidence.
2. Once exact-head checks pass, enable Auto Merge for PR #421 using squash (linear-history ruleset), then verify Release Preflight and Product E2E on merged `main`.
3. Close the 13 repository-owned implementation issues only after successful merged-main verification.
4. Execute GH-005 separately for each of the 16 code refs, recording exact ref SHA, replacement PR, default-branch SHA, Gateway request ID, HTTP delete result and read-after-delete 404.
5. Restore `delete_branch_on_merge=true` through GH-024 and verify repository settings.
6. Append all per-ref results and final main-only inventory to this document; merge the documentation PR and retire its branch through GH-005; close #413 and update/close tracker #200 only when no executable repository-owned work remains.

---

# Historical snapshot — 2027-01-01 (pre-PR #424 and PR #421)

**Protected `main`:** `740c9ef44b7473f4f0c66a49ba43866f859c6c9a`. **Release decision:** no public product release, AWS staging deployment, live Twilio/PSTN call, physical-device acceptance, or legal approval is claimed.

### Merged implementation and exact-head evidence

- **PR #409** merged at `8d7efcbcefe05ae30a15d7580b7b647b81bc92da`. Exact-head Release Preflight #52714198754 passed; exact-head GHif Product E2E #52713841478 failed.
- **PR #412** merged at `56118bf8cb689ca56b45bbe3b633e36e0937e94b`; it raises the bounded cold Simulator boot budget to the existing 900-second maximum. Exact-head Release Preflight #52742885631 passed; exact-head GHif Product E2E #52742885497 failed. The 60–900 second validation and timeout diagnostics remain enforced.
- **PR #417** merged by Squash at `740c9ef44b7473f4f0c66a49ba43866f859c6c9a`. Its fix uses `docker compose ps -a -q` so successful exited one-shot initializers are discoverable and their `exit_code=0` can be checked. Exact-head Release Preflight #53117751820: **success**. Exact-head Product E2E #53117751771: **pending**; it did not provide a passing terminal result before merge.
- **Merged-main verification for PR #417:** Release Preflight #53117839338: **success**; GHif Product E2E #53117839297: **in_progress** on `740c9ef44b7473f4f0c66a49ba43866f859c6c9a`. The latter remains the final acceptance gate; close Issue #411 only after this run succeeds and its sanitized evidence is read back.

### Current issue boundary

- Open Issues at this read-back: **29** (includes machine-maintained Issue #334, which is not to be edited manually).
- Repository-owned CI/code work is separate from genuine external release evidence: #2/#3/#18/#20 require physical SIM/device, Bluetooth, call-path, acoustic or Data Protection evidence; #48/#127 require customer/pilot and carrier evidence; #121–#123/#149–#150 require authorized provider credentials, billing, alert delivery and secret-rotation evidence; #190 requires a stable immutable Remote Vault v1 contract and conformance. None is inferred from simulator CI.
- Issue #411 remains open pending merged-main Product E2E. Issue #413 remains open until this reconciliation and branch lifecycle audit are complete.

### Gateway and branch lifecycle read-back

- Gateway GH-022 qualification remains pinned to Gateway ref `1adf15e1a814099b07c9430b4a83ce0162de8e26` / skill `0.4.0`, App ID `6081322`, installation `189590100`.
- Gateway GH-020 request [#20148](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20148) successfully updated PR #417 from old head `22fafbcd33042218b203615b3a89bcb3d7e13301` to `87c296870e3af50c794d4925c519a83025528d6e`, verified `behind_by=0`, then PR #417 auto-merged.
- Gateway GH-020 request [#20160](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20160) successfully updated docs PR #419 to current main; verified head `d159e2cdc0b6b8a9757f3f8eb2d884be2ff573f7` and `behind_by=0`. Auto Merge is enabled.
- Gateway GH-002 cancellation request [#20150](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20150) accepted cancellation of superseded old-head run #52907433850, but read-back was `cancellation_pending` / `RESULT_UNCONFIRMED`; no terminal cancellation is claimed and no retry is authorized.
- Gateway GH-005 request [#20154](https://github.com/mojtaba-arvin/github-agent-gateway/issues/20154) retired `heads/fix/issue-414-stage-product-backend` at exact SHA `843fd9c74cfa5567a34a294d6eb7787cfe1fd245` against default SHA `740c9ef44b7473f4f0c66a49ba43866f859c6c9a`. Ten changed paths were verified preserved on default; no unique paths were discarded; delete returned HTTP 204 and exact-ref read-after-delete returned HTTP 404. GitHub's delete-ref operation remains non-atomic.
- Current ref inventory: **17 non-default branches** (main excluded). PR #417's source branch and the retired #414 branch are absent. Remaining refs:
  - `docs/issue-413-reconcile-live-integration-and-branch-lifecycle`
  - `feat/issue-248-push-token-client-mainline`
  - `feat/issue-248-push-token-client-mainline-v2`
  - `fix/issue-299-otp-bridge-startup`
  - `fix/issue-299-otp-bridge-startup-v2`
  - `fix/issue-353-xctest-main-actor`
  - `fix/issue-353-xctest-main-actor-v2`
  - `fix/issue-361-resolve-ios-simulator-destination`
  - `fix/issue-361-xcode-valid-simulator-stacked`
  - `fix/issue-361-xcode-valid-simulator-stacked-v2`
  - `fix/issue-369-reuse-verified-python-image`
  - `fix/issue-369-reuse-verified-python-image-v2`
  - `fix/issue-371-bound-simctl-inventory-timeout`
  - `fix/issue-371-bound-simctl-inventory-timeout-v2`
  - `fix/issue-382-extend-voxpipe-image-load-timeout`
  - `fix/issue-397-surface-pending-upload-cleanup`
  - `fix/issue-411-compose-exited-init-health`
- Remaining refs still require exact-SHA/tree/PR/Issue/workflow preflight and per-ref read-after-delete. Preserve useful content; do not edit machine-maintained Issue #334.

---


# Release Readiness Roadmap — Live Reconciliation

## Current live reconciliation — 2026-12-30 (GitHub read-back)

**Protected main:** `4fe3ca486675e69406dd67346ad4d5a5f1ef2a3a`. No public release, AWS staging deployment, live Twilio/PSTN call, physical-device acceptance or legal approval is claimed.

### Current integration and security work

1. **PR #407 is merged** at protected-main commit `4fe3ca486675e69406dd67346ad4d5a5f1ef2a3a`. Its exact-head Release Preflight and post-merge main verification passed. The role-separated security-review contract is active; no human approval is a software-merge prerequisite.
2. **PR #409** is the sole active main-targeted replacement for superseded PR #398. It preserves the complete #398 implementation tree, adds the trusted-event-only image provenance signing fix, and is synchronized with main by non-force two-parent merge commit `6a1e37af7be33f922ee61efd5d440ac68bde65d4`. Pull-request image builds are read-only; OIDC and attestation write permissions exist only in the protected-main attestation job.
3. Supporting PRs #388–#393 are closed as superseded by #409. Older PRs #315/#352/#354/#362/#363/#370/#372/#383 are also closed as superseded; their useful implementation is carried forward or replaced by the newer integration. Their source branches remain until the main merge and Gateway GH-005 audit.
4. PR #398 is closed as superseded by PR #409. PR #409 is now the only active main-targeted PR.

### Exact-head validation and merge order

- PR #407 exact-head Release Preflight passed all required jobs; PR #407 merged at `4fe3ca486675e69406dd67346ad4d5a5f1ef2a3a`, and the post-merge main Release Preflight succeeded.
- PR #409 is synchronized to that protected main by non-force two-parent merge commit `6a1e37af7be33f922ee61efd5d440ac68bde65d4`; Auto Merge is already enabled. The latest implementation head before this roadmap refresh was `3401d4fdb7d7746ad28267d591505fab7f827409`, with Release Preflight #52710626782 and Product E2E #52710626888 queued. This documentation commit creates a newer exact head, so both workflows and the role-separated review must be read back on the final PR metadata head.
- The preceding UI acceptance failure was caused by a 12-second test recording ending during XCTest accessibility-snapshot overhead; #399 now opts into a dedicated 120-second fixture while preserving the other short fixtures. The preceding Product E2E failure was a cold iPhone 16 Simulator LaunchServices migration exceeding the 180-second boot bound; #371 now allows 360 seconds within a strict 60–900 second limit. Neither test assertions nor simulator destination validation were weakened.
- Complete exact-head Release Preflight, Product E2E and the role-separated security review on the final PR #409 head.
- Re-read protected main, verify merged SHAs and close linked implementation issues only after successful main CI.
- Retire every non-default ref through Gateway GH-005 after content preservation or explicit archive/discard disposition; verify each deletion with read-after-delete HTTP 404.

### Gateway capability boundary

Gateway GH-022 request #19549 qualified the target against public Gateway skill `0.4.0` at immutable ref `1adf15e1a814099b07c9430b4a83ce0162de8e26` (App `6081322`, installation `189590100`). Verified target permissions are `contents:write`, `administration:read`, `pull_requests:read`, `issues:read`, `actions:read` and `metadata:read`. This is sufficient for GH-005 branch retirement; it does not grant `pull_requests:write` or `actions:write`, so do not claim GH-020 branch synchronization or GH-001 target workflow dispatch under this installation. PR synchronization was performed through a normal non-force two-parent merge commit with exact-head checks. Use GH-005 for every source-branch deletion.

### Genuine external release evidence

- #18: physical-device Data Protection evidence.
- #2/#3/#20: physical SIM, Bluetooth, call-path and acoustic validation.
- #121–#123/#149–#150: staging/production credentials, provider accounts/billing, alert delivery and secret rotation.
- #48/#127: customer/pilot and carrier/SIM evidence.
- #190: stable immutable Remote Vault v1 contract and conformance.

These items remain production/product-release gates, not blockers to repository-owned implementation or software merge. The API-only push-token client does not claim APNs/FCM delivery, OS notification permission or Phone.app call recording. The local companion remains usable offline without Ghif, accounts, push, telemetry, network access or carrier/SIM capture.

## Historical release execution records

The dated sections below are retained for audit. Their old PR #398 and independent-human-review requirements are superseded by the current PR #409 / PR #407 contract above.

## Current live reconciliation — 2026-12-22

**Protected `main`:** `c51223046e66c0b420d69025f07108e070325a0d`. **Release decision:** no public product release is scheduled; no release tag or external product acceptance is authorized. This section is authoritative; historical execution records below are retained for audit only.

### Mainline and active PRs

- **PR #340 — Gateway commit-identity contract:** merged at `3a7c6ad9d96882c62619c0f1ad7f8c143f500b33`. The target validator exposes the Gateway App to the static allowlist while retaining strict actor-ID, merge-subject, PR-marker and authorization-label checks.
- **PR #342 / Issue #341 — pending-work refresh concurrency:** merged at `c51223046e66c0b420d69025f07108e070325a0d`. Exact-head Release Preflight #50977020818 passed; Issue #341 is closed and its branch is absent. Serialized post-merge refreshes #50979831519, #50979834764 and #50981291977 succeeded. Machine-managed Issue #334 was regenerated at `2026-12-22T05:35:32.618398Z`; it no longer references Issue #341 or branch #322.
- **PR #338 — Xcode cache correctness:** synchronized to protected main by GH-020 request #11950. Verified head `4c0aa4aec7e55bfdc0fa7e8811c659b5967b4158`, base `c51223046e66c0b420d69025f07108e070325a0d`, `behind_by=0`. It remains a draft; exact-head Release Preflight is the next gate. The pre-sync 11-check result is not final evidence.
- **PR #336 — live roadmap reconciliation:** synchronized to protected main by GH-020 request #11951; both roadmap files were refreshed again after the branch update. It is now at the current main base and remains a draft pending exact-head documentation/policy validation.
- **PR #315 — optional Ghif push-token client:** open high-risk parent at head `4b4d3d230bc966164e375d1b299d7fbbfacd1403`, 62 commits ahead and 7 behind main. It includes the CI guardrail and Docker/Simulator diagnostics work from PRs #327/#329, protected and backup-excluded retry WAV storage, partial-copy cleanup, upload-part bounds (16 B–16 MiB, maximum 1,024 parts), regression tests and updated package documentation. It must be synchronized after PRs #338/#336 merge, with conflicts reconciled in `.github/workflows/release-preflight.yml`, `scripts/validate_repo_policy.py`, `scripts/tests/test_validate_repo_policy.py` and the executable roadmap. Then run exact-head Release Preflight and Product E2E. Independent human security review #313 remains a hard merge gate; no auto-merge is enabled.
- **PR #323 / Issue #322 — Bootstrap template adoption:** closed as superseded by PR #333. GH-005 request #11922 deleted the old branch; DELETE returned HTTP 204 and read-after-delete returned HTTP 404. Its seven non-identical path versions were recovered from the closed PR head and compared with current main. They are superseded by the current v0.2.0 Gateway bundle, repository-owned pending-work workflow/script, refreshed v0.2.11 manifest and newer architecture/security documents. No implementation needs to be cherry-picked; the original snapshot remains accessible from PR #323.
- **PR #318 and PR #319 child branches:** retain until their useful changes are safely on protected main through parent PR #315. Do not delete them early.

### Complete current branch inventory

The live branch inventory contains six refs:

| Branch | Current disposition |
|---|---|
| `main` | Protected default branch at `c51223046e66c0b420d69025f07108e070325a0d`. |
| `feat/issue-248-push-token-client-mainline` | Active parent PR #315; pending mainline synchronization, exact-head CI/Product E2E and independent human review. |
| `fix/issue-318-docker-daemon-boundary-diagnostics` | Superseded child; useful changes are in PR #315; retain until parent merges. |
| `ci/issue-319-bound-voxpipe-image-loading` | Superseded child; useful changes are in PR #315; retain until parent merges. |
| `docs/issue-335-refresh-current-delivery-state` | Active documentation PR #336; synchronized to main; exact-head validation pending. |
| `fix/issue-337-xcode-module-cache-invalidation` | Active CI fix PR #338; synchronized to main; exact-head validation pending. |

The merged PR #342 and superseded PR #323 source branches are absent. Issue #334 is a machine-maintained pending-work index, not project backlog.

### Child-branch content preservation audit — 2026-12-22

A read-only Git tree comparison was performed before any cleanup. The old child refs are still required by the parent PR #315 dependency, and their useful work has been transferred, but **the current blobs are not all byte-identical to their replacement trees**:

- `fix/issue-318-docker-daemon-boundary-diagnostics` at `8638b8a0797bcac7f3fd0add0d909532ce621a3f`: its comparison with PR #329's merge tree `16d9b96b0e43679338134e1cdfe73661e93659ac` found three differing branch paths: `.github/workflows/ghif-product-e2e.yml`, `scripts/tests/test_ghif_e2e_log_sanitizer.py`, and `scripts/tests/test_ghif_product_e2e_ci.py`. The current parent PR #315 tree also contains later versions of these and four other changed paths.
- `ci/issue-319-bound-voxpipe-image-loading` at `579bc3c8b5f7b5630295819afe4ee4903f80afcd`: its comparison with PR #327's merge tree `a986fcee8edde495dbafe0e275fe722950bcc163` found one differing branch path: `scripts/tests/test_ghif_product_e2e_ci.py`. The guardrail coverage was split into `scripts/tests/test_ghif_product_e2e_ci_guardrails.py` and reconciled to newer pins; the parent PR #315 tree contains later versions of the old path as well.

These are superseded versions, not evidence that the branch work is missing. However, Gateway GH-005 replacement-PR proof is exact type/mode/blob-SHA equality, not semantic equivalence. After PR #315 reaches protected main, re-read both refs and compare every branch-specific path against the exact replacement tree. Do not claim deletion eligibility from the current parent PR alone. If GH-005 still finds unique blobs, preserve the refs until an explicit disposition is authorized; do not silently use DISCARD or archive them.



### Post-merge main validation and follow-up

- **Current post-PR #342 evidence:** merged main is `c51223046e66c0b420d69025f07108e070325a0d`; exact-head Release Preflight #50977020818 succeeded; serialized refreshes #50979831519, #50979834764 and #50981291977 succeeded; Issue #334's latest observed generation is `2026-12-22T05:35:32.618398Z`. The separate push-triggered main Release Preflight #50979831260 remains queued and is supplemental to the successful PR-head run.


- After PR #340 merged, main `3a7c6ad9d96882c62619c0f1ad7f8c143f500b33` completed Release Preflight run #50971245835 successfully. It was policy-only: the two PR-only identity/message checks and both XCTest suites were correctly skipped, so this is not new simulator-test evidence.
- Post-merge Release Preflight #50966675722 on main `4f165fc29b6153755cf59ae22c045415516036e0` failed only on the iPhone 16 XCTest leg. iPhone 16 Pro and the other nine job/matrix legs passed.
- The iPhone 16 failure is an Xcode 16.4 stale Clang module-cache error: `ptrcheck.h` changed after cached `ptrcheck-276KPV1TTK0XM.pcm` was built, then `DarwinFoundation` could not compile. This is not an XCTest assertion failure. PR #338 adds cache invalidation and a destination/architecture-aware cache key; all 11 checks passed on its pre-sync head, but it must be updated to current main and revalidated.
- Pending-work index refresh run #50966675772, the corrected manual dispatch run #50973894937, and branch-create run #50974223577 all failed before creating job steps or log output. The shared workflow-level `cancel-in-progress: true` group can preempt active refreshes; PR #342 removes that race while retaining the job-level queue. Manual refresh request #11876 was dispatched through Gateway; retry it after PR #342 merges to rebuild Issue #334.

### Gateway qualification and operation status

- The target's immutable Gateway lock/config resolves to public `mojtaba-arvin/github-agent-gateway`, App ID `6081322`, pinned source ref `3a4c433942f0f35d253efb3114a7ec351d3f075b`, Skill version `0.2.0`. Current Gateway runtime SHA is `6685fb10f31a2490f963cc1f6426dec059bc2a13`.
- GH-022 request #11900 completed successfully for target repository write scopes used by lifecycle operations. GH-022 request #11928 completed successfully and verified `actions:write` in addition to the required repository scopes; exact-head workflow dispatch is now authorized.
- GH-006 request #11925 completed successfully and read-back confirmed `allow-automation-commits`. The label is present on PRs #315, #336 and #338; it is a branch-sync authorization label, not permission to bypass commit identity or review gates.
- GH-005 request #11922 completed for superseded branch #322: DELETE returned HTTP 204 and read-after-delete returned HTTP 404. Its seven non-identical path versions were audited post-deletion and found superseded; see the audit comment on closed PR #323. GH-005 request #11852 for the earlier superseded #324 documentation branch also completed successfully.
- GH-020 requests #11950 and #11951 completed successfully. Read-back at synchronization verified PR #338 head `4c0aa4aec7e55bfdc0fa7e8811c659b5967b4158` and PR #336 head `0f733fdef080c580e434acb6ea4cfbab62119339`, both based on current main with `behind_by=0`. Subsequent documentation commits have advanced PR #336 on top of that same main base. Temporary preview cancellations were recovered through the durable queue; the original requests returned terminal `ok`.
- Earlier GH-020 requests #10972/#10973 and #11854/#11855 failed under prior Gateway revisions/policy alignment. PR #340 aligned the target's static actor allowlist with the Gateway App while retaining the PR marker and authorization-label requirements. Do not treat any branch update as complete without its terminal result and exact ref read-back.
- Next: dispatch Release Preflight on the synchronized PR #338 and PR #336 heads; validate and merge PR #338, then PR #336. Only after both merge should PR #315 be synchronized and its overlapping workflow/validator/tests/roadmap changes reconciled. Preserve PR #318/#319 child branches until PR #315 merges.


### Product and external acceptance boundary

The shipped local companion remains an offline import/library/playback/export product. It does not intercept Phone.app audio or establish native SIM/carrier recording. The optional Ghif integration does not make offline use depend on accounts or network access. Physical-device/carrier/accessory evidence, independent legal review, paid-pilot validation, live Twilio/PSTN, AWS staging, signing and marketplace distribution remain separate owner-controlled or external acceptance tracks. Simulator CI and API tests do not satisfy those gates.

**Historical snapshot — 2026-12-22 (before PR #333/#340 reconciliation):** protected main was `2ddcd07968a6da584d52aaf15ac57a2e0de6bc2b` (PR #321 merge commit). The live state above supersedes this snapshot.  
**Release status:** No public release is scheduled. The offline Local Companion software baseline remains separate from the optional Ghif integration lane. Current Product E2E has not passed on the active integration heads. PR #315 still requires an independent human security review under issue #313. Signing, marketplace publication, cloud/Twilio staging, market/carrier acceptance, accessory work and native SIM research remain separate owner-controlled or deferred tracks.

## Historical live reconciliation — 2026-12-21

**Protected main:** `f15836c6b979fbc72270f29d753086ee2b3c006c` (PR #326 merged). **Release decision:** no public release is scheduled; no semantic-version product tag or GitHub Release is authorized by this work.

### Mainline, PRs and exact heads

- **PR #315 — optional Ghif push-token client:** open parent PR, current head `16d9b96b0e43679338134e1cdfe73661e93659ac`, 50 commits ahead and 2 behind protected main. PR #327's 15-test CI guardrail suite and PR #329's Docker/Simulator diagnostics are now included in this parent branch. The prior exact-head Product E2E run #50715268277 failed before Docker setup because the OTP fixture test used `Mock` as a context manager (`AttributeError: __enter__`); both fixture tests now use `MagicMock`. No Release Preflight or Product E2E result exists on the current `16d9b96...` head. Independent security review #313 remains mandatory before merge.
- **PR #318 / PR #329 — Docker/Simulator diagnostics:** PR #318 is closed as superseded. Its unique work was transferred to clean child PR #329 and squash-merged into parent PR #315 at `16d9b96b0e43679338134e1cdfe73661e93659ac`. The parent now includes phased bounded diagnostics, project-scoped Docker collection, ID/path redaction, bounded readiness and XCTest result-bundle metadata. The old `fix/issue-318-docker-daemon-boundary-diagnostics` branch remains until this parent reaches protected main.
- **PR #323 — Bootstrap template update:** open PR at `f7a1cae5c01323b3e7d1f15f563878a0137ea350`, 43 managed paths, 12 commits ahead and 2 behind main. The latest Release Preflight run #50720061088 completed overall `success`, but only `commit-message` ran; the other required contexts were skipped. Gateway update-branch request #10780 was cancelled before Apply because the required authorization label is missing; do not merge on skipped contexts.
- **PR #327:** merged into PR #315's feature branch; its test suite remains in the current parent head `16d9b96b0e43679338134e1cdfe73661e93659ac`. It is not yet on protected main. Its unique test module blob is `2725662eb50005c66c1ff495da198521de131a40`.
- **PR #329:** merged into the parent branch at `16d9b96b0e43679338134e1cdfe73661e93659ac`; its six diagnostic workflow/test paths are now part of PR #315, not protected main.
- **PR #326:** merged into protected main at `f15836c6b979fbc72270f29d753086ee2b3c006c`; exact-head Release Preflight run #50715494706 passed all 11 jobs, including the eight required contexts. Its feature branch was automatically deleted.
- **PR #320:** closed as superseded. The original 15-test suite that was missing from its parent was transferred byte-for-byte to PR #327 and is now on PR #315's branch. Its old `ci/issue-319-bound-voxpipe-image-loading` branch remains until the replacement content reaches main.
- **Roadmap refresh:** this PR is a clean replacement based directly on current protected main; the older PR #324 branch is superseded and will be retained until this replacement merges.

### Product E2E: failure evidence and mitigation

- The previous exact-head run #50715268277 failed in the local GHif OTP fixture test before Docker setup. The failure was a test-double defect, not proof of a Docker daemon or provider outage: `Mock` lacked context-manager magic methods. The parent branch now uses `MagicMock` in both OTP fixture tests.
- The 15-test guardrail suite from closed PR #320 is preserved on the parent branch in `scripts/tests/test_ghif_product_e2e_ci_guardrails.py`. It covers Linux Buildx image creation, provenance and source identity, bounded extraction/image loading, cleanup, Compose overlay behavior and prebuilt-image mode. The stale GHif source/image assertions were updated to the current pinned source and digests.
- The workflow/OTP helper/OTP fixture-test blobs on the old CI branch now match the parent branch byte-for-byte; the old branch's only unique file is the test suite now present in the parent branch.
- No fresh Release Preflight or Product E2E result exists on parent head `a986fcee...`. The parent branch is behind main and includes the PR #326 workflow correction only after a Gateway update from protected main. Prior-head successes and failures are not current-head acceptance evidence.

### Branch lifecycle inventory

The complete paginated branch inventory currently contains seven refs:

| Branch | Current disposition |
|---|---|
| `main` | Protected default branch at `f15836c6...`. |
| `feat/issue-248-push-token-client-mainline` | Active parent PR #315; retain until exact-head review and acceptance. |
| `fix/issue-318-docker-daemon-boundary-diagnostics` | Closed PR #318 branch; its diagnostics are preserved in parent PR #315 via PR #329; delete only after parent reaches main and GH-005 verifies replacement PR #315. |
| `chore/issue-322-template-update-8d648c91cca2` | Active Bootstrap PR #323; 43 managed paths; retain until updated, reviewed and merged. |
| `ci/issue-319-bound-voxpipe-image-loading` | Closed PR #320 branch. Its unique 15-test suite is now preserved on PR #315's branch; delete only after PR #315 reaches main and GH-005 verifies replacement PR #315 plus exact current SHAs. |
| `docs/issue-324-refresh-live-delivery-roadmap` | Superseded documentation branch; retain until this clean replacement roadmap PR merges, then use GH-005 with replacement evidence. |
| `docs/issue-324-refresh-live-delivery-roadmap-20261221` | Active clean replacement PR #328, based directly on current protected main; retain until all eight required checks pass and it merges. |

The temporary `test/issue-319-ghif-e2e-guardrail-regressions` branch was automatically deleted after PR #327 merged. The temporary `fix/issue-318-docker-daemon-boundary-diagnostics-mainline` branch was automatically deleted after PR #329 merged. The PR #326 fix branch was also automatically deleted after merge. The previously discussed obsolete XCResult diagnostic refs are absent from the complete paginated inventory; no deletion is pending for them. Do not delete any retained branch merely because its PR is old or its commit history diverged.

### Gateway qualification and operation status

- Target Gateway instance remains pinned to public `mojtaba-arvin/github-agent-gateway`, App ID `6081322`, ref `8aaf71fd9bdbef1464c23f9057afc19cbfd6e281`, skill `0.1.1-rc.1`.
- GH-020 request #10780 (update PR #323) was cancelled before Apply because the required authorization label was missing; no target mutation was applied. The previous PR #324 update request #10782 was also cancelled when this clean replacement roadmap branch was created.
- GH-022 request #10787 (qualify `actions:write`) was admitted by queue-drain run #50719116113 (`success`); its preview run #50717878619 was cancelled as part of handoff and actual execution run #50719618490 is `queued`.
- GH-022 request #10790 (qualify `actions:write` and `issues:write`) was admitted by queue-drain run #50719625923 (`success`); its preview run #50717942115 was cancelled as part of handoff and actual execution run #50719982959 is `queued`.
- Earlier GH-020 updates for PR #315 (#10541) and PR #318 (#10335) terminated with `COMMIT_IDENTITY_POLICY_REJECTED`: the target policy requires the `allow-automation-commits` PR label for the Gateway App author. That label does not yet exist in the target repository. The GH-022 `issues:write` qualification is needed before the label can be created through GH-006; `actions:write` is needed for exact-head workflow dispatch.
- Gateway queue admission is tracked in Gateway issue #10110. The two GH-022 requests have queue records in `dispatching` state with 40-minute leases; their actual execution runs remain queued with no terminal results. The cancelled preview runs are normal handoff artifacts, not failures. Historical scheduled queue run #50715978829 was cancelled with no jobs; the newer queue-drain runs #50719116113 and #50719625923 completed successfully. Do not duplicate or replay requests while their execution runs are pending.

### Product boundary and deferred work

- The primary iOS product remains the offline local audio import/library/playback/export/share companion. The optional Ghif client is separate; push-token registration does not itself acquire OS tokens, request notification permission, prove push delivery or make offline recording depend on network access.
- The app-owned Twilio Conference is a separate optional VoIP path. It is not capture, merge or recording of an existing native Phone.app/SIM call.
- Native SIM, carrier, Bluetooth/HFP and acoustic/accessory capture remain separate research/physical-device tracks. Simulator CI and API client tests do not establish hardware or carrier support.
- No signed IPA, TestFlight, marketplace submission, live PSTN call, AWS deployment, legal approval or customer acceptance is claimed. No product release tag was created.

### Remaining execution order

1. Restore Gateway queue admission and obtain the minimum `actions:write` and `issues:write` installation permissions; create the explicit `allow-automation-commits` label through GH-006, then update PR #315 and PR #323 from their current bases with exact-head guards.
2. Run Release Preflight and Product E2E on the exact updated parent head. Obtain the independent human security review required by #313; merge PR #315 only after both review and all required checks pass.
3. The diagnostics from PR #329 are already integrated into the parent branch; validate them with the parent's fresh exact-head Release Preflight and Product E2E runs. The old PR #318 branch is cleanup-only after the parent reaches main.
4. Update PR #323 from current main, satisfy commit-identity/review requirements and all eight required contexts before merge.
5. Merge this replacement roadmap PR only after all eight required contexts are present and successful on its exact head.
6. After replacements reach protected main, submit GH-005 deletion requests for the superseded `ci/issue-319-bound-voxpipe-image-loading`, `fix/issue-318-docker-daemon-boundary-diagnostics`, and `docs/issue-324-refresh-live-delivery-roadmap` refs with exact SHA/reference evidence. Keep all active unique-work branches until their content is merged or deliberately rejected.

## Historical snapshots

`main` at `143b05017fb6eed610951c07e0e272f86d411835` after PR #59. The verified 2026-12-01 mainline snapshot below supersedes this historical record.

## Historical live reconciliation — 2026-12-14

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

# Executable Product Roadmap

## Current live reconciliation — 2026-12-28 (GitHub read-back)

**Protected main:** `f16d34c465ead7c9ac9fb5b254b8a72fb44c06a1`. PR #401 merged the API/outbox/worker/provider observability implementation. Post-merge Release Preflight #52311634206 passed all 11 applicable jobs, including both simulator destinations, Swift Core, PostgreSQL 16/17, Terraform, audio analysis and repository policy. This is source/CI evidence only; no AWS staging apply or SNS delivery is claimed.

### Consolidated integration target

PR #398 is the current **single main-targeted full-stack integration/review PR**:

- Head: `401aacb051c911debf8b8222765af9b7d6a27607`
- Base: protected `main` at `92cb8f2394e80b00fde0d23001c6a0a68c76f174`
- Compare: 38 commits ahead, 0 behind; 50 changed files (+6,579 / -311).
- Its commit history contains the replacement implementation commits from PRs #388–#393, pending-upload cleanup #397, the deterministic playback fix from PR #400 / Issue #399, and the bounded/observable Simulator E2E runner.
- Do not merge the intermediate #388–#393 PRs separately while #398 is the consolidated mainline target. After #398 is reviewed and merged, verify their final states and close any now-redundant PRs.

### Supporting implementation PRs

| PR | Branch head | Base | Role |
|---|---|---|---|
| #388 | `006608b817822ab43aaad034d38a3341eb30e79e` | main | Clean push-token/session integration parent; included in #398. |
| #389 | `bd7ffb7198b4a7cbd6bd6b252272dd7bb939a466` | #388 branch | OTP bridge diagnostic child; included in #398. |
| #390 | `5a4505e8f7db428604e770fa2929290c88787649` | #389 branch | XCTest main-actor child; included in #398. |
| #391 | `3bde10461db6bd03452553911b51d74f962e3780` | #390 branch | Xcode-valid simulator destination child; included in #398. |
| #392 | `79de8ed625c996818925ea36951dbeeb14bc5fe0` | #391 branch | Verified VoxPipe image/fault-proxy child; included in #398. |
| #393 | `a73edd6d3adb38feb8d2b0d2bf2bd314d8c3e5e3` | #392 branch | Bounded CoreSimulator inventory/image-load child; included in #398. |
| #398 | `fefdff3ad2861fd29ff5a94d2ac20dec62d0281f` | main | Consolidated full-stack review target; includes all six supporting PR histories plus #397/#399. |
| #396 | `b6cc6ac487000ad88c99cbca678f8635d969a11f` | main | Documentation reconciliation; this PR's own source branch is excluded from the branch table below. |

### Exact-head CI and Product E2E evidence

- **PR #398 Release Preflight #52355525621:** queued on synchronized head `401aacb051c911debf8b8222765af9b7d6a27607`; no final preflight pass is claimed yet.
- **PR #398 Product E2E #52355525686:** in progress on the synchronized head. The previous run #52344982760 was cancelled after remaining in the native Simulator test for more than 45 minutes without a step transition; the replacement runner now performs an explicit post-backend Simulator boot (180s bound), applies a 30-minute xcodebuild process-group timeout, and streams only sanitized logs. No Product E2E pass is claimed yet.
- The previous Product E2E run #52306266344 failed with an OTP bridge HTTP 503. Sanitized diagnostics showed PostgreSQL recovery, MinIO drive I/O failures and Docker Desktop daemon broken-pipe errors while the Simulator was booted throughout the long Docker image/backend startup window. This is an infrastructure-contention signal, not proof of an app-code regression.
- The new #398 head keeps native build/test compilation before Docker startup and boots the selected Simulator explicitly only after backend readiness. The runner now bounds Simulator boot and xcodebuild and streams sanitized diagnostics; this is under exact-head validation, not a claimed pass.
- **PR #388:** Release Preflight #52314469415 has non-Xcode checks passed and Xcode checks queued; Product E2E #52314469437 has image build passed and live iOS E2E queued. These are supporting-branch results, not final consolidated acceptance.
- **PR #401:** merged to main; post-merge Release Preflight #52311634206 is green.
- **PR #396:** previous head passed Release Preflight #52315832031 and branch-name enforcement #52315487989. This documentation refresh changes its head, so rerun its exact-head checks before merge.

### Issue #399 — deterministic playback acceptance

The fix is already in the consolidated #398 branch through PR #400 (commit `dffe38da44d3fe1a732d8e382365ac9ce9b2aedc`). The test waits for the active playback label, pauses immediately, waits for Resume, resumes, waits for Pause, then reads the playing-status label. The separate main-targeted duplicate PR #406 was closed after this was verified; PRs #404/#405 were also closed as superseded. Issue #399 closes only when #398 merges to protected main and the exact-head iPhone 16 XCTest passes.

### Merge and security gate

**Independent human security review #313 is mandatory before merging the consolidated high-risk PR #398.** CODEOWNERS names only @mojtaba-arvin and no different authorized human reviewer is currently recorded. AI self-review, CI, static analysis and an author-authored review are not substitutes. Keep Auto Merge disabled until a different authorized human reviews the exact final #398 diff and records a GitHub review.

PR #396 is documentation-only and can merge after its refreshed exact-head checks pass. Because that merge advances main, synchronize #398 again through Gateway GH-020 and rerun exact-head Release Preflight and Product E2E before the final review/merge decision.

### Gateway operations and branch lifecycle

- Gateway GH-022 verified the target App installation for `contents:write` and `pull_requests:write`.
- Gateway GH-020 request #18749 synchronized PR #398 to prior main `f16d34c465ead7c9ac9fb5b254b8a72fb44c06a1`. After docs PR #396 advanced main, GH-020 request #18809 synchronized PR #398 from `a62ca221310d7ed21f9e5a91f7ba46f6ce7491ce` to current main `92cb8f2394e80b00fde0d23001c6a0a68c76f174`; read-back verified head `401aacb051c911debf8b8222765af9b7d6a27607`, `behind_by=0`. The Gateway App sync commit is allowed by `COMMIT_IDENTITY.md` only while the PR body marker and `allow-automation-commits` label are both present. The label was re-added after CI exposed this requirement and must remain until #398 merges or the sync commit is removed.
- Gateway GH-005 requests #18767, #18768 and #18799 retired the three temporary Issue #399 test branches from closed PRs #404–#406. Each deletion returned HTTP 204 and read-after-delete returned 404; all playback acceptance behavior remains in consolidated PR #398 via PR #400.
- Gateway GH-005 attempted to retire `fix/issue-318-docker-daemon-boundary-diagnostics` using open replacement PR #388, but rejected deletion because unique changed paths were not proven byte-identical on protected main. No branch was deleted. Gateway GH-007 created and read back annotated archive tag `archive/issue-318-docker-daemon-boundary-diagnostics` (tag-object SHA `18fd6ca32271ae3493fbdab79224fd8fece64e67`) pointing to the exact branch commit `8638b8a0797bcac7f3fd0add0d909532ce621a3f`. Keep the source branch until the consolidated implementation reaches main and a fresh GH-005 audit proves the stated preservation condition.

### Live branch inventory — 18 refs (protected main + 17 non-default refs)

The live read-back after documentation PR #396 and three Gateway GH-005 deletions contains 18 refs total: protected `main` plus 17 non-default refs listed below. No temporary Issue #399 test branches remain.

| Branch | Exact head | Disposition |
|---|---|---|
| `ci/issue-319-bound-voxpipe-image-loading` | `579bc3c8b5f7b5630295819afe4ee4903f80afcd` | Historical source; retain until consolidated #398 reaches main, then GH-005 path/blob audit. |
| `feat/issue-248-push-token-client-mainline` | `4b4d3d230bc966164e375d1b299d7fbbfacd1403` | Older parent source; retain until #398 merges and exact GH-005 audit. |
| `feat/issue-248-push-token-client-mainline-v2` | `006608b817822ab43aaad034d38a3341eb30e79e` | Supporting PR #388; included in #398. |
| `fix/issue-299-otp-bridge-startup` | `1cf29af84de5efb3f2ee4f6b467493d05b8766aa` | Historical source; retain until #398 merges. |
| `fix/issue-299-otp-bridge-startup-v2` | `bd7ffb7198b4a7cbd6bd6b252272dd7bb939a466` | Supporting PR #389; included in #398. |
| `fix/issue-318-docker-daemon-boundary-diagnostics` | `8638b8a0797bcac7f3fd0add0d909532ce621a3f` | Retained; GH-005 transfer proof failed. Archive tag exists; do not delete before post-merge audit. |
| `fix/issue-353-xctest-main-actor` | `dc7707efa41a4f02039e4d373a85c9cd8fb7ab1b` | Historical source; retain until #398 merges. |
| `fix/issue-353-xctest-main-actor-v2` | `5a4505e8f7db428604e770fa2929290c88787649` | Supporting PR #390; included in #398. |
| `fix/issue-361-resolve-ios-simulator-destination` | `65922bdf75564836ed24e90071db136dd5709699` | Historical source; retain until #398 merges. |
| `fix/issue-361-xcode-valid-simulator-stacked` | `c2b0e12af0b229f1aed22ed8f3c81cbaf68ff1c6` | Historical source; retain until #398 merges. |
| `fix/issue-361-xcode-valid-simulator-stacked-v2` | `3bde10461db6bd03452553911b51d74f962e3780` | Supporting PR #391; included in #398. |
| `fix/issue-369-reuse-verified-python-image` | `a140587358f1520d03765b25b2aaccbea05079b1` | Historical source; retain until #398 merges. |
| `fix/issue-369-reuse-verified-python-image-v2` | `79de8ed625c996818925ea36951dbeeb14bc5fe0` | Supporting PR #392; included in #398. |
| `fix/issue-371-bound-simctl-inventory-timeout` | `45844b7cace9ccf906877d106d4a3cbcddce4eb2` | Historical source; retain until #398 merges. |
| `fix/issue-371-bound-simctl-inventory-timeout-v2` | `a73edd6d3adb38feb8d2b0d2bf2bd314d8c3e5e3` | Supporting PR #393; included in #398. |
| `fix/issue-382-extend-voxpipe-image-load-timeout` | `35169c8e386aac80d28c8be8c2735aa6a557867f` | Historical source; retain until #398 merges. |
| `fix/issue-397-surface-pending-upload-cleanup` | `401aacb051c911debf8b8222765af9b7d6a27607` | Consolidated main-targeted PR #398; synchronized to current main, exact-head CI running. |
| `main` | `92cb8f2394e80b00fde0d23001c6a0a68c76f174` | Protected default branch. |

After PR #398 merges and linked implementation Issues close against the merged SHA, use Gateway GH-005 for every remaining non-default ref. Require exact type/mode/blob-SHA preservation or an explicitly evidenced discard/archive disposition, and verify read-after-delete HTTP 404. Do not delete historical branches merely because a replacement PR is open.

### Remaining work and genuine external gates

1. **#313:** independent human security review of the complete push-token/session/device-token lifecycle before #398 merges.
2. **#150 and #121–#123:** approved staging account/region/budget, synthetic event execution, SNS subscription and delivery read-back. PR #401 provides source metrics/dashboard/alarm definitions; no AWS deployment or notification delivery is claimed.
3. **#149:** provider credential rotation/revocation evidence in a real staging account.
4. **#18:** physical-device Data Protection evidence; Simulator cannot establish physical-device `.protectionKey` behavior.
5. **#2/#3/#20:** physical SIM, Bluetooth, call-path and acoustic evidence.
6. **#48/#127:** customer/pilot and carrier/SIM evidence.
7. **#190:** independent Remote Vault contract remains draft 1.0.0-draft.7 at upstream main `251a906b65823953a0e695efdd265d0f384ea077`, with no stable GitHub Release. Keep production sync disabled until stable immutable v1 and conformance.

No carrier, provider, commercial, legal, physical-device or production acceptance is inferred from source presence, unit tests, simulator builds or CI success.

### Product boundary

The local companion remains an offline, user-mediated import/library/playback/export product. It does not intercept Phone.app audio or claim native SIM-call recording. The optional push-token client is API-only and does not claim APNs/FCM delivery or OS notification permission. The app-owned VoIP/Conference backend is a separate consent-first pathway and does not establish capture of an existing SIM call.

## Current delivery reconciliation — 2026-12-22

**Protected `main`:** `c51223046e66c0b420d69025f07108e070325a0d`. The [Next execution roadmap](../release/next-execution-roadmap.md) is the authoritative live PR, branch, Gateway and acceptance inventory. Historical snapshots below remain for audit and must not override this current section.

- Bootstrap baseline PR #333 and Gateway identity-policy PR #340 are merged. PR #340's commit is `3a7c6ad9d96882c62619c0f1ad7f8c143f500b33`.
- Pending-work concurrency PR #342 / Issue #341 is merged at `c51223046e66c0b420d69025f07108e070325a0d`. Exact-head Release Preflight #50977020818 passed, Issue #341 is closed and its source branch is deleted. Serialized post-merge refreshes #50979831519, #50979834764 and #50981291977 succeeded; machine-managed Issue #334 was regenerated at `2026-12-22T05:35:32.618398Z` and no longer references Issue #341 or branch #322.
- Xcode cache correctness PR #338 is synchronized to protected main: head `4c0aa4aec7e55bfdc0fa7e8811c659b5967b4158`, base `c51223046e66c0b420d69025f07108e070325a0d`, `behind_by=0`. Gateway GH-020 request #11950 verified the branch update. Exact-head Release Preflight is the next gate; its pre-sync 11-check result is not final evidence.
- Roadmap reconciliation PR #336 is synchronized to protected main by Gateway GH-020 request #11951 (`behind_by=0` at synchronization). The two roadmap documents now record the six-ref inventory and post-merge state; subsequent documentation commits are on top of current main, and exact-head documentation/policy validation remains.
- Optional Ghif push-token integration remains in parent PR #315 at `4b4d3d230bc966164e375d1b299d7fbbfacd1403` (62 commits ahead, 7 behind). It includes protected/backup-excluded retry WAV storage, partial-copy cleanup, upload-part bounds (16 B–16 MiB, maximum 1,024 parts), regression tests and updated package documentation. It still requires mainline synchronization after PRs #338/#336 merge, conflict reconciliation in the workflow/validator/tests/roadmap files, exact-head Release Preflight and Product E2E, and the independent human security review in Issue #313. No auto-merge is authorized for this high-risk PR.
- Bootstrap adoption PR #323 / Issue #322 is superseded by PR #333. GH-005 request #11922 deleted the old branch and verified read-after-delete 404. Its seven non-identical path versions were recovered from the closed PR head and audited against current main: the Gateway bundle is now v0.2.0, pending-work workflow/script are newer repository-owned versions, the manifest uses the refreshed schema/source, and the architecture documents contain newer security/ownership wording. No implementation needs to be cherry-picked; the old commit remains accessible from PR #323 for audit.
- Superseded child branches for PRs #318 and #319 remain until their useful changes are safely on protected main through parent PR #315; do not delete them early.
- Branch preservation audit (2026-12-22): current child refs are `fix/issue-318-docker-daemon-boundary-diagnostics` at `8638b8a0797bcac7f3fd0add0d909532ce621a3f` and `ci/issue-319-bound-voxpipe-image-loading` at `579bc3c8b5f7b5630295819afe4ee4903f80afcd`. Their useful workflow/diagnostic/guardrail behavior is represented in PR #315 through PRs #327/#329, but several old file blobs differ from those replacement trees because pins and tests were subsequently updated/refactored. After #315 merges, require exact per-path GH-005 read-back; do not assume semantic replacement satisfies its blob-equality check or discard/archive the refs without an explicit disposition. See [Next execution roadmap](../release/next-execution-roadmap.md), **Child-branch content preservation audit**.
- The local companion remains an offline, user-mediated import/library/playback/export product. Native SIM/carrier capture, physical-device acceptance, legal approval, signed distribution, live Twilio/PSTN and cloud deployment remain separate external/owner-controlled gates.
- Do not infer hardware, carrier, provider, commercial or legal acceptance from source presence, unit tests, simulator builds or CI success.

## Product boundary and release definition

The product has two distinct modes and they must not be conflated:

1. **Native-call companion:** the user obtains a recording through an OS/carrier/accessory-supported route and explicitly imports it. The app manages, validates, plays, exports and deletes the file. It does not intercept Phone.app audio.
2. **App-owned/provider bridge:** the backend coordinates provider call legs and records a conference after all required participants have received disclosure and affirmatively consented. This does not prove that a carrier can merge an existing SIM call into the bridge.

A release may claim support only for exact device, OS build, region, carrier/plan, SIM/network, accessory and call-topology tuples that pass the acceptance protocol. No universal carrier, device or two-way-capture claim is permitted.

## Current baseline

### Implemented in main (software evidence)

- Swift recording core and cancellation/resource-lifecycle behavior.
- VoiceOver status announcements, accessibility labels/identifiers and Dynamic Type-compatible system text styles; physical accessibility review remains open.
- Low-storage import preflight with a 64 MiB reserve, finite UIKit background-execution lease for user-initiated imports, foreground catalog/staging recovery and explicit complete file protection for production media/catalog files.
- Bundled PrivacyInfo.xcprivacy declaring app-owned UserDefaults (CA92.1) and disk-space access (E174.1); signing and full App Store review remain open.
- SwiftUI companion shell with user-mediated file import, app-private storage, local catalog, playback, seeking, system share/export, opt-in retention and catalog recovery.
- WAV RIFF/chunk boundary checks and bounded AVFoundation decode validation are merged in PR #40; software import validation is complete for the covered formats and fixtures.
- Audio quality analyzer and deterministic WAV fixtures.
- Provider-neutral bridge state machine, consent gate, signed-webhook verification boundary, PostgreSQL persistence, transactional outbox, lease-based dispatcher, reconciliation contract and immutable provider-resource mappings.
- Authenticated tenant-scoped ASGI session create/read/cancel component, PostgreSQL tenant ownership, liveness/readiness endpoints and ordered migration runner.
- Live Twilio REST command adapter for consent calls, Conference participant creation/addition and close; explicit DTMF Gather consent; signed account-bound call-status/Conference/Recording webhooks; separate immutable mappings for consent calls and conference legs; tenant-scoped encrypted address provisioning with audit events; supervised outbox and retention worker entry points. PR #52 adds the code path, but live account acceptance is not claimed. This is an app-owned outbound two-party conference, not proof of native SIM-call merge or Phone.app audio capture.
- Bounded server-side WAV structural validation with digest, format, channel-count, sample-rate, duration and chunk-boundary checks.
- KMS-encrypted S3-compatible WAV object-storage adapter with tenant-derived opaque keys, validation-before-upload and bounded presigned download URLs.
- CI workflows for Swift, iOS Simulator, audio analysis, backend/PostgreSQL and repository policy.

### Implemented foundations and remaining external acceptance

- Production ASGI composition root and signed webhook ingress are implemented. AWS ECS/RDS/S3/KMS/ALB Terraform and a manual OIDC deployment workflow are prepared, but no AWS account, DNS, ACM certificate, secret or cloud environment has been provisioned. Tenant API rate limiting and signed Twilio webhook admission are implemented in main; automated secret rotation and deployed ALB/WAF edge-abuse controls remain open.
- Live Twilio adapter and consent/webhook/media routes are implemented in PR #52; live Twilio account preflight, billing, real outbound-call acceptance, conference callback ordering and account-level dual-channel recording setting remain unverified.
- A standalone supervised outbox worker, cancellation of outstanding consent calls and provider-backed Conference close adapter are implemented; long-running lease renewal and provider-side cancellation reconciliation for every edge case remain open.
- Twilio Conference recording retrieval with RequestedChannels=2, bounded WAV validation, two-channel activity verification, deterministic channel ownership metadata for exactly two expected participants, KMS-backed S3 upload, session verification finalization and retryable Twilio/S3 retention deletion. Rejected/oversized media is retained as a rejection record for provider cleanup; verified media is available only through a tenant-authorized 120-second presigned URL with audit. Channel 1 is the first conference participant; channel 2 is all remaining audio. With exactly two participants this separates the two legs, but it is not biometric speaker identification.
- Physical iPhone/carrier/accessory evidence for two-way intelligible capture.
- Legal review and App Store approval for each launch market.
- Production deployment or end-to-end paid provider call.

## Product validation gate (before production-scale investment)

The detailed evidence, customer-discovery protocol, segment hypotheses, competitor/substitute analysis and go/no-go criteria live in [Product validation](../research/product-validation.md). The executable substitutes are the [remote physical-device test kit](../validation/remote-device-validation-kit.md), [customer discovery and paid-pilot kit](../validation/customer-discovery-kit.md), [Twilio unit-economics baseline](../research/unit-economics.md) and [counsel brief](../legal/counsel-brief.md).

- [x] Complete current-snapshot platform and pathway desk research; keep every unsupported claim classified as a hypothesis.
- [ ] Select one launch jurisdiction and one initial customer segment; do not infer either from repository or account metadata.
- [ ] Complete problem interviews and prototype tests for that segment.
- [ ] Obtain paid-pilot / procurement evidence and conservative unit economics.
- [ ] Complete jurisdiction-specific legal/privacy review of the actual call flow.
- [ ] Pass a lawful physical capture pathway gate before claiming native SIM-call recording.

**Exit gate:** problem, solution, commercial, legal/trust and physical-feasibility gates are independently evidenced. A desk-research report or green CI is not product-market validation.

## Delivery sequence

### M0 — Stabilize the integration baseline

- [x] Merge the import payload hardening; PR #40 is on main and its simulator/core checks passed.
- [x] Resolve the stale stacked import PR; PR #32 was closed after the clean mainline implementation in PR #40.
- [x] Consolidate governance/agent-tooling in PR #42 without reverting CI path filters, permissions, action pins or cache improvements.
- [x] Merge and verify PR #54's all-PR `release-preflight.yml`; all nine matrix-expanded checks passed on the final PR head (Run `44995777499`). The workflow has seven logical jobs; PostgreSQL and XCTest expand to matrices. [ ] Apply and read back the required PR/status-check/linear-history/force-push rules on `protect main`; current Ruleset ID 27591151 contains only `deletion` and `non_fast_forward`.
- [x] Publish the post-PR #52 dependency/workstream map in [Next execution roadmap](../release/next-execution-roadmap.md). [x] Reconcile branch hygiene against the live GitHub inventory after PR #58 merge: only `main` and the superseded PR #55 branch `feat/twilio-live-acceptance-harness-20261122` remain. The PR #53 branch and PR #58 head branch are absent. Delete the remaining stale PR #55 ref; do not act on historical branch names absent from the live inventory.

**Exit gate:** clean mainline; all required checks green; no duplicate stacked PRs; one source of truth for project scope, evidence and release gates.

### M1 — Finish the native-call companion

- [x] User-mediated import and private local storage.
- [x] Local playback, seeking, interruptions/output-route handling and user-initiated export.
- [x] Opt-in retention, backup catalog recovery and fail-closed storage behavior.
- [x] Complete import adversarial cases on the current mainline with PR #40; keep format-specific claims bounded by decoder evidence.
- [x] Add VoiceOver status announcements, accessible status/progress semantics and Dynamic Type-compatible system typography; [ ] complete physical VoiceOver/Switch Control/Dynamic Type review on device.
- [x] Add low-storage preflight, finite UIKit background-execution lease and foreground recovery of interrupted imports/catalog/staging; [ ] execute physical low-storage/process-kill scenarios and verify lease-expiration behavior.
- [x] Apply complete file protection to production media and catalog files and exclude app storage from backups; [ ] verify lock/reboot/first-unlock behavior on a physical device.
- [x] Bundle PrivacyInfo.xcprivacy with the UserDefaults and DiskSpace required-reason declarations; [ ] complete transitive SDK/privacy-label review.
- [ ] Configure Apple Developer Team, distribution signing identity/provisioning and reproducible signed Release archive; credentials are not available in this repository workflow.

### M3 — Backend and provider execution

- [x] Authenticated tenant-scoped ASGI session API and ordered PostgreSQL migrations.
- [x] Transactional initial consent-request outbox commands and durable affirmative/decline evidence.
- [x] Twilio REST adapter for consent calls, conference participant creation/addition, recording-from-start, dual-channel requests and resource reconciliation.
- [x] Signed webhook routes for consent, call status, Conference and Recording callbacks; account-scoped resolver maps consent call SIDs separately from Conference participant SIDs.
- [x] Encrypted address vault provisioning API and metadata-only audit trail.
- [x] Standalone worker entry point; outstanding consent calls are cancelled on decline/cancel and no new consent calls are dialed for terminal sessions.
- [ ] Run a live Twilio account preflight and a controlled, consented test call. No live PSTN call has been made from this session.

### M4 — Media retrieval and retention

- [x] Download completed Twilio Conference recordings with RequestedChannels=2 and verify stereo PCM16 plus audible activity in both channels.
- [x] Restrict the current bridge to exactly two expected participants; persist channel 1/2 ownership mapping, digest, duration and verification outcome.
- [x] Store verified media with KMS encryption and run two-phase Twilio/S3 retention deletion.
- [ ] Verify a live Twilio dual-channel recording, provider-side deletion and S3 deletion in an authorized account.

### M5 — Legal and product trust

- [x] Engineering consent/PII boundaries, address provisioning audit, counsel-ready legal brief and explicit DTMF consent flow.
- [ ] Select launch jurisdiction, obtain counsel approval of the exact disclosure and data flow, complete App Store review and signed distribution.

### M6 — Production foundations

- [x] AWS Terraform for ALB HTTPS, ECS Fargate, private RDS, KMS/S3, Secrets Manager integration, CloudWatch logs/alarm and OIDC deploy role.
- [x] Manual staging deployment workflow runs migrations before service rollout and checks readiness.
- [ ] Bootstrap AWS VPC/subnets, ACM certificate, DNS and Secrets Manager JSON secret; apply Terraform and validate actual cloud deployment. No AWS resources have been created.
- [x] Add durable tenant API and signed Twilio webhook rate limits; [ ] add secret rotation, an ALB/WAF rate-based rule for unauthenticated edge abuse, outbox/dead-letter dashboards, provider error alerts and rollback drills.

**Exit gate:** app builds from a clean checkout; import/play/export/delete/retention survive relaunch and interruption; accessibility and privacy review evidence attached. This mode remains a companion/import app, not a native Phone-call recorder.

### M2 — Prove a real capture pathway

Run the tracks in parallel; do not select a pathway from documentation alone.

- [ ] **Apple native recording:** test availability by OS, physical region and language; test user export/import and artifact integrity. Do not assume Notes private APIs.
- [ ] **Carrier conference merge:** on consenting test SIMs, verify add-call/merge, hold, call waiting, interruption and hang-up behavior for inbound and outbound calls. PR #52's Twilio outbound conference is a separate app-owned call flow and does not establish that the user's existing SIM call can be merged or captured.
- [ ] **External HFP/wired accessory:** identify a specific accessory and signal path; prove both uplink and downlink are present in the saved artifact. Pairing or microphone access alone is not proof.
- [ ] **Acoustic fallback:** measure speakerphone plus independent recorder in controlled noise/distance conditions.
- [ ] For each positive tuple, repeat at least three calls and independently verify local and remote speech; record exact model, iOS build, region, carrier/plan, SIM, network, route, accessory firmware, consent and signal metrics.

**Exit gate:** at least one lawful repeatable pathway has three positive two-way samples on an explicitly named compatibility tuple. Otherwise ship only the companion/import capability and state that recording capture is not supported.

### M3 — Turn the backend foundation into a deployable service

- [x] Implement authenticated tenant-scoped ASGI session create/read/cancel component, PostgreSQL tenant ownership, durable session idempotency and shared tenant API rate limits; [x] add signed Twilio account-scoped webhook admission; [ ] implement production token rotation.
- [ ] Implement canonical public-origin configuration and trusted-proxy handling; reject arbitrary forwarded-host reconstruction.
- [x] Implement bounded signed-webhook ASGI transport that preserves raw body, exact configured public URL and parsed multi-value form parameters before signature-gated decoding; [x] add strict account-bound Twilio consent/Conference/Recording event normalization with opaque resource resolution (PR #51); [ ] mount the routes in the production ASGI app and verify the full provider callback/replay lifecycle.
- [x] Implement AES-GCM encrypted tenant-scoped participant-address vault and opaque-reference resolver; [ ] wire it to a reviewed provider adapter and provision addresses through an audited administrative path.
- [ ] Implement Twilio conference creation/join semantics using the documented TwiML/Participants flow; do not assume a Conference can be directly created through the Conference resource.
- [ ] Implement provider reconciliation for timeout-after-acceptance, duplicate participant labels, concurrent joins, stale resources and account mismatch. Unknown outcomes must defer, never blindly retry.
- [ ] Gate recording start on joined-participant completeness and durable affirmative consent evidence for every participant.
- [ ] Implement recording stop/finalization, callback reconciliation and provider-side deletion.
- [x] Add a graceful polling worker loop and API liveness/readiness endpoints; [ ] wire concrete adapters, enforce provider timeouts below leases, implement lease renewal and service-manager supervision.
- [x] Add ordered migration runner, minimal API Docker image and local PostgreSQL/API staging Compose scaffold with externally injected environment values; [ ] deploy to isolated cloud staging, integrate a managed secret store/rotation, least-privilege provider credentials and verify backup/restore.

**Exit gate:** deterministic mock/contract tests cover the full lifecycle and crash windows; staging preflight confirms provider account configuration; no real call or production credential is used in CI.

### M4 — Media ingestion and verification

- [ ] Fetch completed media server-side using authenticated provider APIs; never trust arbitrary callback URLs.
- [x] Add bounded server-side WAV structural validation (RIFF/chunk lengths, PCM/IEEE-float format, frame alignment, duration, sample rate, channels, size and SHA-256); [ ] integrate media retrieval and full decoder validation for provider output formats.
- [x] Implement KMS-encrypted S3-compatible WAV object-storage adapter with tenant-derived opaque keys, SHA-256 metadata and 60–300 second presigned downloads; [ ] configure real bucket Block Public Access, least-privilege IAM/KMS, versioning/lifecycle and tenant-authorized retrieval.
- [ ] Verify channel semantics and analyze each channel independently (RMS/peak, silence, clipping, gaps, duration and sample rate).
- [ ] Require human or independently validated speech evidence for both directions; channel count or provider metadata alone is insufficient.
- [ ] Persist verification summary and provenance, not raw audio or transcript in logs.
- [ ] Implement provider-side and product-side retention/deletion reconciliation, including failed deletions and retryable tombstones.

**Exit gate:** synthetic integration tests plus consented staging recordings pass the complete media lifecycle; deletion is demonstrably complete across provider and product copies.

### M5 — Security, privacy and market readiness

- [x] Add a threat model covering tenant isolation, token theft, participant address exposure, webhook forgery/replay, consent bypass, SSRF, media leakage, outbox replay and local file protection; [ ] validate controls through independent security testing and close residual deployment risks.
- [x] Complete an engineering privacy/consent data-flow review and record fail-closed consent invariants; [ ] obtain jurisdiction-specific counsel approval of wording and actual capture topology.
- [ ] Complete data-protection impact assessment, lawful basis, data residency, retention defaults, user export/deletion and incident response with the selected market's counsel and privacy owner.
- [x] Add the app privacy manifest for currently used required-reason APIs; [ ] complete App Store privacy-label, permission, background-mode and recording-disclosure review against the final SDK/deployment configuration.
- [ ] Verify emergency-call exclusion and safe failure behavior; never silently record or bypass system disclosure.
- [ ] Run dependency, secret, static-analysis and backup/restore checks.

**Exit gate:** written legal/privacy/security approval for each market and release configuration. Engineering tests cannot substitute for this approval.

### M6 — Staging, production and controlled rollout

- [x] Add a local containerized staging scaffold with PostgreSQL, explicit migration job, API health checks and externally injected configuration; [ ] deploy a remote isolated provider subaccount/test-number staging environment with budget alerts.
- [x] Add ASGI lifecycle/tenant-isolation tests, PostgreSQL tenant/cancellation tests, API-to-PostgreSQL lifecycle integration test, webhook ingress, address-vault and media-storage tests; [ ] run full provider-to-media end-to-end staging scenarios with consenting participants and verify both audio directions/cleanup.
- [ ] Exercise worker crash/restart, webhook replay, provider timeout, database failover, object-store outage and deletion retry.
- [x] Publish a pre-production incident/recovery/rollback runbook and implement basic API liveness/readiness plus redacted worker-cycle logs; [ ] implement dashboards, alerts, SLOs and support diagnostics from real staging telemetry.
- [ ] Release to a small allowlisted compatibility cohort only after all gates pass.
- [ ] Expand support tuple-by-tuple using measured evidence; never infer support for untested carriers/regions/devices.

**Exit gate:** production readiness review, explicit account/usage authorization, tested rollback and a documented supported-configuration list.

## Non-negotiable engineering rules

- No native Phone.app audio interception claim; CallKit is not a native cellular-call capture API.
- No recording before every required participant has affirmatively consented.
- No phone numbers, tokens, signatures, media URLs, recordings or transcripts in outbox payloads or ordinary logs.
- No blind retry of uncertain provider side effects; reconciliation first.
- No provider credentials, paid calls or live numbers in CI. Use mocks and synthetic fixtures.
- No physical-device/carrier/hardware acceptance marked complete without attached, sanitized evidence.
- A workflow passing on a PR head is evidence only for that SHA and test environment.
- A task is Done only when implementation, tests, documentation, security implications and acceptance evidence are complete.

## Immediate next execution batch

1. Run the guarded PR #58 Twilio acceptance harness only after staging account, numbers, consent wording and legal/operator approvals are available; do not claim live acceptance from CI.
2. Complete M4 media retrieval, encrypted tenant object storage, two-sided/channel verification and provider/product deletion reconciliation.
3. Execute M2 physical iPhone/SIM/accessory/acoustic tests and publish the sanitized compatibility matrix; no software-only test can replace these.
4. Complete M5 jurisdiction-specific legal/privacy review, App Store privacy labels and independent security testing.
5. Deploy the local staging scaffold to an isolated remote environment, add real monitoring/alerts/rollback evidence, and configure Apple distribution signing.
6. Delete the one remaining verified stale PR #55 branch ref, then strengthen mainline ruleset enforcement when repository administration permissions are available.


## Verified repository controls (2026-11-19)

The active ruleset `protect main` targets the default branch and contains only `deletion` and `non_fast_forward` rules. It does not require pull requests, reviews or CI status checks. The GitHub integration could read the ruleset but received HTTP 403 for the legacy branch-protection endpoint, so no claim is made about additional legacy settings. No protection settings were changed. If stronger enforcement is desired, add a pull-request requirement and one always-present aggregate CI gate after its path-filtered job semantics are verified; do not require a workflow that is intentionally skipped for unrelated changes.

PR #45 (`fix/backend-consent-preflight`) was reviewed and squash-merged as `7bdfb89e53da159d7be8e0b45634202eda2d03c7` after Backend/PostgreSQL, Swift Core, repository policy, audio-analyzer and re-run iOS Simulator checks all passed on its exact head. It establishes durable pre-join consent and recording-from-start command semantics; it is not a live Twilio adapter or physical carrier proof. Superseded PRs #1, #9, #28 and #32 are closed after their useful changes were integrated. Issues #8 and #22 are now closed as duplicate/completed; #5 is narrowed to app-owned VoIP only; #20 is narrowed to physical-device evidence. The old branches `chore/agent-git-engineering-governance`, `chore/agent-rd-skills-and-templates`, `docs/recording-pathways-research`, `feat/ios-recording-retention-catalog-recovery` and `fix/ios-import-full-decode-validation` are superseded by merged work and should be deleted. The GitHub connector available for this run does not expose a delete-ref operation.

## Verified execution snapshot — 2026-11-30 (after PR #154)

**Current main:** cfbe479af2010a6f53783242a6aec3729bceac60.

- PR #153 (Issue #150 application telemetry, outbox health gauges, dashboard/alarms and operational documentation) is merged at `7da99c6d34ec101058d06d50daccdb11b23845f9`. Its exact head `c19da56bae748279b26e3de631f09ff268627012` passed the Release Preflight and backend staging image/HTTP lifecycle checks. Issue #150 remains open for actual staging deployment, approved alert routing and synthetic alert-delivery verification after #122/#123.
- PR #154 (Issue #149 credential rotation) is merged at `cfbe479af2010a6f53783242a6aec3729bceac60`. Its exact head `9e899faacbba5d2f4ab307958865f8996d646a7f` passed all 13 reported checks, including the eight Release Preflight identities and backend staging lifecycle checks. Issue #149 remains open for authorized credential cutover, task rollout, old-key revocation and rollback evidence in staging.
- PR #162 is the isolated Issue #121 harness-hardening change, reapplied on current main so strict required-check freshness is satisfied. It restricts the API origin to the exact approved staging host and constrains authenticated media redirects to S3. No live Twilio call or secret was used; Issue #121 remains open for the authorized live staging acceptance.
- The two physical accessory research plans are already present on main: `docs/research/bluetooth-hfp-accessory-prototype.md` (#3) and `docs/validation/non-hfp-accessory-validation-plan.md` (#20). They are plans, not hardware acceptance.
- Open execution issues: #2, #3, #18, #20, #48, #121, #122, #123, #127, #137, #149 and #150. Current independent software/research waves and external dependencies are listed in the release roadmap below.
- Ruleset #27591151 is active on `refs/heads/main`, with no bypass actors, required PRs, review-thread resolution, linear history, deletion/non-fast-forward restrictions, and all eight canonical Release Preflight checks. Strict up-to-date status checks are enabled; branches must be based on current main before merge.
- Physical iPhone/SIM/accessory capture, live Twilio staging, AWS apply/rollback, customer validation, jurisdiction-specific legal approval and App Store/distribution acceptance remain external gates. No such acceptance is inferred from CI.

**Product boundary:** the provider path is an app-owned outbound two-party Conference; it does not capture or merge an existing native Phone.app/SIM call. The companion/import mode remains separate.


## Verified execution snapshot — 2026-12-01 (after PR #177)

**Current main:** `9421bd46352293e65d03c3f488ebbeb31e8e0ae7`.

- PR #177 merged to main at the SHA above. It pins the live Twilio acceptance harness to the exact approved staging origin and constrains its media retrieval path. Release Preflight, repository policy, commit identity and backend staging integration passed on the exact PR head. No live Twilio call, secret use or paid provider operation occurred.
- PR #179 is the current-main refresh of product-validation evidence. Its documentation keeps customer, commercial, physical-device, legal, marketplace and live-provider acceptance gates open. Its Release Preflight is still running; no merge is claimed.
- PR #180 is this current-main reconciliation of both roadmaps. It records the current issue/PR inventory, merged work and external acceptance boundaries. Its Release Preflight is still running; Issue #137 remains open until this PR merges.
- PR #181 is the current-main reapplication of the Issue #123 daily staging test-window budget guardrail. Its Release Preflight is still running. Budget amounts and notification recipients remain unset pending explicit account-owner approval; no AWS resources have been provisioned.
- PRs #175, #176 and #178 were closed as superseded after their scoped changes were reapplied on current main in PRs #180, #181 and #179 respectively. Their original refs are retained unchanged for provenance.
- PR #153 (Issue #150 application outbox/provider observability) and PR #154 (Issue #149 credential rotation) remain merged. Issues #150 and #149 stay open for staging deployment, alert-delivery verification, authorized credential cutover, old-key revocation and rollback evidence.
- PR #169 supplies the signed iPhone artifact workflow; Issue #168 remains open for owner-supplied signing assets and physical-iPhone installation/smoke evidence. PR #173 supplies the unsigned iPhoneOS marketplace archive workflow; Issue #170 remains open for SibApp Export compatibility, confirmed Sibche requirements and real marketplace/device acceptance.
- Open issues: #2, #3, #18, #20, #48, #121, #122, #123, #127, #137, #149, #150, #168 and #170.
- Dependencies: #2 requires positive physical SIM topology evidence from #18; #127 depends on #48 selecting the launch market/segment and lawful research basis; #121 depends on approved cost controls (#123), isolated staging (#122), counsel-approved disclosure and authorized participants. Issues #3 and #20 are separate physical accessory tracks.
- Active current-main PR branches: `docs/issue-48-refresh-20261201-product-evidence-mainline`, `docs/issue-137-reconcile-20261201-current-mainline` and `build/issue-123-daily-test-window-budget-rebase-20261201`. The #177 staging-origin branch was removed automatically after merge. Older #121/#123/#137/#149/#150 refs remain retained until their unique content and references are classified; do not delete or rewrite them merely to clean the inventory.
- Product boundary: the iOS app imports and manages audio files; the Twilio Conference service is a separate app-owned call flow. Neither establishes native Phone.app/SIM call-audio capture. Simulator CI does not establish physical-device, carrier, accessory, legal, customer, AWS deployment, live-provider or marketplace acceptance.

**Execution order:** complete the exact-head required checks and merge PRs #179, #180 and #181 independently as they pass. Then pursue owner-approved #123 and #122 staging prerequisites before #121 live acceptance. Keep physical capture and customer-validation tracks independent and evidence-gated.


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

## Verified execution snapshot — 2026-12-12 (branch-lifecycle adoption)

**Main at snapshot:** `742d4e2144506ab09f159f9bb6820e420fd29c02`. This snapshot supersedes older branch and issue counts above; older sections remain historical evidence.

- The Bootstrap `branch-lifecycle` skill and playbook are installed and cataloged. PRs #263 and #264 are merged; issue #254 is closed. Its read-only task-v1 inspect smoke passed against exact install SHA `90a90f5c1e951bc5604c878077fd4ddb9fb59586` (run #48946086800), with `contents:read` only and a clean working tree.
- Complete branch and PR inventories after PR #264 show only protected `main`, no open PRs, and no orphan or unassociated branch.
- **#247 Ghif build:** isolated branded-build scaffolding is merged. Production identifiers, entitlements and real brand assets remain Ghif-owned inputs; keep the issue open and do not fabricate them.
- **#248 Ghif adapters:** blocked on Ghif #174 mobile session/device API and #175 event-ingestion contract. No speculative routes or telemetry schema should be added.
- **#190 Remote Vault:** remains optional and deferred while the independent contract is `1.0.0-draft.7`; no stable v1 release/tag exists.
- **#200 local companion:** remains open/deferred. The offline local audio-file workflow is the product boundary; native Phone.app/SIM call-audio capture is not implemented or claimed. No READY local-app software slice is currently identified.
- **Distribution and service operations:** #170 unsigned archive is complete; #168/#218/#219 remain `not_planned`. Twilio/AWS tracks #121/#122/#123/#127/#149/#150 and native SIM/accessory research #2/#3/#18/#20 remain separately owner-gated or deferred. CI does not establish signing, physical-device, carrier, legal, marketplace, live-provider or deployment acceptance.

**Execution rule:** do not create release tags, sign/distribute an IPA, invent Ghif production values or API contracts, perform live provider calls, or apply paid infrastructure without explicit owner authorization and the corresponding acceptance evidence.


## Verified execution snapshot — 2026-12-12 (after PR #266)

**Current protected main:** `2de39330c91aa7ba225b93e104a60670d18db30c`.

- PR #260 merged the isolated Ghif build configuration at `ac74c519c01db68a57eed1e53652ef5022778310`. Its exact head `bbf21ca26c01ac57f6e7d77f9360f5853f4539a9` passed the complete Release Preflight (run #48835878055): commit identity, commit message, change classification, PostgreSQL 16/17, audio analyzer, Terraform, Swift core, both iPhone simulator XCTest jobs and repository policy. The separate unsigned archive and signing-verifier fixture workflows also passed (#48835878083 and #48835877999). The post-merge mainline Release Preflight passed on the merge SHA (run #48943794092).
- PR #266 merged at the current main SHA and links the iOS build guide to Ghif's canonical `ghif.brand-profile/v1` profile and JSON Schema. Ghif remains the source of truth for approved display name, platform identifiers, palette and asset digests; iOS validates/packages platform-specific values.
- The latest main push run #48968683016 completed successfully. It was correctly classified as documentation-only: simulator, Swift, backend and Terraform suites were skipped, so it is not a new product-test pass. The latest full implementation evidence remains PR #260's exact-head run and its post-merge mainline run.
- Branch Lifecycle was re-run against live GitHub state. Before this documentation task, the complete inventory contained only protected `main` and no open PRs. The current complete inventory contains `main` plus this PR #267 branch; the exact head ref resolves to the same SHA recorded by the PR, and the pinned reconciler returns `MATCHED`. There are no orphan or unassociated refs. This roadmap refresh is the only active non-main work; historical closed PRs remain as audit records and superseded attempts are not replayed over their merged replacements.
- **#247:** reusable Ghif build scaffolding and canonical profile/schema links are merged. Production bundle ID, App Group/Keychain/background-session identifiers, URL scheme/entitlements, approved palette and real icon/logo assets remain Ghif-owned inputs. Keep the issue blocked on those exact inputs; do not substitute test fixtures.
- **#248:** remains blocked on Ghif #174 (stable mobile session/device contract) and #175 (product-event ingestion schema). No routes, payloads or KPI semantics may be invented.
- **#190:** remains deferred until the independent Remote Vault contract publishes stable immutable v1 and exact-version conformance.
- **Local companion:** no new READY, repository-owned implementation slice is identified. Keep #200 deferred; do not add speculative features to create activity. Native Phone.app/SIM call-audio capture, physical-device acceptance, signing, marketplace acceptance and live provider acceptance remain unclaimed.

No protected branch was rewritten, no required check was bypassed, and no release tag or external acceptance was inferred from CI.


## Live execution reconciliation — 2026-12-13 (three independent product tracks)

**Source snapshot:** `bbd875b9b774aad4b87ca7a499cb01b2fb6cf3e0` on protected `main`; see [December product direction](../PRODUCT_DIRECTION_2026-12.md) and [release readiness roadmap](../release/next-execution-roadmap.md) for the corresponding release/distribution disposition.

### Local Companion — primary software product

- Mainline implementation covers user-mediated import, private catalog/library, playback/seeking, export/share, delete, opt-in retention and recovery, with validation, privacy, accessibility and interruption/storage hardening.
- No new READY repository-owned implementation slice was identified in the current #200 sweep. Do not invent feature work to keep the roadmap active.
- Signed IPA, TestFlight, publisher GUI export and physical-device installation are separate owner-operated distribution activities, not hidden prerequisites for local software work.

### App-owned VoIP/Conference — optional service

- The app-owned two-party consent-first Conference path is independent of Native Phone/SIM capture and independent of the offline companion.
- Software foundations and deterministic CI do not establish live Twilio account acceptance, deployed AWS staging, actual alert delivery, credential rotation/revocation or provider-side media deletion.
- Keep #121/#122/#123/#149/#150 separately deferred/owner-gated. Sequence budget and notification approval (#123) before staging apply (#122), and only then authorized live account acceptance (#121). Do not incur spend or place paid calls without explicit owner approval, legal disclosure approval and authorized test participants.

### Native SIM-call and accessory research — evidence only

- #18's merged PR #268 documents public iOS call handoff and platform capture boundaries; it does not prove carrier merge.
- #3's merged PR #269 documents an HFP ESP32/ESP-IDF prototype candidate; physical board/iPhone tests remain open.
- #20's merged PR #271 ranks USB Audio Class and acoustic speakerphone candidates; physical signal-path tests remain open.
- #2 is downstream of #18. #48 owns market/customer/legal go/no-go. #127 is downstream of #48's selected market and lawful test basis. Do not claim a native SIM pathway until the exact physical compatibility tuple passes repeated two-way audio acceptance.

### Other optional lanes

- #190 Remote Vault remains optional until stable immutable contract v1 and exact conformance.
- #247/#248 remain optional Ghif lanes gated by Ghif-owned production identity/assets and stable upstream API/event contracts.
- No branch or issue count target overrides preserving unique work, issue-linked branches and exact-head CI.

**Execution stop rule:** continue only with a specific READY repository-owned task. Keep the three product tracks independent; do not use physical-device, signing, marketplace, live-provider or owner-account prerequisites to block unrelated local-companion software work.


### Execution checkpoint — 2026-12-13

- Branch inventory and open-PR inventory were paginated to completion and reconciled with direct ref lookups. The superseded non-HFP research branch was deleted only after its changed path was proven identical to main; no unique tree content was discarded. PR #270 remains the historical supersession record, and issue #200 holds the exact Gateway result and non-atomic delete limitation.
- PR #273 is the sole active product implementation PR. Gateway GH-020 synchronized it to latest main without rewriting history (`behind_by=0`, `mergeable=true`). Current head `dbd1b00c95e48b450c7d508dbd23588ba3b0193f` targets main `fdfe6a48e8d62f778a16f3451d132bf4eab4a6bf`; exact-head Release Preflight [#49126733711](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49126733711) passed all 11 jobs. The PR has no submitted review. `.github/CODEOWNERS` assigns only `@mojtaba-arvin`, who authored the PR, so independent human security approval remains outstanding and must not be replaced by automated self-review.
- #247 now has a reusable pinned profile/archive build path with strict profile, URL, ZIP, PNG and workspace validation. The code does not supply production Ghif identity or assets. Remaining owner inputs are the registered bundle ID, App Group/Keychain/background-session namespaces, relevant URL/APNs entitlements, real icon/logo archive and digest, approved colors, and approved API base URL/client ID. Signing and distribution remain separate owner actions.
- PR #273 is high-risk build-input/supply-chain code and must remain unmerged until an independent human security review is recorded. Do not treat automated self-review or a passing simulator matrix as that approval.
- #248 remains blocked on Ghif's stable OTP/session/device and product-event contracts (#174/#175); do not invent endpoints or event schemas. #190 remains deferred on Remote Vault stable immutable v1. #3/#20 remain deferred on repeatable physical-device two-way audio evidence.


## Live execution checkpoint — 2026-12-14 (issue #279)

The authoritative current product-state addendum is [docs/PRODUCT_DIRECTION_2026-12.md](../PRODUCT_DIRECTION_2026-12.md), section **Live execution reconciliation — 2026-12-14**. This checkpoint supersedes earlier statements that PR #273 remained the sole active implementation PR: PR #273 merged at `5f559d87d65b92d36023b5447a59c031c1323141`, PR #276 merged at `97c8ac000fbe4405670837a3a020435264a2882c`, and the verified pre-task live inventory on `main` `cad9629828ddd1348f34b365bff741360d96a86d` had one branch (`main`) and zero open PRs.

The latest mainline implementation includes the pinned Ghif profile consumer, bounded opt-in telemetry queue, and OTP/session/device client. These do not remove upstream contract dependencies: Ghif #174/#175 remain open; #247 still needs real Ghif-owned production identity/assets; #190 remains deferred on stable Remote Vault v1. The local offline companion, app-owned VoIP, and native SIM/accessory research remain separate product tracks.

Release Preflight #49146420372 on the exact current main SHA is **incomplete**, not green: iPhone 16 XCTest passed, iPhone 16 Pro XCTest was cancelled, and the remaining relevant jobs passed or were correctly skipped for unrelated paths. Re-run the complete matrix on the exact candidate SHA before declaring the full gate passed. No external acceptance or release is implied.


### Mobile auth and telemetry contract reconciliation — 2026-12-14

Ghif's auth/device API is now stable `1.0.0`, published by Ghif PR #291 at immutable commit `bd7773158754db477eca896da1f47b0eb8ffbf02`. The iOS `GhifMobileClient` package pin update records this exact API version; Android's shared fixture/version pin update is pending in Android PR #294. The auth/device adapters are merged in iOS PR #278 and Android PR #264, with Android shared-fixture conformance in PR #271. These integrations remain optional and do not make the offline companion depend on Ghif.

The Ghif telemetry backend publishes `docs/contracts/MOBILE_TELEMETRY_V1.yaml` and `MOBILE_TELEMETRY_EVENT_V1.schema.json` at draft `1.0.0-draft.1`; `POST /v1/telemetry/events` and operator-only KPI reporting are implemented, with bounded batches, server-derived account/device identity, idempotency, privacy allowlists, retention/deletion and analytics-outage isolation. Android's bounded queue/authenticated batch sender is merged in Android PR #289. iOS's authenticated batch sender is merged in iOS PR #281 at `9cb6af22b34002cda1fe245a0fb352130be727cc`; exact-head Release Preflight #49256102581 passed both iPhone 16 and iPhone 16 Pro simulator jobs after the cancelled Pro job was rerun.

Both senders remain manual/opt-in, account-bound and isolated from recording/import. iOS PR #284 is reviewing optional app-lifecycle sync wiring and must preserve explicit opt-in and offline recording. Stable telemetry promotion remains Draft in Ghif PR #273 / issue #175; store-install attribution and APNs/FCM delivery remain unsupported until authoritative sources and a stable contract exist. Do not claim production telemetry activation or stable telemetry conformance.


## Live execution reconciliation — 2026-12-14 after PR #281

**Verified main baseline:** `9cb6af22b34002cda1fe245a0fb352130be727cc`. PR [#281](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/281), `feat(telemetry): add authenticated iOS batch sender`, merged into protected `main` at this SHA. Its exact-head Release Preflight [#49256102581](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49256102581) completed successfully with all 11 jobs, including both iPhone 16 and iPhone 16 Pro XCTest matrix jobs. The post-merge push workflow [#49266178248](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49266178248) was queued at the time of this reconciliation; its result must be checked independently.

### Delivered by PR #281

- Authenticated `POST /v1/telemetry/events` against the pinned Ghif mobile telemetry draft.
- Strict receipt validation: accepted/duplicate counts and dispositions must agree, event IDs must be unique, and every submitted event must be acknowledged exactly once before queue acknowledgement.
- An explicit one-batch `GhifTelemetrySyncCoordinator`; events remain queued on authentication/client failures, rate limits and transient failures receive bounded retry behavior.
- Deterministic tests cover authenticated request shape, privacy-safe payload, mismatched receipt rejection, queue acknowledgement and 429 retry retention.
- Sender remains opt-in and is not started from recording/import flows. It targets Ghif `1.0.0-draft.1`, not a stable production contract.

### Remaining Ghif integration work

- Ghif #174 auth/device API is stable `1.0.0`; iOS PR #278 implements the adapter and this package pins immutable source commit `bd7773158754db477eca896da1f47b0eb8ffbf02`. Android PR #294 updates the shared fixture/version pin. Keep both adapters optional until the owner approves product activation and a qualified API deployment passes conformance.
- Ghif #175 telemetry remains draft `1.0.0-draft.1`. Android PR #289 and iOS PR #281 provide bounded authenticated senders; both remain manual/opt-in and isolated from recording/import. iOS PR #284 is the remaining app-lifecycle wiring review; it must bind only the authenticated account, flush at most one bounded batch, preserve logout/account-switch/disabled-consent behavior, and never start from recording or import.
- Stable telemetry promotion remains Draft in Ghif PR #273. Advance client telemetry pins only after that contract is stable and exact-version consumer conformance is accepted.
- APNs registration remains separately gated on a documented backend contract. Remote Vault remains independent and deferred on stable immutable v1.
- #247 still needs Ghif-owned production identifiers, entitlements/namespaces and real brand assets. Do not invent owner-owned values.

### Branch-lifecycle result

At the 2026-12-14 reconciliation, protected `main` is `48f03e1b194e154e982be0aaf14fa8bfcedb7575`. PR #281's head was removed after merge by repository branch auto-deletion. The live non-main refs are the active PR #284 head and this issue-linked documentation branch; neither is an orphan. No unique work was discarded. After this documentation PR merges, its head should auto-delete. Historical closed PRs remain audit records, not candidate branches.

### Product and acceptance boundaries

The offline Local Companion remains independent of Ghif, Remote Vault, AWS, Twilio and network access. Native SIM/accessory claims still require exact physical-device evidence; app-owned VoIP remains distinct from native SIM capture. No physical-device acceptance, signed IPA, TestFlight, marketplace approval, live provider call, paid deployment or public product release is implied by the merged software or CI.
### Product boundary

The push-token client is optional and API-only; it does not claim APNs/FCM delivery or OS notification permission. Account deletion receipts are intentionally not implemented by this client; logout revokes the current session and device-token registrations only. The local companion remains usable without Ghif, accounts, push, telemetry, network access or carrier/SIM recording. No Phone.app audio interception or native SIM-call audio capture is claimed. Simulator success is not physical-device Data Protection proof.

## Current delivery reconciliation — 2026-12-22

**Protected `main`:** `c51223046e66c0b420d69025f07108e070325a0d`. The [Next execution roadmap](../release/next-execution-roadmap.md) is the authoritative live PR, branch, Gateway and acceptance inventory. Historical snapshots below remain for audit and must not override this current section.

- Bootstrap baseline PR #333 and Gateway identity-policy PR #340 are merged. PR #340's commit is `3a7c6ad9d96882c62619c0f1ad7f8c143f500b33`.
- Pending-work concurrency PR #342 / Issue #341 is merged at `c51223046e66c0b420d69025f07108e070325a0d`. Exact-head Release Preflight #50977020818 passed, Issue #341 is closed and its source branch is deleted. Serialized post-merge refreshes #50979831519, #50979834764 and #50981291977 succeeded; machine-managed Issue #334 was regenerated at `2026-12-22T05:35:32.618398Z` and no longer references Issue #341 or branch #322.
- Xcode cache correctness PR #338 is synchronized to protected main: head `4c0aa4aec7e55bfdc0fa7e8811c659b5967b4158`, base `c51223046e66c0b420d69025f07108e070325a0d`, `behind_by=0`. Gateway GH-020 request #11950 verified the branch update. Exact-head Release Preflight is the next gate; its pre-sync 11-check result is not final evidence.
- Roadmap reconciliation PR #336 is synchronized to protected main by Gateway GH-020 request #11951 (`behind_by=0` at synchronization). The two roadmap documents now record the six-ref inventory and post-merge state; subsequent documentation commits are on top of current main, and exact-head documentation/policy validation remains.
- Optional Ghif push-token integration remains in parent PR #315 at `4b4d3d230bc966164e375d1b299d7fbbfacd1403` (62 commits ahead, 7 behind). It includes protected/backup-excluded retry WAV storage, partial-copy cleanup, upload-part bounds (16 B–16 MiB, maximum 1,024 parts), regression tests and updated package documentation. It still requires mainline synchronization after PRs #338/#336 merge, conflict reconciliation in the workflow/validator/tests/roadmap files, exact-head Release Preflight and Product E2E, and the independent human security review in Issue #313. No auto-merge is authorized for this high-risk PR.
- Bootstrap adoption PR #323 / Issue #322 is superseded by PR #333. GH-005 request #11922 deleted the old branch and verified read-after-delete 404. Its seven non-identical path versions were recovered from the closed PR head and audited against current main: the Gateway bundle is now v0.2.0, pending-work workflow/script are newer repository-owned versions, the manifest uses the refreshed schema/source, and the architecture documents contain newer security/ownership wording. No implementation needs to be cherry-picked; the old commit remains accessible from PR #323 for audit.
- Superseded child branches for PRs #318 and #319 remain until their useful changes are safely on protected main through parent PR #315; do not delete them early.
- Branch preservation audit (2026-12-22): current child refs are `fix/issue-318-docker-daemon-boundary-diagnostics` at `8638b8a0797bcac7f3fd0add0d909532ce621a3f` and `ci/issue-319-bound-voxpipe-image-loading` at `579bc3c8b5f7b5630295819afe4ee4903f80afcd`. Their useful workflow/diagnostic/guardrail behavior is represented in PR #315 through PRs #327/#329, but several old file blobs differ from those replacement trees because pins and tests were subsequently updated/refactored. After #315 merges, require exact per-path GH-005 read-back; do not assume semantic replacement satisfies its blob-equality check or discard/archive the refs without an explicit disposition. See [Next execution roadmap](../release/next-execution-roadmap.md), **Child-branch content preservation audit**.
- The local companion remains an offline, user-mediated import/library/playback/export product. Native SIM/carrier capture, physical-device acceptance, legal approval, signed distribution, live Twilio/PSTN and cloud deployment remain separate external/owner-controlled gates.
- Do not infer hardware, carrier, provider, commercial or legal acceptance from source presence, unit tests, simulator builds or CI success.

## Product boundary and release definition

The product has two distinct modes and they must not be conflated:

1. **Native-call companion:** the user obtains a recording through an OS/carrier/accessory-supported route and explicitly imports it. The app manages, validates, plays, exports and deletes the file. It does not intercept Phone.app audio.
2. **App-owned/provider bridge:** the backend coordinates provider call legs and records a conference after all required participants have received disclosure and affirmatively consented. This does not prove that a carrier can merge an existing SIM call into the bridge.

A release may claim support only for exact device, OS build, region, carrier/plan, SIM/network, accessory and call-topology tuples that pass the acceptance protocol. No universal carrier, device or two-way-capture claim is permitted.

## Current baseline

### Implemented in main (software evidence)

- Swift recording core and cancellation/resource-lifecycle behavior.
- VoiceOver status announcements, accessibility labels/identifiers and Dynamic Type-compatible system text styles; physical accessibility review remains open.
- Low-storage import preflight with a 64 MiB reserve, finite UIKit background-execution lease for user-initiated imports, foreground catalog/staging recovery and explicit complete file protection for production media/catalog files.
- Bundled PrivacyInfo.xcprivacy declaring app-owned UserDefaults (CA92.1) and disk-space access (E174.1); signing and full App Store review remain open.
- SwiftUI companion shell with user-mediated file import, app-private storage, local catalog, playback, seeking, system share/export, opt-in retention and catalog recovery.
- WAV RIFF/chunk boundary checks and bounded AVFoundation decode validation are merged in PR #40; software import validation is complete for the covered formats and fixtures.
- Audio quality analyzer and deterministic WAV fixtures.
- Provider-neutral bridge state machine, consent gate, signed-webhook verification boundary, PostgreSQL persistence, transactional outbox, lease-based dispatcher, reconciliation contract and immutable provider-resource mappings.
- Authenticated tenant-scoped ASGI session create/read/cancel component, PostgreSQL tenant ownership, liveness/readiness endpoints and ordered migration runner.
- Live Twilio REST command adapter for consent calls, Conference participant creation/addition and close; explicit DTMF Gather consent; signed account-bound call-status/Conference/Recording webhooks; separate immutable mappings for consent calls and conference legs; tenant-scoped encrypted address provisioning with audit events; supervised outbox and retention worker entry points. PR #52 adds the code path, but live account acceptance is not claimed. This is an app-owned outbound two-party conference, not proof of native SIM-call merge or Phone.app audio capture.
- Bounded server-side WAV structural validation with digest, format, channel-count, sample-rate, duration and chunk-boundary checks.
- KMS-encrypted S3-compatible WAV object-storage adapter with tenant-derived opaque keys, validation-before-upload and bounded presigned download URLs.
- CI workflows for Swift, iOS Simulator, audio analysis, backend/PostgreSQL and repository policy.

### Implemented foundations and remaining external acceptance

- Production ASGI composition root and signed webhook ingress are implemented. AWS ECS/RDS/S3/KMS/ALB Terraform and a manual OIDC deployment workflow are prepared, but no AWS account, DNS, ACM certificate, secret or cloud environment has been provisioned. Tenant API rate limiting and signed Twilio webhook admission are implemented in main; automated secret rotation and deployed ALB/WAF edge-abuse controls remain open.
- Live Twilio adapter and consent/webhook/media routes are implemented in PR #52; live Twilio account preflight, billing, real outbound-call acceptance, conference callback ordering and account-level dual-channel recording setting remain unverified.
- A standalone supervised outbox worker, cancellation of outstanding consent calls and provider-backed Conference close adapter are implemented; long-running lease renewal and provider-side cancellation reconciliation for every edge case remain open.
- Twilio Conference recording retrieval with RequestedChannels=2, bounded WAV validation, two-channel activity verification, deterministic channel ownership metadata for exactly two expected participants, KMS-backed S3 upload, session verification finalization and retryable Twilio/S3 retention deletion. Rejected/oversized media is retained as a rejection record for provider cleanup; verified media is available only through a tenant-authorized 120-second presigned URL with audit. Channel 1 is the first conference participant; channel 2 is all remaining audio. With exactly two participants this separates the two legs, but it is not biometric speaker identification.
- Physical iPhone/carrier/accessory evidence for two-way intelligible capture.
- Legal review and App Store approval for each launch market.
- Production deployment or end-to-end paid provider call.

## Product validation gate (before production-scale investment)

The detailed evidence, customer-discovery protocol, segment hypotheses, competitor/substitute analysis and go/no-go criteria live in [Product validation](../research/product-validation.md). The executable substitutes are the [remote physical-device test kit](../validation/remote-device-validation-kit.md), [customer discovery and paid-pilot kit](../validation/customer-discovery-kit.md), [Twilio unit-economics baseline](../research/unit-economics.md) and [counsel brief](../legal/counsel-brief.md).

- [x] Complete current-snapshot platform and pathway desk research; keep every unsupported claim classified as a hypothesis.
- [ ] Select one launch jurisdiction and one initial customer segment; do not infer either from repository or account metadata.
- [ ] Complete problem interviews and prototype tests for that segment.
- [ ] Obtain paid-pilot / procurement evidence and conservative unit economics.
- [ ] Complete jurisdiction-specific legal/privacy review of the actual call flow.
- [ ] Pass a lawful physical capture pathway gate before claiming native SIM-call recording.

**Exit gate:** problem, solution, commercial, legal/trust and physical-feasibility gates are independently evidenced. A desk-research report or green CI is not product-market validation.

## Delivery sequence

### M0 — Stabilize the integration baseline

- [x] Merge the import payload hardening; PR #40 is on main and its simulator/core checks passed.
- [x] Resolve the stale stacked import PR; PR #32 was closed after the clean mainline implementation in PR #40.
- [x] Consolidate governance/agent-tooling in PR #42 without reverting CI path filters, permissions, action pins or cache improvements.
- [x] Merge and verify PR #54's all-PR `release-preflight.yml`; all nine matrix-expanded checks passed on the final PR head (Run `44995777499`). The workflow has seven logical jobs; PostgreSQL and XCTest expand to matrices. [ ] Apply and read back the required PR/status-check/linear-history/force-push rules on `protect main`; current Ruleset ID 27591151 contains only `deletion` and `non_fast_forward`.
- [x] Publish the post-PR #52 dependency/workstream map in [Next execution roadmap](../release/next-execution-roadmap.md). [x] Reconcile branch hygiene against the live GitHub inventory after PR #58 merge: only `main` and the superseded PR #55 branch `feat/twilio-live-acceptance-harness-20261122` remain. The PR #53 branch and PR #58 head branch are absent. Delete the remaining stale PR #55 ref; do not act on historical branch names absent from the live inventory.

**Exit gate:** clean mainline; all required checks green; no duplicate stacked PRs; one source of truth for project scope, evidence and release gates.

### M1 — Finish the native-call companion

- [x] User-mediated import and private local storage.
- [x] Local playback, seeking, interruptions/output-route handling and user-initiated export.
- [x] Opt-in retention, backup catalog recovery and fail-closed storage behavior.
- [x] Complete import adversarial cases on the current mainline with PR #40; keep format-specific claims bounded by decoder evidence.
- [x] Add VoiceOver status announcements, accessible status/progress semantics and Dynamic Type-compatible system typography; [ ] complete physical VoiceOver/Switch Control/Dynamic Type review on device.
- [x] Add low-storage preflight, finite UIKit background-execution lease and foreground recovery of interrupted imports/catalog/staging; [ ] execute physical low-storage/process-kill scenarios and verify lease-expiration behavior.
- [x] Apply complete file protection to production media and catalog files and exclude app storage from backups; [ ] verify lock/reboot/first-unlock behavior on a physical device.
- [x] Bundle PrivacyInfo.xcprivacy with the UserDefaults and DiskSpace required-reason declarations; [ ] complete transitive SDK/privacy-label review.
- [ ] Configure Apple Developer Team, distribution signing identity/provisioning and reproducible signed Release archive; credentials are not available in this repository workflow.

### M3 — Backend and provider execution

- [x] Authenticated tenant-scoped ASGI session API and ordered PostgreSQL migrations.
- [x] Transactional initial consent-request outbox commands and durable affirmative/decline evidence.
- [x] Twilio REST adapter for consent calls, conference participant creation/addition, recording-from-start, dual-channel requests and resource reconciliation.
- [x] Signed webhook routes for consent, call status, Conference and Recording callbacks; account-scoped resolver maps consent call SIDs separately from Conference participant SIDs.
- [x] Encrypted address vault provisioning API and metadata-only audit trail.
- [x] Standalone worker entry point; outstanding consent calls are cancelled on decline/cancel and no new consent calls are dialed for terminal sessions.
- [ ] Run a live Twilio account preflight and a controlled, consented test call. No live PSTN call has been made from this session.

### M4 — Media retrieval and retention

- [x] Download completed Twilio Conference recordings with RequestedChannels=2 and verify stereo PCM16 plus audible activity in both channels.
- [x] Restrict the current bridge to exactly two expected participants; persist channel 1/2 ownership mapping, digest, duration and verification outcome.
- [x] Store verified media with KMS encryption and run two-phase Twilio/S3 retention deletion.
- [ ] Verify a live Twilio dual-channel recording, provider-side deletion and S3 deletion in an authorized account.

### M5 — Legal and product trust

- [x] Engineering consent/PII boundaries, address provisioning audit, counsel-ready legal brief and explicit DTMF consent flow.
- [ ] Select launch jurisdiction, obtain counsel approval of the exact disclosure and data flow, complete App Store review and signed distribution.

### M6 — Production foundations

- [x] AWS Terraform for ALB HTTPS, ECS Fargate, private RDS, KMS/S3, Secrets Manager integration, CloudWatch logs/alarm and OIDC deploy role.
- [x] Manual staging deployment workflow runs migrations before service rollout and checks readiness.
- [ ] Bootstrap AWS VPC/subnets, ACM certificate, DNS and Secrets Manager JSON secret; apply Terraform and validate actual cloud deployment. No AWS resources have been created.
- [x] Add durable tenant API and signed Twilio webhook rate limits; [ ] add secret rotation, an ALB/WAF rate-based rule for unauthenticated edge abuse, outbox/dead-letter dashboards, provider error alerts and rollback drills.

**Exit gate:** app builds from a clean checkout; import/play/export/delete/retention survive relaunch and interruption; accessibility and privacy review evidence attached. This mode remains a companion/import app, not a native Phone-call recorder.

### M2 — Prove a real capture pathway

Run the tracks in parallel; do not select a pathway from documentation alone.

- [ ] **Apple native recording:** test availability by OS, physical region and language; test user export/import and artifact integrity. Do not assume Notes private APIs.
- [ ] **Carrier conference merge:** on consenting test SIMs, verify add-call/merge, hold, call waiting, interruption and hang-up behavior for inbound and outbound calls. PR #52's Twilio outbound conference is a separate app-owned call flow and does not establish that the user's existing SIM call can be merged or captured.
- [ ] **External HFP/wired accessory:** identify a specific accessory and signal path; prove both uplink and downlink are present in the saved artifact. Pairing or microphone access alone is not proof.
- [ ] **Acoustic fallback:** measure speakerphone plus independent recorder in controlled noise/distance conditions.
- [ ] For each positive tuple, repeat at least three calls and independently verify local and remote speech; record exact model, iOS build, region, carrier/plan, SIM, network, route, accessory firmware, consent and signal metrics.

**Exit gate:** at least one lawful repeatable pathway has three positive two-way samples on an explicitly named compatibility tuple. Otherwise ship only the companion/import capability and state that recording capture is not supported.

### M3 — Turn the backend foundation into a deployable service

- [x] Implement authenticated tenant-scoped ASGI session create/read/cancel component, PostgreSQL tenant ownership, durable session idempotency and shared tenant API rate limits; [x] add signed Twilio account-scoped webhook admission; [ ] implement production token rotation.
- [ ] Implement canonical public-origin configuration and trusted-proxy handling; reject arbitrary forwarded-host reconstruction.
- [x] Implement bounded signed-webhook ASGI transport that preserves raw body, exact configured public URL and parsed multi-value form parameters before signature-gated decoding; [x] add strict account-bound Twilio consent/Conference/Recording event normalization with opaque resource resolution (PR #51); [ ] mount the routes in the production ASGI app and verify the full provider callback/replay lifecycle.
- [x] Implement AES-GCM encrypted tenant-scoped participant-address vault and opaque-reference resolver; [ ] wire it to a reviewed provider adapter and provision addresses through an audited administrative path.
- [ ] Implement Twilio conference creation/join semantics using the documented TwiML/Participants flow; do not assume a Conference can be directly created through the Conference resource.
- [ ] Implement provider reconciliation for timeout-after-acceptance, duplicate participant labels, concurrent joins, stale resources and account mismatch. Unknown outcomes must defer, never blindly retry.
- [ ] Gate recording start on joined-participant completeness and durable affirmative consent evidence for every participant.
- [ ] Implement recording stop/finalization, callback reconciliation and provider-side deletion.
- [x] Add a graceful polling worker loop and API liveness/readiness endpoints; [ ] wire concrete adapters, enforce provider timeouts below leases, implement lease renewal and service-manager supervision.
- [x] Add ordered migration runner, minimal API Docker image and local PostgreSQL/API staging Compose scaffold with externally injected environment values; [ ] deploy to isolated cloud staging, integrate a managed secret store/rotation, least-privilege provider credentials and verify backup/restore.

**Exit gate:** deterministic mock/contract tests cover the full lifecycle and crash windows; staging preflight confirms provider account configuration; no real call or production credential is used in CI.

### M4 — Media ingestion and verification

- [ ] Fetch completed media server-side using authenticated provider APIs; never trust arbitrary callback URLs.
- [x] Add bounded server-side WAV structural validation (RIFF/chunk lengths, PCM/IEEE-float format, frame alignment, duration, sample rate, channels, size and SHA-256); [ ] integrate media retrieval and full decoder validation for provider output formats.
- [x] Implement KMS-encrypted S3-compatible WAV object-storage adapter with tenant-derived opaque keys, SHA-256 metadata and 60–300 second presigned downloads; [ ] configure real bucket Block Public Access, least-privilege IAM/KMS, versioning/lifecycle and tenant-authorized retrieval.
- [ ] Verify channel semantics and analyze each channel independently (RMS/peak, silence, clipping, gaps, duration and sample rate).
- [ ] Require human or independently validated speech evidence for both directions; channel count or provider metadata alone is insufficient.
- [ ] Persist verification summary and provenance, not raw audio or transcript in logs.
- [ ] Implement provider-side and product-side retention/deletion reconciliation, including failed deletions and retryable tombstones.

**Exit gate:** synthetic integration tests plus consented staging recordings pass the complete media lifecycle; deletion is demonstrably complete across provider and product copies.

### M5 — Security, privacy and market readiness

- [x] Add a threat model covering tenant isolation, token theft, participant address exposure, webhook forgery/replay, consent bypass, SSRF, media leakage, outbox replay and local file protection; [ ] validate controls through independent security testing and close residual deployment risks.
- [x] Complete an engineering privacy/consent data-flow review and record fail-closed consent invariants; [ ] obtain jurisdiction-specific counsel approval of wording and actual capture topology.
- [ ] Complete data-protection impact assessment, lawful basis, data residency, retention defaults, user export/deletion and incident response with the selected market's counsel and privacy owner.
- [x] Add the app privacy manifest for currently used required-reason APIs; [ ] complete App Store privacy-label, permission, background-mode and recording-disclosure review against the final SDK/deployment configuration.
- [ ] Verify emergency-call exclusion and safe failure behavior; never silently record or bypass system disclosure.
- [ ] Run dependency, secret, static-analysis and backup/restore checks.

**Exit gate:** written legal/privacy/security approval for each market and release configuration. Engineering tests cannot substitute for this approval.

### M6 — Staging, production and controlled rollout

- [x] Add a local containerized staging scaffold with PostgreSQL, explicit migration job, API health checks and externally injected configuration; [ ] deploy a remote isolated provider subaccount/test-number staging environment with budget alerts.
- [x] Add ASGI lifecycle/tenant-isolation tests, PostgreSQL tenant/cancellation tests, API-to-PostgreSQL lifecycle integration test, webhook ingress, address-vault and media-storage tests; [ ] run full provider-to-media end-to-end staging scenarios with consenting participants and verify both audio directions/cleanup.
- [ ] Exercise worker crash/restart, webhook replay, provider timeout, database failover, object-store outage and deletion retry.
- [x] Publish a pre-production incident/recovery/rollback runbook and implement basic API liveness/readiness plus redacted worker-cycle logs; [ ] implement dashboards, alerts, SLOs and support diagnostics from real staging telemetry.
- [ ] Release to a small allowlisted compatibility cohort only after all gates pass.
- [ ] Expand support tuple-by-tuple using measured evidence; never infer support for untested carriers/regions/devices.

**Exit gate:** production readiness review, explicit account/usage authorization, tested rollback and a documented supported-configuration list.

## Non-negotiable engineering rules

- No native Phone.app audio interception claim; CallKit is not a native cellular-call capture API.
- No recording before every required participant has affirmatively consented.
- No phone numbers, tokens, signatures, media URLs, recordings or transcripts in outbox payloads or ordinary logs.
- No blind retry of uncertain provider side effects; reconciliation first.
- No provider credentials, paid calls or live numbers in CI. Use mocks and synthetic fixtures.
- No physical-device/carrier/hardware acceptance marked complete without attached, sanitized evidence.
- A workflow passing on a PR head is evidence only for that SHA and test environment.
- A task is Done only when implementation, tests, documentation, security implications and acceptance evidence are complete.

## Immediate next execution batch

1. Run the guarded PR #58 Twilio acceptance harness only after staging account, numbers, consent wording and legal/operator approvals are available; do not claim live acceptance from CI.
2. Complete M4 media retrieval, encrypted tenant object storage, two-sided/channel verification and provider/product deletion reconciliation.
3. Execute M2 physical iPhone/SIM/accessory/acoustic tests and publish the sanitized compatibility matrix; no software-only test can replace these.
4. Complete M5 jurisdiction-specific legal/privacy review, App Store privacy labels and independent security testing.
5. Deploy the local staging scaffold to an isolated remote environment, add real monitoring/alerts/rollback evidence, and configure Apple distribution signing.
6. Delete the one remaining verified stale PR #55 branch ref, then strengthen mainline ruleset enforcement when repository administration permissions are available.


## Verified repository controls (2026-11-19)

The active ruleset `protect main` targets the default branch and contains only `deletion` and `non_fast_forward` rules. It does not require pull requests, reviews or CI status checks. The GitHub integration could read the ruleset but received HTTP 403 for the legacy branch-protection endpoint, so no claim is made about additional legacy settings. No protection settings were changed. If stronger enforcement is desired, add a pull-request requirement and one always-present aggregate CI gate after its path-filtered job semantics are verified; do not require a workflow that is intentionally skipped for unrelated changes.

PR #45 (`fix/backend-consent-preflight`) was reviewed and squash-merged as `7bdfb89e53da159d7be8e0b45634202eda2d03c7` after Backend/PostgreSQL, Swift Core, repository policy, audio-analyzer and re-run iOS Simulator checks all passed on its exact head. It establishes durable pre-join consent and recording-from-start command semantics; it is not a live Twilio adapter or physical carrier proof. Superseded PRs #1, #9, #28 and #32 are closed after their useful changes were integrated. Issues #8 and #22 are now closed as duplicate/completed; #5 is narrowed to app-owned VoIP only; #20 is narrowed to physical-device evidence. The old branches `chore/agent-git-engineering-governance`, `chore/agent-rd-skills-and-templates`, `docs/recording-pathways-research`, `feat/ios-recording-retention-catalog-recovery` and `fix/ios-import-full-decode-validation` are superseded by merged work and should be deleted. The GitHub connector available for this run does not expose a delete-ref operation.

## Verified execution snapshot — 2026-11-30 (after PR #154)

**Current main:** cfbe479af2010a6f53783242a6aec3729bceac60.

- PR #153 (Issue #150 application telemetry, outbox health gauges, dashboard/alarms and operational documentation) is merged at `7da99c6d34ec101058d06d50daccdb11b23845f9`. Its exact head `c19da56bae748279b26e3de631f09ff268627012` passed the Release Preflight and backend staging image/HTTP lifecycle checks. Issue #150 remains open for actual staging deployment, approved alert routing and synthetic alert-delivery verification after #122/#123.
- PR #154 (Issue #149 credential rotation) is merged at `cfbe479af2010a6f53783242a6aec3729bceac60`. Its exact head `9e899faacbba5d2f4ab307958865f8996d646a7f` passed all 13 reported checks, including the eight Release Preflight identities and backend staging lifecycle checks. Issue #149 remains open for authorized credential cutover, task rollout, old-key revocation and rollback evidence in staging.
- PR #162 is the isolated Issue #121 harness-hardening change, reapplied on current main so strict required-check freshness is satisfied. It restricts the API origin to the exact approved staging host and constrains authenticated media redirects to S3. No live Twilio call or secret was used; Issue #121 remains open for the authorized live staging acceptance.
- The two physical accessory research plans are already present on main: `docs/research/bluetooth-hfp-accessory-prototype.md` (#3) and `docs/validation/non-hfp-accessory-validation-plan.md` (#20). They are plans, not hardware acceptance.
- Open execution issues: #2, #3, #18, #20, #48, #121, #122, #123, #127, #137, #149 and #150. Current independent software/research waves and external dependencies are listed in the release roadmap below.
- Ruleset #27591151 is active on `refs/heads/main`, with no bypass actors, required PRs, review-thread resolution, linear history, deletion/non-fast-forward restrictions, and all eight canonical Release Preflight checks. Strict up-to-date status checks are enabled; branches must be based on current main before merge.
- Physical iPhone/SIM/accessory capture, live Twilio staging, AWS apply/rollback, customer validation, jurisdiction-specific legal approval and App Store/distribution acceptance remain external gates. No such acceptance is inferred from CI.

**Product boundary:** the provider path is an app-owned outbound two-party Conference; it does not capture or merge an existing native Phone.app/SIM call. The companion/import mode remains separate.


## Verified execution snapshot — 2026-12-01 (after PR #177)

**Current main:** `9421bd46352293e65d03c3f488ebbeb31e8e0ae7`.

- PR #177 merged to main at the SHA above. It pins the live Twilio acceptance harness to the exact approved staging origin and constrains its media retrieval path. Release Preflight, repository policy, commit identity and backend staging integration passed on the exact PR head. No live Twilio call, secret use or paid provider operation occurred.
- PR #179 is the current-main refresh of product-validation evidence. Its documentation keeps customer, commercial, physical-device, legal, marketplace and live-provider acceptance gates open. Its Release Preflight is still running; no merge is claimed.
- PR #180 is this current-main reconciliation of both roadmaps. It records the current issue/PR inventory, merged work and external acceptance boundaries. Its Release Preflight is still running; Issue #137 remains open until this PR merges.
- PR #181 is the current-main reapplication of the Issue #123 daily staging test-window budget guardrail. Its Release Preflight is still running. Budget amounts and notification recipients remain unset pending explicit account-owner approval; no AWS resources have been provisioned.
- PRs #175, #176 and #178 were closed as superseded after their scoped changes were reapplied on current main in PRs #180, #181 and #179 respectively. Their original refs are retained unchanged for provenance.
- PR #153 (Issue #150 application outbox/provider observability) and PR #154 (Issue #149 credential rotation) remain merged. Issues #150 and #149 stay open for staging deployment, alert-delivery verification, authorized credential cutover, old-key revocation and rollback evidence.
- PR #169 supplies the signed iPhone artifact workflow; Issue #168 remains open for owner-supplied signing assets and physical-iPhone installation/smoke evidence. PR #173 supplies the unsigned iPhoneOS marketplace archive workflow; Issue #170 remains open for SibApp Export compatibility, confirmed Sibche requirements and real marketplace/device acceptance.
- Open issues: #2, #3, #18, #20, #48, #121, #122, #123, #127, #137, #149, #150, #168 and #170.
- Dependencies: #2 requires positive physical SIM topology evidence from #18; #127 depends on #48 selecting the launch market/segment and lawful research basis; #121 depends on approved cost controls (#123), isolated staging (#122), counsel-approved disclosure and authorized participants. Issues #3 and #20 are separate physical accessory tracks.
- Active current-main PR branches: `docs/issue-48-refresh-20261201-product-evidence-mainline`, `docs/issue-137-reconcile-20261201-current-mainline` and `build/issue-123-daily-test-window-budget-rebase-20261201`. The #177 staging-origin branch was removed automatically after merge. Older #121/#123/#137/#149/#150 refs remain retained until their unique content and references are classified; do not delete or rewrite them merely to clean the inventory.
- Product boundary: the iOS app imports and manages audio files; the Twilio Conference service is a separate app-owned call flow. Neither establishes native Phone.app/SIM call-audio capture. Simulator CI does not establish physical-device, carrier, accessory, legal, customer, AWS deployment, live-provider or marketplace acceptance.

**Execution order:** complete the exact-head required checks and merge PRs #179, #180 and #181 independently as they pass. Then pursue owner-approved #123 and #122 staging prerequisites before #121 live acceptance. Keep physical capture and customer-validation tracks independent and evidence-gated.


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

## Verified execution snapshot — 2026-12-12 (branch-lifecycle adoption)

**Main at snapshot:** `742d4e2144506ab09f159f9bb6820e420fd29c02`. This snapshot supersedes older branch and issue counts above; older sections remain historical evidence.

- The Bootstrap `branch-lifecycle` skill and playbook are installed and cataloged. PRs #263 and #264 are merged; issue #254 is closed. Its read-only task-v1 inspect smoke passed against exact install SHA `90a90f5c1e951bc5604c878077fd4ddb9fb59586` (run #48946086800), with `contents:read` only and a clean working tree.
- Complete branch and PR inventories after PR #264 show only protected `main`, no open PRs, and no orphan or unassociated branch.
- **#247 Ghif build:** isolated branded-build scaffolding is merged. Production identifiers, entitlements and real brand assets remain Ghif-owned inputs; keep the issue open and do not fabricate them.
- **#248 Ghif adapters:** blocked on Ghif #174 mobile session/device API and #175 event-ingestion contract. No speculative routes or telemetry schema should be added.
- **#190 Remote Vault:** remains optional and deferred while the independent contract is `1.0.0-draft.7`; no stable v1 release/tag exists.
- **#200 local companion:** remains open/deferred. The offline local audio-file workflow is the product boundary; native Phone.app/SIM call-audio capture is not implemented or claimed. No READY local-app software slice is currently identified.
- **Distribution and service operations:** #170 unsigned archive is complete; #168/#218/#219 remain `not_planned`. Twilio/AWS tracks #121/#122/#123/#127/#149/#150 and native SIM/accessory research #2/#3/#18/#20 remain separately owner-gated or deferred. CI does not establish signing, physical-device, carrier, legal, marketplace, live-provider or deployment acceptance.

**Execution rule:** do not create release tags, sign/distribute an IPA, invent Ghif production values or API contracts, perform live provider calls, or apply paid infrastructure without explicit owner authorization and the corresponding acceptance evidence.


## Verified execution snapshot — 2026-12-12 (after PR #266)

**Current protected main:** `2de39330c91aa7ba225b93e104a60670d18db30c`.

- PR #260 merged the isolated Ghif build configuration at `ac74c519c01db68a57eed1e53652ef5022778310`. Its exact head `bbf21ca26c01ac57f6e7d77f9360f5853f4539a9` passed the complete Release Preflight (run #48835878055): commit identity, commit message, change classification, PostgreSQL 16/17, audio analyzer, Terraform, Swift core, both iPhone simulator XCTest jobs and repository policy. The separate unsigned archive and signing-verifier fixture workflows also passed (#48835878083 and #48835877999). The post-merge mainline Release Preflight passed on the merge SHA (run #48943794092).
- PR #266 merged at the current main SHA and links the iOS build guide to Ghif's canonical `ghif.brand-profile/v1` profile and JSON Schema. Ghif remains the source of truth for approved display name, platform identifiers, palette and asset digests; iOS validates/packages platform-specific values.
- The latest main push run #48968683016 completed successfully. It was correctly classified as documentation-only: simulator, Swift, backend and Terraform suites were skipped, so it is not a new product-test pass. The latest full implementation evidence remains PR #260's exact-head run and its post-merge mainline run.
- Branch Lifecycle was re-run against live GitHub state. Before this documentation task, the complete inventory contained only protected `main` and no open PRs. The current complete inventory contains `main` plus this PR #267 branch; the exact head ref resolves to the same SHA recorded by the PR, and the pinned reconciler returns `MATCHED`. There are no orphan or unassociated refs. This roadmap refresh is the only active non-main work; historical closed PRs remain as audit records and superseded attempts are not replayed over their merged replacements.
- **#247:** reusable Ghif build scaffolding and canonical profile/schema links are merged. Production bundle ID, App Group/Keychain/background-session identifiers, URL scheme/entitlements, approved palette and real icon/logo assets remain Ghif-owned inputs. Keep the issue blocked on those exact inputs; do not substitute test fixtures.
- **#248:** remains blocked on Ghif #174 (stable mobile session/device contract) and #175 (product-event ingestion schema). No routes, payloads or KPI semantics may be invented.
- **#190:** remains deferred until the independent Remote Vault contract publishes stable immutable v1 and exact-version conformance.
- **Local companion:** no new READY, repository-owned implementation slice is identified. Keep #200 deferred; do not add speculative features to create activity. Native Phone.app/SIM call-audio capture, physical-device acceptance, signing, marketplace acceptance and live provider acceptance remain unclaimed.

No protected branch was rewritten, no required check was bypassed, and no release tag or external acceptance was inferred from CI.


## Live execution reconciliation — 2026-12-13 (three independent product tracks)

**Source snapshot:** `bbd875b9b774aad4b87ca7a499cb01b2fb6cf3e0` on protected `main`; see [December product direction](../PRODUCT_DIRECTION_2026-12.md) and [release readiness roadmap](../release/next-execution-roadmap.md) for the corresponding release/distribution disposition.

### Local Companion — primary software product

- Mainline implementation covers user-mediated import, private catalog/library, playback/seeking, export/share, delete, opt-in retention and recovery, with validation, privacy, accessibility and interruption/storage hardening.
- No new READY repository-owned implementation slice was identified in the current #200 sweep. Do not invent feature work to keep the roadmap active.
- Signed IPA, TestFlight, publisher GUI export and physical-device installation are separate owner-operated distribution activities, not hidden prerequisites for local software work.

### App-owned VoIP/Conference — optional service

- The app-owned two-party consent-first Conference path is independent of Native Phone/SIM capture and independent of the offline companion.
- Software foundations and deterministic CI do not establish live Twilio account acceptance, deployed AWS staging, actual alert delivery, credential rotation/revocation or provider-side media deletion.
- Keep #121/#122/#123/#149/#150 separately deferred/owner-gated. Sequence budget and notification approval (#123) before staging apply (#122), and only then authorized live account acceptance (#121). Do not incur spend or place paid calls without explicit owner approval, legal disclosure approval and authorized test participants.

### Native SIM-call and accessory research — evidence only

- #18's merged PR #268 documents public iOS call handoff and platform capture boundaries; it does not prove carrier merge.
- #3's merged PR #269 documents an HFP ESP32/ESP-IDF prototype candidate; physical board/iPhone tests remain open.
- #20's merged PR #271 ranks USB Audio Class and acoustic speakerphone candidates; physical signal-path tests remain open.
- #2 is downstream of #18. #48 owns market/customer/legal go/no-go. #127 is downstream of #48's selected market and lawful test basis. Do not claim a native SIM pathway until the exact physical compatibility tuple passes repeated two-way audio acceptance.

### Other optional lanes

- #190 Remote Vault remains optional until stable immutable contract v1 and exact conformance.
- #247/#248 remain optional Ghif lanes gated by Ghif-owned production identity/assets and stable upstream API/event contracts.
- No branch or issue count target overrides preserving unique work, issue-linked branches and exact-head CI.

**Execution stop rule:** continue only with a specific READY repository-owned task. Keep the three product tracks independent; do not use physical-device, signing, marketplace, live-provider or owner-account prerequisites to block unrelated local-companion software work.


### Execution checkpoint — 2026-12-13

- Branch inventory and open-PR inventory were paginated to completion and reconciled with direct ref lookups. The superseded non-HFP research branch was deleted only after its changed path was proven identical to main; no unique tree content was discarded. PR #270 remains the historical supersession record, and issue #200 holds the exact Gateway result and non-atomic delete limitation.
- PR #273 is the sole active product implementation PR. Gateway GH-020 synchronized it to latest main without rewriting history (`behind_by=0`, `mergeable=true`). Current head `dbd1b00c95e48b450c7d508dbd23588ba3b0193f` targets main `fdfe6a48e8d62f778a16f3451d132bf4eab4a6bf`; exact-head Release Preflight [#49126733711](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49126733711) passed all 11 jobs. The PR has no submitted review. `.github/CODEOWNERS` assigns only `@mojtaba-arvin`, who authored the PR, so independent human security approval remains outstanding and must not be replaced by automated self-review.
- #247 now has a reusable pinned profile/archive build path with strict profile, URL, ZIP, PNG and workspace validation. The code does not supply production Ghif identity or assets. Remaining owner inputs are the registered bundle ID, App Group/Keychain/background-session namespaces, relevant URL/APNs entitlements, real icon/logo archive and digest, approved colors, and approved API base URL/client ID. Signing and distribution remain separate owner actions.
- PR #273 is high-risk build-input/supply-chain code and must remain unmerged until an independent human security review is recorded. Do not treat automated self-review or a passing simulator matrix as that approval.
- #248 remains blocked on Ghif's stable OTP/session/device and product-event contracts (#174/#175); do not invent endpoints or event schemas. #190 remains deferred on Remote Vault stable immutable v1. #3/#20 remain deferred on repeatable physical-device two-way audio evidence.


## Live execution checkpoint — 2026-12-14 (issue #279)

The authoritative current product-state addendum is [docs/PRODUCT_DIRECTION_2026-12.md](../PRODUCT_DIRECTION_2026-12.md), section **Live execution reconciliation — 2026-12-14**. This checkpoint supersedes earlier statements that PR #273 remained the sole active implementation PR: PR #273 merged at `5f559d87d65b92d36023b5447a59c031c1323141`, PR #276 merged at `97c8ac000fbe4405670837a3a020435264a2882c`, and the verified pre-task live inventory on `main` `cad9629828ddd1348f34b365bff741360d96a86d` had one branch (`main`) and zero open PRs.

The latest mainline implementation includes the pinned Ghif profile consumer, bounded opt-in telemetry queue, and OTP/session/device client. These do not remove upstream contract dependencies: Ghif #174/#175 remain open; #247 still needs real Ghif-owned production identity/assets; #190 remains deferred on stable Remote Vault v1. The local offline companion, app-owned VoIP, and native SIM/accessory research remain separate product tracks.

Release Preflight #49146420372 on the exact current main SHA is **incomplete**, not green: iPhone 16 XCTest passed, iPhone 16 Pro XCTest was cancelled, and the remaining relevant jobs passed or were correctly skipped for unrelated paths. Re-run the complete matrix on the exact candidate SHA before declaring the full gate passed. No external acceptance or release is implied.


### Mobile auth and telemetry contract reconciliation — 2026-12-14

Ghif's auth/device API is now stable `1.0.0`, published by Ghif PR #291 at immutable commit `bd7773158754db477eca896da1f47b0eb8ffbf02`. The iOS `GhifMobileClient` package pin update records this exact API version; Android's shared fixture/version pin update is pending in Android PR #294. The auth/device adapters are merged in iOS PR #278 and Android PR #264, with Android shared-fixture conformance in PR #271. These integrations remain optional and do not make the offline companion depend on Ghif.

The Ghif telemetry backend publishes `docs/contracts/MOBILE_TELEMETRY_V1.yaml` and `MOBILE_TELEMETRY_EVENT_V1.schema.json` at draft `1.0.0-draft.1`; `POST /v1/telemetry/events` and operator-only KPI reporting are implemented, with bounded batches, server-derived account/device identity, idempotency, privacy allowlists, retention/deletion and analytics-outage isolation. Android's bounded queue/authenticated batch sender is merged in Android PR #289. iOS's authenticated batch sender is merged in iOS PR #281 at `9cb6af22b34002cda1fe245a0fb352130be727cc`; exact-head Release Preflight #49256102581 passed both iPhone 16 and iPhone 16 Pro simulator jobs after the cancelled Pro job was rerun.

Both senders remain manual/opt-in, account-bound and isolated from recording/import. iOS PR #284 is reviewing optional app-lifecycle sync wiring and must preserve explicit opt-in and offline recording. Stable telemetry promotion remains Draft in Ghif PR #273 / issue #175; store-install attribution and APNs/FCM delivery remain unsupported until authoritative sources and a stable contract exist. Do not claim production telemetry activation or stable telemetry conformance.


## Live execution reconciliation — 2026-12-14 after PR #281

**Verified main baseline:** `9cb6af22b34002cda1fe245a0fb352130be727cc`. PR [#281](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/281), `feat(telemetry): add authenticated iOS batch sender`, merged into protected `main` at this SHA. Its exact-head Release Preflight [#49256102581](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49256102581) completed successfully with all 11 jobs, including both iPhone 16 and iPhone 16 Pro XCTest matrix jobs. The post-merge push workflow [#49266178248](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49266178248) was queued at the time of this reconciliation; its result must be checked independently.

### Delivered by PR #281

- Authenticated `POST /v1/telemetry/events` against the pinned Ghif mobile telemetry draft.
- Strict receipt validation: accepted/duplicate counts and dispositions must agree, event IDs must be unique, and every submitted event must be acknowledged exactly once before queue acknowledgement.
- An explicit one-batch `GhifTelemetrySyncCoordinator`; events remain queued on authentication/client failures, rate limits and transient failures receive bounded retry behavior.
- Deterministic tests cover authenticated request shape, privacy-safe payload, mismatched receipt rejection, queue acknowledgement and 429 retry retention.
- Sender remains opt-in and is not started from recording/import flows. It targets Ghif `1.0.0-draft.1`, not a stable production contract.

### Remaining Ghif integration work

- Ghif #174 auth/device API is stable `1.0.0`; iOS PR #278 implements the adapter and this package pins immutable source commit `bd7773158754db477eca896da1f47b0eb8ffbf02`. Android PR #294 updates the shared fixture/version pin. Keep both adapters optional until the owner approves product activation and a qualified API deployment passes conformance.
- Ghif #175 telemetry remains draft `1.0.0-draft.1`. Android PR #289 and iOS PR #281 provide bounded authenticated senders; both remain manual/opt-in and isolated from recording/import. iOS PR #284 is the remaining app-lifecycle wiring review; it must bind only the authenticated account, flush at most one bounded batch, preserve logout/account-switch/disabled-consent behavior, and never start from recording or import.
- Stable telemetry promotion remains Draft in Ghif PR #273. Advance client telemetry pins only after that contract is stable and exact-version consumer conformance is accepted.
- APNs registration remains separately gated on a documented backend contract. Remote Vault remains independent and deferred on stable immutable v1.
- #247 still needs Ghif-owned production identifiers, entitlements/namespaces and real brand assets. Do not invent owner-owned values.

### Branch-lifecycle result

At the 2026-12-14 reconciliation, protected `main` is `48f03e1b194e154e982be0aaf14fa8bfcedb7575`. PR #281's head was removed after merge by repository branch auto-deletion. The live non-main refs are the active PR #284 head and this issue-linked documentation branch; neither is an orphan. No unique work was discarded. After this documentation PR merges, its head should auto-delete. Historical closed PRs remain audit records, not candidate branches.

### Product and acceptance boundaries

The offline Local Companion remains independent of Ghif, Remote Vault, AWS, Twilio and network access. Native SIM/accessory claims still require exact physical-device evidence; app-owned VoIP remains distinct from native SIM capture. No physical-device acceptance, signed IPA, TestFlight, marketplace approval, live provider call, paid deployment or public product release is implied by the merged software or CI.

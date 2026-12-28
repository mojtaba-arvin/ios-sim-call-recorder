# iOS product direction and delivery plan (2026-12)

## Live product reconciliation — 2026-12-28 09:47 UTC

**Verified protected main:** `a506c12df936f82f4fa0734c527ed9224d611014`. PR #387 merged the previous documentation reconciliation; Issue #373 is closed. The product remains a native iOS audio-import/library companion with a separately operated app-owned backend. It is not a universal native SIM-call recorder.

### Current software integration

- Clean parent PR #388 (`feat/issue-248-push-token-client-mainline-v2`) is based on current main and contains the optional Ghif account/product-service adapter and push-token lifecycle work. Its one conventional commit has the exact same Git tree as superseded PR #349; no file content was dropped.
- Clean child PRs #389–#393 preserve the exact trees of superseded PRs #352/#354/#363/#370/#372 and use conventional commit messages. Security hardening PR #398 (Issue #397), stacked on #393, now enforces a single pending retry copy, reports retained/no-copy/unbound-cleanup states accurately, and includes diagnostics for one-shot VoxPipe init containers plus a restored simulator cache-order assertion. Old PRs were closed unmerged; the clean stack is the active review and validation path. Gateway GH-005 #18339 deleted the superseded #349 parent branch after all old-head workflows were cancelled; exact per-path equality with #388 was verified and read-after-delete returned HTTP 404.
- PR #388 Release Preflight #52230205934 passed all 11 jobs, including commit-message, commit-identity, repository policy, Swift Core, PostgreSQL, audio, Terraform and both iPhone simulators. Product E2E #52230205931 was cancelled and is not acceptance evidence.
- PR #393 exact-head Release Preflight #52231598279 passed all 11 applicable jobs, including both iPhone simulators; Product E2E #52231582922 was cancelled and is not acceptance evidence.
- Predecessor PR #398 head `ffd003d1eec6c806ce863319df893a4b9ae4a143` passed Release Preflight #52233336552; Product E2E #52233351265 was cancelled. Predecessor head `455eaf4d4e46b49b9dd41aaa2ea80280de17a4b8` passed Release Preflight #52238070752; Product E2E #52238133528 attempt 2 is still running on that predecessor at integrated-backend startup/readiness. Native simulator build, guardrails, Docker Desktop/runtime, GHif image pull, VoxPipe artifact download, attestation/source-revision verification, image loading, MinIO readiness and backend preparation passed. Current PR #398 head is `95aa32a863be8bad2e070dc3da63b853e229d862`; branch-name enforcement passed and fresh exact-head Release Preflight #52267677220 is queued through Gateway. No current-head Product E2E pass is claimed.
- Main Release Preflight #52228826235 and docs-only PR #387 Release Preflight #52228597386 passed. The latter confirmed the expected Ubuntu Swift Core no-op path. Issue #381 is closed after macOS Swift Core validation (94 CallRecorderCore tests and 54 GhifMobileClient tests, zero failures) plus both simulator XCTest jobs; Issue #380 is closed after the Simulator/device protection distinction passed on both simulators. PR #388's exact head passed all 11 jobs in #52232885295; later body-edit run #52264786493 had three macOS jobs cancelled after 15 minutes without any runner assigned (empty runner identity), while the other eight jobs passed. This is runner-capacity evidence, not a code regression. PR #396 now also updates the legacy `docs/EXECUTION_PLAN.md` to mark its November/December snapshots historical and point to the current engineering and release roadmaps; predecessor docs head `addb2afde9ab6dad0ed52b2fd533f0e286e27151` passed #52268141211 and branch-name enforcement #52268141365; subsequent reconciliation commits have advanced the docs branch, so its latest head requires fresh exact-head checks.

### Merge and security gate

The child stack must merge #398 → #393 → #392 → #391 → #390 → #389 into #388 after exact-head Product E2E passes. Then rerun Release Preflight and Product E2E on the consolidated #388 head.

**Independent human security review #313 remains mandatory before merging #388 to main.** The current CODEOWNERS file lists only `@mojtaba-arvin`; no different authorized human reviewer is configured or recorded. AI self-review, CI, static analysis and an author-authored review cannot substitute. Auto Merge remains disabled.

### Product separation and external acceptance

- The local companion remains user-mediated import, library, playback, export and deletion. It does not intercept Phone.app audio or claim native SIM-call capture.
- The Ghif push-token integration is API-only and optional. It does not claim APNs/FCM delivery or OS notification permission. Account deletion receipts are intentionally not implemented by this client; logout revokes the current session and device-token registrations only.
- #380's Simulator/device distinction is complete and closed. Real-device Data Protection evidence remains under Issue #18; Simulator success cannot establish physical-device `.protectionKey`.
- #2/#3/#18/#20 require physical SIM/Bluetooth/call-path/acoustic evidence.
- #121–#123 and #149–#150 require live staging/production credentials, provider accounts/billing, alert delivery and secret-rotation validation.
- #48/#127 require external pilot/customer and carrier/SIM evidence.
- #190 remains deferred: upstream `remote-vault-contract` main is `251a906b65823953a0e695efdd265d0f384ea077`, still declares `1.0.0-draft.7`, and has no GitHub Release. Do not enable production sync until stable immutable v1 and its production/security gates are published.

No carrier, provider, commercial, legal, physical-device or production acceptance is inferred from source presence, unit tests, simulator builds or CI success.

## Product separation

## Historical Ghif integration reconciliation — 2026-12-14

- Ghif's Mobile Client API is stable `1.0.0`, published by Ghif PR #291 at immutable source commit `bd7773158754db477eca896da1f47b0eb8ffbf02`. The iOS `GhifMobileClient` package now pins this exact API version; telemetry remains pinned to draft `1.0.0-draft.1` from the same commit.
- iOS auth/session/device adapter PR #278 is merged. iOS telemetry sender PR #281 is merged at `9cb6af22b34002cda1fe245a0fb352130be727cc`; exact-head Release Preflight #49256102581 passed Swift core, both iPhone 16 and iPhone 16 Pro simulator jobs, PostgreSQL 16/17, audio analyzer, Terraform and repository policy.
- Android auth/device fixture pinning to stable API `1.0.0` is in Android PR #294; the Android adapter and shared-fixture conformance are already merged (#264/#271).
- Android telemetry sender/queue PR #289 and iOS sender PR #281 are merged. Both remain manual/opt-in and are not wired into recording/import. Stable telemetry promotion remains open in Ghif #175 / Draft PR #273. No APNs delivery, store-install attribution or production telemetry activation is claimed.
- This optional Ghif lane does not change the local-companion product boundary, require a Ghif account for offline use, or establish native SIM-call capture.


## Product separation

Treat the repository as three separate tracks with explicit gates:

1. **Current local companion app — primary product track.** User-mediated audio import, app-private library, playback/seeking, share/export, delete, retention and recovery. This is the capability that can be built, tested and distributed without AWS or Twilio.
2. **App-owned VoIP/Conference backend — optional service track.** The backend can originate two provider call legs with affirmative consent and record its own conference. This is not capture of an existing native Phone.app/SIM call. No live Twilio account acceptance or production cloud deployment is established.
3. **Native SIM-call / accessory research — deferred feasibility track.** Carrier merge, HFP and non-HFP hardware require exact physical-device evidence and lawful consent. They must not block honest release of the local companion and must not be presented as working call recording.

## Historical evidence snapshot (2026-12-02)

- The README's capability boundary remains authoritative: the app imports audio supplied by the user; it does not read Phone.app private storage or intercept native live call audio.
- No physical iPhone/carrier capture route is certified.
- The Twilio implementation is an app-owned outbound conference flow, not proof of SIM-call merge. CI uses fakes/synthetic media; no live account calls are claimed.
- AWS Terraform/deployment sources exist but have not been applied. Do not provision staging or incur costs without owner-approved account, region, budget, DNS/certificate and teardown controls.
- [#168](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/168) is the app-only signed IPA path. It does not need AWS/Twilio credentials; physical iPhone install remains an owner-controlled acceptance step.
- [#170](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/170) is separate marketplace packaging; confirm current SibApp/Sibche publisher requirements before implementing variants.
- [#149](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/149) remains open for provider credential rotation/revocation acceptance. It is an optional backend-security lane and does not gate the local companion.
- [#187](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/187) is closed after the retained-branch audit. The 2026-12-05 inventory has 36 non-main refs; one tree-identical zero-file-delta branch is a safe cleanup candidate, while all other retained refs contain unique changes and remain preserved.
- [#190](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/190) tracks optional provider-neutral Remote Vault sync, not started.

## Delivery roadmap

### I0 — Stabilize and distribute the local companion

- Keep Swift core and UI focused on import, validation, private library, playback, export/share, delete, retention and recovery.
- Preserve file integrity, streaming hash, atomic catalog updates, protection, accessibility, interruption/route handling and privacy-safe diagnostics.
- The shared unsigned iPhoneOS archive pipeline (#170) is complete and produces provenance/checksum-verified `.xcarchive` artifacts.
- Signed App Store Connect/TestFlight operation (#168) is an owner-operated release action, closed by design during development. It is available only when the owner explicitly requests a release and supplies/authorizes signing material.
- SibApp export/device installation (#218) and Sibche publisher requirements/submission (#219) are optional owner-operated acceptance tasks, closed outside the software-development plan. No publisher approval or physical-device installation is claimed.

**Exit:** a tested local companion and reproducible unsigned device archive, with signing/export/installation performed only as an explicitly requested owner release action and with no native SIM recording claim.

### I1 — Keep service backend separate and safe

- Preserve app-owned Twilio Conference as a distinct optional service pathway.
- Keep live-provider execution disabled by default.
- Maintain consent-first workflow, signed callbacks, tenant isolation, media validation, credential rotation and deletion controls.
- Keep #149 as a security task; #150 as deferred operational observability; #121/#122/#123 as owner-approved staging/live acceptance and cost-control tasks.
- Do not provision AWS or make paid PSTN calls without explicit owner approval and legal/cost prerequisites.

**Exit:** only a separately approved staging environment and live-account evidence can establish service readiness. It still does not establish native SIM-call capture.

### I2 — Native SIM-call and accessory research (deferred)

- #18 owns native SIM merge topology and proof of both audio directions.
- #2 owns the consent-first bridge workflow only after #18 passes.
- #3 owns Bluetooth HFP accessory research.
- #20 owns non-HFP accessory/acoustic capture.
- #127 owns selected-market carrier/forwarding capability checks, downstream of #48.
- #48 owns target segment, jurisdiction, legal and paid-pilot go/no-go.

No track can claim support without repeatable physical evidence for the exact iPhone/iOS/region/carrier/plan/SIM/network/route/accessory tuple. Do not use private APIs, covert capture or assumptions based on CallKit/ReplayKit/microphone permissions.

### I3 — Optional Remote Vault client

After a separately versioned provider-neutral contract is stable:
- Keep local import/library operation fully functional without account/network.
- Add an optional Swift package/client using Keychain-backed credentials and background transfers.
- Support resume, bounded retries, idempotency, SHA-256 integrity and safe deletion/retention.
- Preserve local originals until server commit is verified and the user's retention policy permits deletion.
- Do not import Ghif-specific server models or endpoints.

Tracked in #190. Not a blocker for I0.

## Issue lanes and dispositions

| Issues | Lane | Current decision |
|---|---|---|
| #170, #168, #218, #219 | Local companion distribution | #170 unsigned archive pipeline complete; #168 signed distribution is owner-operated and closed by design; #218/#219 publisher acceptance is optional and owner-operated; no signing or marketplace approval is claimed |
| #149 | Backend security | Keep open; credential rotation/revocation remains owner/provider-controlled and is not a local-app gate |
| #150 | Backend operations | Deferred optional observability work; not a local-companion gate |
| #121, #122, #123 | Twilio/AWS staging | Deferred and owner-gated; no spend/provisioning |
| #18, #2 | Native SIM merge/bridge | Research deferred; #2 blocked by #18 and #48 |
| #3, #20 | Accessory research | Separate optional tracks, no compatibility claims |
| #127, #48 | Market/carrier validation | Research gate for any native SIM product proposition |
| #187 | Git branch reconciliation | Prior audit closed; current branch cleanup is tracked in the 2026-12-18 release-roadmap reconciliation |
| #190 | Remote Vault client | Planned after independent contract v1 |

## Historical branch and change policy

- Keep `main` protected; work through issue-linked branches and PRs.
- Do not merge the 40-commit `fix/issue-149-provider-credential-rotation` branch wholesale; PR #189 intentionally extracts the remaining documentation delta.
- The four #123 branches, two #150 branches, #121 origin/harness variants and #137 roadmap variants are divergent. Compare file-level changes and recover only unique work onto fresh branches from main.
- No force-push, reset, shared-branch rebase, blind merge or deletion.
- Branch deletion requires written disposition and owner authorization.

## Explicitly out of current local-app scope

- Native Phone.app audio interception.
- Any universal SIM/carrier recording promise.
- AWS staging, live Twilio/PSTN operations or paid provider calls as a prerequisite for local app build/release.
- Mandatory Ghif account or network dependency.
- Remote Vault sync before contract v1 and conformance tests.


## Historical live reconciliation — 2026-12-05

This addendum supersedes the older PR counts, branch inventory and #232 pending/queued status above.

- Current protected `main`: `462e2755cdf582c1b89bd579f08301264c674a67`.
- PR #232 (expired-outbox-lease point-in-time telemetry) merged normally. Exact-head Release Preflight #47370227836, Backend staging integration #47370227844 and post-merge Release Preflight #47529993682 passed. This does not prove AWS alarm delivery or provider-side operational acceptance.
- No PRs are currently open. The local companion's remaining external acceptance gates are #222 (physical iPhone Files/audio-route/VoiceOver/storage/lock/recovery), #168 (owner-signed IPA), #218 (SibApp Export and physical installation) and #219 (authoritative Sibche requirements).
- #195's automated local-app foundation is closed. Do not reopen it for physical evidence; #222 is the explicit physical-device gate.
- #150 remains deferred. The telemetry implementation is merged, but no AWS apply, configured notification destination or live alert-delivery proof exists. #121/#122/#123 are owner-approved Twilio/AWS staging lanes and do not block the local companion.
- #2/#3/#18/#20/#48/#127 remain deferred research/physical capture tracks. No native Phone.app interception, universal carrier compatibility or two-way SIM capture is claimed. #190 remains optional and blocked on the independent Remote Vault contract reaching stable v1 and conformance.

- Public Sibche research: the official [terms](https://sibche.com/terms) describe AD-HOC device registration and developer responsibility for quality/security/privacy, while the [FAQ](https://sibche.com/faq) is user-facing. The [developer panel](https://panel.sibche.com/) exposes only a login surface publicly; no authoritative IPA, signing, entitlement, supported-iOS or update-SLA specification was found. #219 therefore remains blocked on authorized panel access or a written Sibche response. Do not infer these requirements from App Store rules or SibApp behavior.
- The current branch inventory has 37 refs including `main` (36 non-main). All retained refs were compared against current main. The single tree-identical branch with zero changed files and no open PR is `feat/issue-150-provider-command-error-telemetry-current-main` (6 ahead / 8 behind, zero changed files). The old `feat/issue-150-expired-lease-telemetry` ref is already absent after merge. All other retained branches have unique file changes and remain preserved.
- Optional cleanup command for the sole tree-identical branch:
  `gh api -X DELETE repos/mojtaba-arvin/ios-sim-call-recorder/git/refs/heads/feat%2Fissue-150-provider-command-error-telemetry-current-main`

No branch was deleted, no protected rule was bypassed, and no physical/signing/marketplace/provider acceptance was inferred from CI.


## Historical live reconciliation — 2026-12-11

This addendum supersedes the older branch/PR counts and records the newly approved optional Ghif-client lane without changing the local-companion product boundary.

- Protected `main` at this reconciliation: `3269f148234ea19b8b6761b6a94b226b40357e6e`.
- The local offline companion remains a separate product. The Ghif client is an optional branded build/integration from the same source tree; it must not make local import, playback, export or deletion depend on Ghif, APNs, telemetry or network access.
- **Ghif branding/build — #247:** ADR-0004 is recorded in PR #249. The repository has no Ghif logo/icon assets or documented iOS bundle ID/App Group/Keychain/URL-scheme identifiers. Configuration scaffolding may use explicit test-only values; production identity and brand validation require Ghif-owned inputs.
- **Ghif account/product adapters — #248:** the auth/device API is now stable `1.0.0` at Ghif commit `bd7773158754db477eca896da1f47b0eb8ffbf02`; iOS PR #278 provides the adapter and PR #281 provides the authenticated telemetry batch sender. Ghif #175's event-ingestion schema remains draft `1.0.0-draft.1`; both mobile senders are optional/manual and stable telemetry promotion remains open. Do not invent telemetry routes or properties. Remote Vault remains a separate provider-neutral integration.
- **Remote Vault — #190:** the iOS client implementation from PR #235 is merged. Ghif PR #179 merged at `2761e713ca2e66efc03294603b9b38084af21c62`; its exact PR head `f497124684fc7a1e856fb666af0b14ebf8d2ec22` passed Go/Compose/container/policy checks in run #48775979710 and live Kotlin/Swift conformance against disposable Ghif/PostgreSQL/MinIO in run #48775979915. The independent contract remains `1.0.0-draft.7` with no stable release/tag, so #190 is deferred until stable v1 and exact-version conformance.
- **Release/external acceptance:** #168, #218 and #219 are closed as `not_planned`; #170 is completed. These closures do not imply signed IPA, physical iPhone, SibApp or Sibche acceptance. #200 remains the deferred local-companion umbrella; the optional Ghif lane does not reopen it.
- **Native SIM/accessory research and paid service operations:** #2, #3, #18, #20, #48, #121, #122, #123, #127, #149 and #150 remain separately deferred/owner-gated. No AWS spend, live PSTN call, physical capture route or carrier compatibility is inferred from CI.
- **CI governance:** #251 tracks stable required matrix-check contexts for path-classified Release Preflight runs. PR #252 is the active repair; required checks remain intact and no ruleset bypass is permitted.
- **Branch inventory:** the complete remote inventory contains `main`, three open PR heads (#253, #255 and #256), and one closed/superseded branch `docs/issue-247-ghif-branded-client` at `e90da49ac96d9cb998f7708253d8ca4ff44cb5d5`. Its unique ADR/roadmap work is preserved in #256; deletion remains pending because this session's GitHub operations do not expose delete-ref. PR #252 merged at `53733429062ab3adf7e97e2c6d78092a250c921f`; PR #249 was closed as superseded by #256. PR #255 repairs the Bootstrap manifest observation schema before the #254 Gateway adoption Preview can be retried. No unassociated branch with unique unpreserved work is currently present.

The repository consumer manifest does not yet include the Bootstrap `branch-lifecycle` skill; this gap is tracked in [#254](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/254). This reconciliation follows the current Bootstrap-published skill at commit `b4b801c73d60da822adf207815f9d1627efd7de8` (skill blob `95fbe162a2060200c402b5ed64e8550aeaffa7d1`); no bootstrap-managed files were modified in this PR.

## Historical live reconciliation — 2026-12-12

This addendum supersedes the 2026-12-11 live reconciliation above. The release roadmap and [umbrella execution issue #200](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/200) remain the execution indexes.

- Protected `main` at this reconciliation: `742d4e2144506ab09f159f9bb6820e420fd29c02`.
- **Branch governance:** Bootstrap `branch-lifecycle` is installed and indexed in the consumer Skill catalog. PR #263 and catalog/verification follow-up PR #264 are merged; #254 is closed. Task-v1 inspect smoke run #48946086800 validated the exact install SHA `90a90f5c1e951bc5604c878077fd4ddb9fb59586`, read-only permissions and clean working tree. Complete post-merge inventory contains only `main`.
- **Local companion:** remains a standalone offline audio-file import/library/playback/sharing product. It does not claim native Phone.app/SIM call-audio capture.
- **Ghif optional client:** PR #260 provides isolated build configuration. #247 remains open for real Ghif production identifiers and assets; #248 remains blocked by still-open Ghif API/event contracts #174/#175. Ghif integration must not become a dependency of the offline companion.
- **Remote Vault:** remains an optional provider-neutral integration. The independent contract is still `1.0.0-draft.7` with no stable v1 release/tag; #190 remains deferred.
- **Release and external acceptance:** #170 unsigned archive is complete; #168/#218/#219 are `not_planned`. No signed IPA, TestFlight, physical-device, SibApp or Sibche acceptance is claimed.
- **Operations and research:** Twilio/AWS #121/#122/#123/#127/#149/#150 and native SIM/accessory #2/#3/#18/#20 remain owner-gated/deferred. No paid deployment, live PSTN call or physical capture route is inferred from simulator CI.
- **Release decision:** no public release is scheduled. Do not create a semantic-version tag or imply external acceptance without explicit owner approval and exact evidence.


## Historical live reconciliation — 2026-12-12 after PR #266

- Current protected `main`: `2de39330c91aa7ba225b93e104a60670d18db30c`.
- PR #260's isolated Ghif build scheme is merged at `ac74c519c01db68a57eed1e53652ef5022778310`. Exact PR head `bbf21ca26c01ac57f6e7d77f9360f5853f4539a9` passed the full Release Preflight, including the two simulator suites, Swift core, backend PostgreSQL 16/17, Terraform, audio analyzer, repository policy, commit identity and commit message. Its post-merge mainline run #48943794092 also passed.
- PR #266 links the iOS packaging guide to Ghif's canonical `ghif.brand-profile/v1` profile and schema. The Ghif-owned profile is authoritative for approved cross-platform brand values; this repository remains responsible for iOS validation and packaging.
- The latest main push run #48968683016 passed as a documentation-only run; path-classified product suites were skipped. Do not describe that run as a fresh simulator or application test.
- Before this roadmap refresh, complete live inventories showed only protected `main` and zero open PRs. The current complete inventories show `main` plus this PR #267 branch; its direct ref SHA matches the PR head and the pinned reconciler reports `MATCHED`. There are no orphan refs. Historical superseded PRs remain audit records rather than being replayed.
- #247 is blocked only on Ghif production identity, entitlements/namespaces and real brand assets. #248 remains blocked on upstream Ghif #174/#175 stable contracts. #190 remains deferred on Remote Vault stable v1.
- The offline companion remains usable without Ghif, Remote Vault, AWS, Twilio or network access. No native Phone.app/SIM capture, physical-device validation, signed distribution or marketplace acceptance is claimed.


## Historical live reconciliation — 2026-12-13 after PRs #268–#271

**Source snapshot:** protected `main` at `bbd875b9b774aad4b87ca7a499cb01b2fb6cf3e0`. This section supersedes earlier branch/PR counts and records only repository evidence available at this reconciliation.

### Product tracks

- **Local Companion (primary):** remains the standalone offline audio-file companion for user-mediated import, private Library, playback/seeking, export/share, delete, opt-in retention and recovery. No new READY local-app implementation slice was found in the current umbrella review. It remains usable without Ghif, Remote Vault, AWS, Twilio or network access.
- **App-owned VoIP/Conference (optional service):** the backend's outbound two-party Conference and consent-gated recording pipeline remains separate from the local app. Live Twilio account calls, production service deployment, AWS staging and provider-side retention/deletion are not established by CI. Keep #121/#122/#123/#149/#150 as a separately owner-authorized service/security/operations lane; no paid call, cloud apply, secret rotation or live acceptance was performed.
- **Native SIM/accessory research:** PR #268 merged the public iOS Phone handoff/CallKit/AVAudioSession boundary research at `2e6ede6a485e349dd9ca06a4a47a04358b8856a0` (exact PR-head Release Preflight #49054023042 passed). It does not establish a physical carrier merge or two-way SIM capture.
  - PR #269 merged HFP accessory feasibility at `982fbed31e070dc048d31808c62f17036e461568`; exact-head Release Preflight #49054303817 passed. It selects original ESP32 Classic Bluetooth + ESP-IDF 6.0.2 Bluedroid HFP HF Client / Voice-over-HCI as a documented prototype candidate. No board/iPhone interoperability or physical audio capture is proven.
  - PR #271 merged non-HFP accessory research at `bbd875b9b774aad4b87ca7a499cb01b2fb6cf3e0`; exact-head Release Preflight #49062112775 passed all 11 jobs. It ranks full-duplex USB Audio Class first, acoustic speakerphone capture second, and defers contact/vibration capture. No physical USB call route or two-way capture is proven.
  - PR #270 was closed as superseded by #271 after its synchronization commit failed commit-message/repository-policy checks. No history was rewritten and no check was bypassed. Its old branch is retained for audit because no authorized delete-ref route was available.
  - #18, #3 and #20 remain deferred until physical evidence is recorded for exact device/iOS/region/carrier/plan/accessory tuples. #2 remains downstream of a positive #18 topology result. No universal SIM/cellular recording claim is permitted.

### Release and distribution separation

- #170's unsigned iPhoneOS archive workflow is an engineering packaging artifact: it produces a validated unsigned `.xcarchive`, not a signed IPA, TestFlight build or marketplace acceptance.
- #168's signed IPA workflow is manual-only on `main` and requires owner-controlled Apple Distribution certificate, provisioning profile and Team ID secrets. No signed export or signed IPA is evidenced. #168 remains `not_planned`; this does not mean signing occurred.
- #218 SibApp and #219 Sibche are closed `not_planned`; no publisher export, physical install, Sibche submission or marketplace approval is claimed. Marketplace packaging remains separate from core product completion.
- The version policy remains SemVer with a first explicitly limited `0.1.0-alpha.N` candidate. Workflow `MARKETING_VERSION=0.1.0` is build configuration, not a published release. No public GitHub Release or semantic product release tag exists. Do not tag or publish without an explicit release decision and exact-candidate evidence.

### Other independent backlog dispositions

- #247 remains blocked on Ghif-owned production identifiers, entitlements/namespaces and real brand assets; #248 remains blocked on stable Ghif #174/#175 contracts. Neither may make the offline companion depend on Ghif.
- #190 remains optional/deferred until Remote Vault publishes stable immutable v1 and exact-version conformance is available.
- #48 requires real customer, commercial, jurisdiction and legal evidence; #127 follows the market and lawful test basis selected in #48.
- #121/#122/#123 require explicit account, region, budget, notification, secret and test-participant authorization before any paid/live operation. #149/#150 software foundations do not prove deployed rotation, dashboards or alert delivery.
- #200 remains the deferred execution index; do not create speculative issues or conflate owner/third-party actions with local-app software blockers.

No AWS resource was provisioned, no Twilio/PSTN call was made, no signing secret was used, no physical-device acceptance was inferred, and no protected branch or required check was bypassed.


## Historical execution reconciliation — 2026-12-13

- PR #272 merged at `101a35ee40534fd231cca237cdf28e4b57f1c80a`; PR #274 merged at `91c978d8c786eee2de4476bdcd42bccd7b250966`. The latter aligns the repository's Gateway lock/capability documentation to `0.1.0-rc.2`; the target instance was requalified with the permissions required for branch update and guarded deletion.
- The superseded non-HFP research ref was deleted through Gateway GH-005 request [#5065](https://github.com/mojtaba-arvin/github-agent-gateway/issues/5065). Its only changed tree path was already present on main; the result confirms `changed_paths_preserved=true`, `unique_content_discarded=false`, and the post-operation ref lookup returned 404. The closed PR #270 and issue #200 audit comment preserve the history. GitHub's delete-ref endpoint is not atomic with the preceding SHA check (`atomic_sha_guard=false`); the exact branch/default SHA guards were recorded.
- PR #273 is the only active product implementation PR. Gateway GH-020 synchronized it to current main without rewriting history: head `dbd1b00c95e48b450c7d508dbd23588ba3b0193f`, base `fdfe6a48e8d62f778a16f3451d132bf4eab4a6bf`, `behind_by=0`, `mergeable=true`. Exact-head Release Preflight [#49126733711](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49126733711) passed all 11 jobs. No review is submitted; CODEOWNERS names only the PR author, so independent human security review remains the sole merge gate.
- PR #273 adds the pinned profile-driven Ghif build path and hardened validation, but it does not invent or supply Ghif-owned production identifiers, entitlements, runtime API configuration or brand assets. Because it is high-risk supply-chain/build-input code, an independent human security review is required before merge; automated self-review and green CI are not substitutes.
- #3 and #20 remain deferred for physical-device/accessory evidence. #248 remains gated on stable Ghif #174/#175 contracts. #190 remains optional until Remote Vault stable immutable v1. No signing, TestFlight, marketplace submission, physical-device acceptance or product release is implied by these repository changes.


## Historical execution reconciliation — 2026-12-14 (issue #279)

**Verified source baseline:** protected `main` at `cad9629828ddd1348f34b365bff741360d96a86d`. Immediately before this documentation task, the complete live branch inventory contained only `main`; the open-PR inventory was empty. There were no non-default branches or open PRs to merge, repair, or delete. The repository has `delete_branch_on_merge=true`, so completed PR branches are removed automatically.

### Work merged since the prior roadmap snapshot

- PR #273, `feat(ghif): add pinned iOS profile consumer`, merged at `5f559d87d65b92d36023b5447a59c031c1323141` on 2026-12-13. It is no longer an active review gate or branch. Its hardened pinned-profile build consumer does not provide Ghif-owned production identifiers, entitlements, runtime API configuration or real brand assets.
- PR #276, the follow-up roadmap reconciliation, merged at `97c8ac000fbe4405670837a3a020435264a2882c`.
- Subsequent mainline commits `5f559d8`, `53551a0` and `cad9629` added the pinned Ghif profile consumer, opt-in bounded mobile telemetry queue, and OTP/session/device client. The OTP client includes Keychain-backed rotating credentials, stable installation identity, strict response validation, redirect/cache protections, account-isolated refresh handling and deterministic tests. Telemetry remains opt-in, allowlisted and bounded.

### Remaining product boundaries

- **Local Companion:** remains the primary offline import/library/playback/export/delete/retention/recovery product. Ghif, Remote Vault, AWS, Twilio and network access must remain optional.
- **Ghif integration (#247/#248):** the auth/device API is stable `1.0.0` at Ghif PR #291's immutable commit `bd7773158754db477eca896da1f47b0eb8ffbf02`; iOS PR #278 implements the adapter and PR #285 pins the package documentation. Ghif #175 telemetry remains draft `1.0.0-draft.1`; iOS sender PR #281 is merged and app-lifecycle PR #284 remains under exact-head CI. Production branding/identifiers remain Ghif-owned inputs. Do not invent routes, event properties, retention semantics or KPI definitions. Push-token lifecycle must wait for a documented backend contract.
- **Remote Vault (#190):** remains deferred until the independent contract publishes stable immutable v1 and the client is re-pinned and revalidated against that exact release. Draft.7 conformance is not stable-v1 acceptance.
- **Native SIM/accessory:** #18/#3/#20 remain evidence-only/deferred until repeatable two-way physical-device tests pass for exact device, iOS, carrier, plan, SIM, network and accessory tuples. No native Phone.app audio interception or universal SIM recorder claim is supported.
- **App-owned VoIP/Conference:** remains distinct from native SIM capture. No live Twilio/PSTN acceptance, AWS deployment, credential rotation in production or provider-side deletion is inferred from CI.
- **Distribution:** an unsigned archive is not a signed IPA, TestFlight upload or marketplace approval. No product release/tag is implied by the Xcode marketing version.

### Exact-head CI evidence and outstanding verification

Release Preflight run [#49146420372](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49146420372) ran on exact current main SHA `cad9629828ddd1348f34b365bff741360d96a86d`. The iPhone 16 simulator XCTest job passed; the iPhone 16 Pro matrix job was cancelled before execution. Swift core, repository policy, Terraform validation, PostgreSQL 16/17 and audio-analyzer jobs completed successfully (unrelated suites were path-classified/skipped). The overall workflow conclusion is therefore not a full pass. Do not treat the cancelled iPhone 16 Pro job or skipped suites as passing evidence; obtain a complete exact-SHA Release Preflight run before using this SHA as a full release-gate pass.

No protected default branch was rewritten, no required check was bypassed, no release was published, and no physical-device, live-provider, legal, signing or marketplace acceptance was fabricated.


### Mobile telemetry contract clarification — 2026-12-14

The Ghif telemetry backend publishes `docs/contracts/MOBILE_TELEMETRY_V1.yaml` and `MOBILE_TELEMETRY_EVENT_V1.schema.json` at `1.0.0-draft.1`; `POST /v1/telemetry/events` and operator-only KPI reporting are implemented, with bounded batches, server-derived account/device identity, idempotency, privacy allowlists, retention/deletion and analytics-outage isolation. Android's authenticated queue/batch sender (Android PR #289) and iOS's sender (iOS PR #281) are merged, but both remain manual/opt-in and isolated from recording/import. Ghif #175 remains open for stable telemetry promotion and exact-version consumer pinning.

The iOS `GhifMobileClient` package includes an opt-in, disk-backed, bounded telemetry queue and the authenticated one-batch sender merged in PR #281 at `9cb6af22b34002cda1fe245a0fb352130be727cc`. The sender validates exact event-ID receipts before queue acknowledgement and applies bounded retry for 429/transient failures. PR #284 adds Ghif-only account settings and app-foreground delivery with explicit opt-in, session-scoped queue binding and offline-safe opt-out; its exact-head CI is pending. The auth/device client is pinned to stable API `1.0.0`; telemetry remains pinned to draft `1.0.0-draft.1`. Neither contract pin implies production activation or stable telemetry conformance.


## Historical execution reconciliation — 2026-12-14 after PR #281

**Verified main baseline:** `9cb6af22b34002cda1fe245a0fb352130be727cc`. PR [#281](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/281), `feat(telemetry): add authenticated iOS batch sender`, merged into protected `main` at this SHA. Its exact-head Release Preflight [#49256102581](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49256102581) completed successfully with all 11 jobs, including both iPhone 16 and iPhone 16 Pro XCTest matrix jobs. The post-merge push workflow [#49266178248](https://github.com/mojtaba-arvin/ios-sim-call-recorder/actions/runs/49266178248) was queued at the time of this reconciliation; its result must be checked independently.

### Delivered by PR #281

- Authenticated `POST /v1/telemetry/events` against the pinned Ghif mobile telemetry draft.
- Strict receipt validation: accepted/duplicate counts and dispositions must agree, event IDs must be unique, and every submitted event must be acknowledged exactly once before queue acknowledgement.
- An explicit one-batch `GhifTelemetrySyncCoordinator`; events remain queued on authentication/client failures, rate limits and transient failures receive bounded retry behavior.
- Deterministic tests cover authenticated request shape, privacy-safe payload, mismatched receipt rejection, queue acknowledgement and 429 retry retention.
- Sender remains opt-in and is not started from recording/import flows. It targets Ghif `1.0.0-draft.1`, not a stable production contract.

### Remaining Ghif integration work

- #248 remains open. The app-lifecycle wiring is implemented in PR #284 and awaits exact-head Release Preflight on both iPhone simulators. It binds the queue to the authenticated session, flushes at most one bounded batch on app activation, supports offline opt-out and never starts from recording/import operations. Keep the sender off by default.
- Ghif #174's auth/device API is stable `1.0.0`; iOS's immutable pin update is in PR #285. Ghif #175 telemetry remains draft `1.0.0-draft.1` and needs stable promotion plus exact-version consumer acceptance. Do not claim stable telemetry conformance or enable production telemetry.
- APNs registration remains separately gated on a documented backend contract. Remote Vault remains independent and deferred on stable immutable v1.
- #247 still needs Ghif-owned production identifiers, entitlements/namespaces and real brand assets. Do not invent owner-owned values.

### Branch-lifecycle result

The current live inventory contains protected `main` plus the two active PR heads: #284 (`feat/issue-282-ghif-telemetry-lifecycle`) and #285 (`docs/issue-248-pin-ghif-stable-api-v1`). PR #281 and PR #283 heads were removed after merge by branch auto-deletion. The issue-linked documentation branch has four unique commits and is preserved in PR #285. A stale-SHA GH-005 delete request was rejected safely; no ref was deleted. No orphan branch remains.

### Product and acceptance boundaries

The offline Local Companion remains independent of Ghif, Remote Vault, AWS, Twilio and network access. Native SIM/accessory claims still require exact physical-device evidence; app-owned VoIP remains distinct from native SIM capture. No physical-device acceptance, signed IPA, TestFlight, marketplace approval, live provider call, paid deployment or public product release is implied by the merged software or CI.

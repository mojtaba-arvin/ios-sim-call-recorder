# iOS product direction and delivery plan (2026-12)

**Status:** the repository contains a local SwiftUI audio-import/library companion and a separately implemented app-owned Twilio Conference backend. It is not a production-ready universal SIM-call recorder. This document is a current decision addendum to the [executable engineering roadmap](../engineering/executable-product-roadmap.md) and [release blockers roadmap](../release/next-execution-roadmap.md).

## Product separation

Treat the repository as three separate tracks with explicit gates:

1. **Current local companion app — primary product track.** User-mediated audio import, app-private library, playback/seeking, share/export, delete, retention and recovery. This is the capability that can be built, tested and distributed without AWS or Twilio.
2. **App-owned VoIP/Conference backend — optional service track.** The backend can originate two provider call legs with affirmative consent and record its own conference. This is not capture of an existing native Phone.app/SIM call. No live Twilio account acceptance or production cloud deployment is established.
3. **Native SIM-call / accessory research — deferred feasibility track.** Carrier merge, HFP and non-HFP hardware require exact physical-device evidence and lawful consent. They must not block honest release of the local companion and must not be presented as working call recording.

## Current evidence snapshot (2026-12-02)

- The README's capability boundary remains authoritative: the app imports audio supplied by the user; it does not read Phone.app private storage or intercept native live call audio.
- No physical iPhone/carrier capture route is certified.
- The Twilio implementation is an app-owned outbound conference flow, not proof of SIM-call merge. CI uses fakes/synthetic media; no live account calls are claimed.
- AWS Terraform/deployment sources exist but have not been applied. Do not provision staging or incur costs without owner-approved account, region, budget, DNS/certificate and teardown controls.
- [#168](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/168) is the app-only signed IPA path. It does not need AWS/Twilio credentials; physical iPhone install remains an owner-controlled acceptance step.
- [#170](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/170) is separate marketplace packaging; confirm current SibApp/Sibche publisher requirements before implementing variants.
- [#149](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/149) remains open for operational credential-rotation acceptance. Documentation-only [PR #189](https://github.com/mojtaba-arvin/ios-sim-call-recorder/pull/189) extracts the runbook from a stale composite branch; its normal merge attempt was rejected because 8 required status checks were still expected. Do not bypass branch protection.
- [#187](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/187) owns the full retained-branch audit. All 31 non-main branches compared in this review are divergent and contain commits not on main; preserve them until each unique change has a written disposition.
- [#190](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/190) tracks optional provider-neutral Remote Vault sync, not started.

## Delivery roadmap

### I0 — Stabilize and distribute the local companion

- Keep Swift core and UI focused on import, validation, private library, playback, export/share, delete, retention and recovery.
- Preserve file integrity, streaming hash, atomic catalog updates, protection, accessibility, interruption/route handling and privacy-safe diagnostics.
- Complete #168's manually triggered macOS archive/IPA workflow with secret-safe signing preflight and provenance.
- Verify installation on a physical iPhone before claiming device installation acceptance.
- Handle #170 only after verifying the current marketplace packaging and signing requirements independently.

**Exit:** a signed installable app artifact and documented local companion feature set, with no native SIM recording claim.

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
| #168, #170 | Local companion distribution | Active; #168 first, #170 follows verified marketplace requirements |
| #149 | Backend security | Keep open; #189 docs PR needs required checks; live rotation is still external |
| #150 | Backend operations | Deferred; reconcile two branch variants in #187 |
| #121, #122, #123 | Twilio/AWS staging | Deferred and owner-gated; no spend/provisioning |
| #18, #2 | Native SIM merge/bridge | Research deferred; #2 blocked by #18 and #48 |
| #3, #20 | Accessory research | Separate optional tracks, no compatibility claims |
| #127, #48 | Market/carrier validation | Research gate for any native SIM product proposition |
| #187 | Git branch reconciliation | Active audit; preserve all divergent refs until disposition |
| #190 | Remote Vault client | Planned after independent contract v1 |

## Branch and change policy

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

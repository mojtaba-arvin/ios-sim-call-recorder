# ADR-0003: Define the app-owned VoIP product mode

- Status: Proposed product/architecture boundary; implementation and market selection are not authorized by this decision.
- Date: 2026-11-30
- Related: Issue #5; product/legal gate Issue #48; pathway inventory [recording-pathways.md](../research/recording-pathways.md); Twilio consent ordering [ADR-0002](adr-0002-twilio-recording-consent-order.md).

## Context

The companion/import application does not intercept Apple's Phone app audio. The existing Twilio Conference backend is an app-owned outbound PSTN workflow: the service calls two participants, collects consent and records its own conference. It is not an in-app VoIP client and it does not record an already-running native SIM call.

An app-owned VoIP mode is a separate calling product. The user must place or receive the call through an app-controlled media path. CallKit may integrate the app's calls with system calling UI, but it does not grant access to native Phone.app audio. The product must make this distinction visible before a user starts a call.

## Decision and product boundary

1. Treat app-owned VoIP as a distinct pathway and product proposition, not a fallback switch that silently records a native cellular call.
2. The app owns call setup, participant identity, media routing, recording state, consent evidence and call termination for this pathway.
3. Do not select a production media provider or commit to a launch market in this ADR. Compare provider SDK, PSTN gateway, regional number availability, data residency, pricing, reliability and distribution constraints only after Issue #48 identifies a validated segment and jurisdiction.
4. Keep the existing Twilio outbound Conference adapter separate. It can inform backend consent, callback and media controls, but its two outbound PSTN legs are not an iOS in-app VoIP SDK implementation.
5. The initial supported-platform target is iOS only. Android, browser calling, desktop clients, PSTN/native-SIM recording and carrier merge are explicitly out of scope until separate product decisions and evidence exist.
6. No call may enter a recording-enabled media state until every expected human participant has completed the configured disclosure and affirmative-consent step. If identity, consent, provider state or recording configuration is uncertain, fail closed: do not start recording and offer an unrecorded call only if the product/legal policy explicitly permits it.

## User-visible lifecycle

The UI and backend must use the same authoritative state progression:

1. **Draft** — caller selects an eligible contact/number and sees that this is an app-owned internet/PSTN call, not a native Phone call.
2. **Preflight** — validate account, network, provider availability, jurisdiction policy, participant eligibility and recording configuration. Explain any expected charges and supported regions.
3. **Inviting** — establish authenticated call intents and resolve the intended human participants. A phone number alone is a routing address, not proof of a person's identity.
4. **Disclosure** — before recording, each participant receives clear notice identifying the recording controller, purpose, storage/retention summary and how to decline.
5. **Consent pending** — collect an affirmative, participant-specific action through a trusted channel. Record the policy/version, participant reference, method, timestamp and outcome. Silence, timeout, generic call answer, caller assertion or a beep alone is not consent.
6. **Connecting** — join only participants whose identity and consent state satisfy the policy. Configure recording from the first media join when required by the provider contract.
7. **Active** — expose an unambiguous recording indicator and an accessible stop/end action. Handle pause/resume only when the provider and policy explicitly support it.
8. **Finalizing** — stop media, await terminal provider callbacks, retrieve the artifact through an authenticated path and verify format, duration and required channel activity.
9. **Completed** — publish a recording only after media validation, tenant authorization and metadata persistence succeed. Otherwise use a degraded/failed state and do not imply a verified recording.
10. **Cancelled / Declined / Unavailable / Interrupted / Failed** — persist a reason code, stop or cancel outstanding provider resources idempotently, and ensure no recording is exposed when the consent gate was not satisfied.

A reconnect or participant replacement returns to preflight/disclosure for the new participant. Consent from a previous participant or previous call is never inherited.

## Identity and consent contract

- Bind each participant to an authenticated app account where available, and separately retain the normalized dial destination as a protected routing attribute.
- Distinguish the initiating account, intended human participant, provider call leg and provider media participant. Never infer that a device/account owner is necessarily the person speaking.
- Require a trusted provider callback or in-app authenticated confirmation tied to a single-use call/session nonce. Validate signature, account scope, event ordering, replay protection and idempotency.
- Persist consent as an immutable event with session ID, opaque participant ID, disclosure/policy version, consent method, timestamp and provider correlation reference. Do not store raw DTMF, phone numbers or full webhook payloads in ordinary logs.
- Decline, timeout, ambiguous identity, callback mismatch, replay, provider error or lost consent state must prevent recording. No fallback may silently enable recording.
- Re-consent after a material change to participants, purpose, recording mode or disclosure policy.

## Provider and media architecture

Keep provider-specific code behind ports so that the product lifecycle is not coupled to one SDK:

- **iOS calling adapter:** provider Voice SDK or another reviewed public calling framework; owns microphone permission, audio-session coordination, route changes, interruptions and CallKit integration where appropriate.
- **Call orchestration API:** authenticated tenant-scoped commands for create, accept, decline, cancel, end and status; idempotency keys and optimistic concurrency prevent duplicate legs.
- **Identity/consent service:** validates participant identity evidence and stores immutable consent events before authorizing a recording-enabled join.
- **Media control adapter:** declares provider capabilities for recording start, pause/resume, stop, channel semantics and callback guarantees. Unsupported operations are rejected before side effects.
- **Webhook ingress/reconciler:** authenticates signatures and account identity, applies replay-safe state transitions, and reconciles ambiguous creates rather than blindly retrying.
- **Recording pipeline:** retrieves only authorized artifacts, validates media structure and duration, checks each required channel independently, encrypts at rest and binds artifacts to tenant/session authorization.
- **Retention service:** enforces configured retention, authenticated export/deletion and provider-plus-object-store deletion verification. Audit metadata must not contain media content or personal call details.

Provider selection remains open. A provider must demonstrate supported iOS SDK lifecycle, required country/number availability, consent-safe recording controls, signed callbacks, media retrieval/deletion, data residency, security posture and acceptable unit economics before adoption.

## Failure and degraded behavior

| Failure | Required behavior |
|---|---|
| Microphone permission denied or revoked | Do not connect a media path requiring the microphone; explain the limitation |
| Network loss before consent | Cancel pending legs; no recording |
| Participant declines or does not respond | Do not add that participant to a recording-enabled call; terminate or offer a separately approved unrecorded flow |
| Provider create/join timeout | Reconcile by idempotency/correlation key before retry; never create duplicate billable legs blindly |
| Signature/account/nonce mismatch | Reject callback, emit redacted security event, keep session non-complete |
| Recording configuration unavailable | Fail closed before media join |
| App suspension, route change or audio interruption | Transition to interrupted/degraded, reconcile provider state, and never claim continuity without media evidence |
| Missing, malformed or one-sided media | Do not publish a completed recording; retain only bounded diagnostic metadata |
| Deletion failure | Keep deletion pending, retry idempotently and alert operators; do not report deletion complete |

## Privacy, safety and release gates

- No silent recording, private iOS APIs, jailbreak dependency or Phone.app audio interception.
- Obtain jurisdiction-specific legal/privacy review of the exact disclosure, consent, call recording, retention, export and deletion flow before release.
- Review App Store requirements and the applicable Apple calling/audio-session APIs for the chosen SDK and supported OS versions.
- Keep provider credentials in an approved secret store. Redact phone numbers, tokens, signed URLs and webhook payloads from logs and artifacts.
- Keep live PSTN operations disabled by default; require an explicit staging environment, owner authorization, bounded budget and consenting test participants.
- CI must use fakes/synthetic media only. Simulator tests do not establish radio, carrier, network or live-provider behavior.
- Do not claim market demand, provider certification, legal approval or production support until the corresponding evidence exists.

## Acceptance and follow-up

This ADR completes the technical product-boundary and architecture-definition portion of Issue #5. It does not complete:
- selection of a validated customer segment, launch jurisdiction or commercial proposition;
- provider SDK selection, implementation or live-call acceptance;
- written jurisdiction-specific legal/privacy review and App Store review;
- physical-device, network and live-provider reliability evidence.

The customer, commercial and legal go/no-go evidence belongs to Issue #48. Provider SDK selection and implementation should be opened as a new implementation issue only after that product gate selects app-owned VoIP as the validated proposition. Issue #5 may close when this ADR is merged. Product selection, launch jurisdiction, legal/privacy review, App Store go/no-go and any provider SDK implementation remain independent follow-up work under Issue #48 (and a separately scoped implementation issue only if VoIP is selected).

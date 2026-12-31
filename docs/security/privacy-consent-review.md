# Privacy and consent engineering review

**Review status:** engineering design review updated 2026-12-31 for telemetry consent and persisted outbox minimization. This is not jurisdiction-specific legal advice, a DPIA, App Store approval or evidence that any live capture flow is lawful.

## Product modes and data boundaries

| Mode | Data the app/backend handles | Recording source | Consent boundary |
|---|---|---|---|
| Native-call companion/import | User-selected audio file, opaque catalog ID, duration, size, import date | User obtains and exports the file through an OS-supported or external route | Importing does not prove the source recording was lawful or consented |
| Native SIM-call merge experiment | Opaque session refs and physical-device evidence | Existing SIM call plus carrier add-call/merge, if supported | Not validated; a merged PSTN leg may mix speakers and prevent reliable participant attribution |
| App-owned Twilio Conference | Opaque session/participant refs, consent evidence, provider IDs and recording | Two outbound Twilio participant calls and provider Conference | Every expected participant must independently consent before a recording-enabled Conference is created |
| App-owned VoIP | App-controlled call legs, consent evidence and provider media | App/provider media pipeline | Separate product mode; preflight disclosure and affirmative consent before recording-enabled joins |
| Accessory/acoustic | Imported artifact and exact accessory/device evidence | External hardware or independent recorder | Consent/indication must be handled by the actual capture workflow, not inferred from import |

These modes must remain distinct in product copy, API contracts and release claims. The implemented Twilio path is an app-owned outbound Conference; it is not native Phone.app audio interception or proof that an existing SIM call can be merged.

## Current data minimization controls

- iOS catalog stores only an opaque UUID, allowlisted container extension, byte count, duration and import timestamp. It does not persist original filename, phone number, contact name, transcript or call content.
- Imported media remains in app-private storage, is excluded from device backup and receives complete file protection. Export is user-initiated.
- The separate, optional RemoteVault draft background-sync queue uses `completeUntilFirstUserAuthentication` for staged copies and excludes them from backup. Sync defaults off; disabling it cancels active transfers and pauses pending jobs but does not delete remote copies. This is an explicit background-transfer tradeoff and remains a production-release gate until the stable-v1 contract, retention behavior and user disclosure are accepted.
- Session API accepts bounded opaque participant references. Responses do not expose provider IDs or participant addresses.
- API bearer credentials are supplied as SHA-256 token digests mapped to tenant IDs; raw bearer tokens are not stored by the authenticator.
- PostgreSQL session reads, cancellation and participant-address provisioning are tenant-scoped.
- Participant addresses are encrypted with AES-256-GCM using tenant and participant reference as associated data. The database stores ciphertext only; the address API returns only a status. Provisioning/replacement/deletion produces a metadata-only audit record.
- Outbox payloads use command-specific scalar allowlists, are defensively copied into immutable mappings, and are validated again by the dispatcher before provider reconciliation/execution. Unsupported types and unknown/nested fields are dead-lettered and their stored payload is cleared before provider I/O. Participant references use a bounded ASCII opaque-identifier grammar (with canonical UUIDs allowed); phone-shaped numeric values are rejected at session, webhook and outbox boundaries. The only participant data carried is this validated opaque reference, never phone numbers, provider credentials, media URLs or transcripts.
- Telemetry consent uses a monotonic generation fence: newer opt-out/sign-out invalidates stale opt-in and flush tasks, and a required live consent predicate is checked after batch selection, at the API transport boundary and again after the network response before local acknowledgement. A response arriving after revocation is never acknowledged; queue purge failure keeps delivery disabled and fails sign-out closed.
- Twilio webhook ingress verifies the exact configured HTTPS URL and original request body before decoding; event IDs and payload digests are persisted, not raw callback bodies.
- S3 media objects use tenant-derived opaque prefixes, UUID session/media IDs, server-side KMS encryption and short-lived presigned downloads. The caller must authorize the tenant before issuing a URL.
- iOS telemetry is off by default and requires explicit opt-in. The API client requires a live consent predicate; there is no permissive default sender. Its bounded, app-private, backup-excluded queue contains only allowlisted app metadata; it must not contain recordings, phone numbers, contacts, transcripts, filenames or credentials. Opt-out closes the synchronous send fence before queue cleanup, cancels active flushes, and prevents a late response from acknowledging queued events. A monotonic consent-transition generation prevents an older async opt-in from overriding a newer opt-out or sign-out; overlapping transitions serialize on one queue actor. Every later opt-in purges and unbinds the queue before enabling delivery, so pre-consent events cannot cross a consent boundary. If the queue cannot be purged, opt-in fails closed.
- Recording media is downloaded with RequestedChannels=2, structurally validated, and accepted only when both stereo PCM16 channels contain measurable activity. Only two-participant sessions are supported by this mapping.

## Consent invariants

1. The app never captures native Phone.app audio through private APIs or implies CallKit grants that access.
2. An imported audio file is not proof of two-party consent or legal provenance.
3. A participant join is forbidden until durable affirmative consent evidence exists for that exact opaque participant reference.
4. A recording-enabled app-owned Twilio Conference is created only after every expected participant has passed the pre-join DTMF consent gate.
5. Only DTMF 1 is affirmative. A non-affirmative entered digit is an explicit decline; empty Gather and busy/failed/no-answer/canceled outcomes are participant unavailability. Generic `CallStatus=completed` is informational, not a consent decision, because it can race with the authoritative Gather callback. All outcomes fail closed: no Conference is created without durable affirmative consent from every participant.
6. A decline or API cancellation dead-letters pending consent requests, prevents new consent dialing and queues cancellation of mapped outstanding consent calls.
7. A beep, initiator checkbox, webhook join event or a merged PSTN leg is not by itself proof that every human participant consented.
8. If participant identity, consent, signature, event ordering or provider state is uncertain, the operation fails closed or is held for reconciliation.
9. A session is marked COMPLETED only after a completed recording is retrieved, two-channel validation passes and encrypted object storage succeeds. Rejected media results in DEGRADED.
10. Media deletion is not complete until both the Twilio recording and S3 object have been deleted.
11. Telemetry consent is separate from recording consent. Telemetry is off by default; opt-out disables delivery and discards queued events; any later opt-in starts from an empty, unbound queue. Failure to clear the queue fails closed.

## Required legal/product decisions before launch

- Select one launch jurisdiction and define whether the user is acting as consumer, professional, employer or processor/controller.
- Obtain counsel review of recording law, notice timing, affirmative consent, cross-border transfer, data residency, employee monitoring, retention, deletion and evidentiary requirements.
- Define controller/processor roles and vendor DPAs for provider, cloud, object storage and support systems.
- Set a lawful basis and purpose limitation for each data category. Do not treat consent to record as consent to cloud storage, transcription, AI analysis or onward sharing.
- Define retention periods separately for local imports, provider-side recordings, object storage, consent evidence, audit events and backups.
- Provide user access/export/deletion and an operational process for deletion from provider copies, object versions, replicas and backups.
- Complete App Store privacy questionnaire and labels from the final app binary, manifests and actual SDK/network behavior.
- Ensure every capture flow presents a clear recording indication and meaningful unsupported/failure state.

## Release blockers

- No live Twilio account call, dual-channel recording or deletion has been verified.
- No physical native-SIM merge test or independent remote-party identity proof exists.
- No completed DPIA, legal opinion or launch-market approval.
- AWS Terraform and deployment workflow exist but no cloud environment, secret rotation or monitoring has been provisioned.
- No paid pilot, customer interviews, final App Store privacy-label submission or signed distribution build is complete.

**Decision:** current engineering controls are a privacy-by-design foundation, not a statement that the product is legally compliant or ready to record real calls. Keep TWILIO_ENABLED=false until all gates applicable to the selected product mode and launch jurisdiction are closed with evidence.

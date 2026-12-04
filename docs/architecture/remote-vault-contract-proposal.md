# Remote Vault contract proposal

**Status:** consumer-side proposal for independent contract review; not a published or implemented API.
**Owner:** Remote Vault contract maintainers (to be assigned outside this iOS application repository).
**Scope:** optional backup/synchronization of user-selected audio already stored in the local Audio Vault.

This document makes the client requirements concrete so a separately versioned Remote Vault Contract can be designed and tested independently. It is not a Ghif API specification, does not authorize a server implementation, and must not be treated as a stable wire contract until its own repository publishes a versioned schema and conformance suite.

## 1. Non-negotiable boundaries

- Local import, catalog, playback, export, retention and deletion continue to work with sync disabled, offline, signed out or when the remote service is unavailable.
- Sync is explicit opt-in. The app must explain what is uploaded, the destination account, retention behavior and how to stop sync before the first transfer.
- The iOS client depends only on this provider-neutral contract. It must not import Ghif packages, use Ghif route names, mirror Ghif database models or infer server behavior from a Ghif deployment.
- Audio bytes, file names, caller identity, phone numbers, transcripts and participant details are excluded from logs and analytics.
- The local original is never removed because an upload was queued, accepted, partially transferred or timed out. Local deletion after remote commit is a separate user action governed by the local retention policy.
- No silent background upload before opt-in; background transfers must remain revocable and observable in the app.

## 2. Versioning and transport

- The independent contract repository publishes immutable semantic versions and machine-readable OpenAPI plus JSON Schemas.
- HTTP API paths are versioned (for example, `/v1`). A server advertises supported contract versions and required client capabilities during session creation.
- Additive optional response fields are compatible. Removing/renaming fields, changing required semantics, changing digest algorithms or changing state transitions requires a new major API version.
- Requests and responses use UTF-8 JSON except for explicitly defined binary upload bodies. Timestamps are RFC 3339 UTC.
- Every response carries a request correlation identifier. The server must not echo credentials or signed media URLs into diagnostic error text.
- The contract defines explicit request, connection and upload timeouts; clients use bounded retries with exponential backoff and jitter and honor `Retry-After`.

## 3. Identity, sessions and device registration

The service owns identity and authorization. The iOS app receives opaque credentials and treats them as secrets.

Required operations:

1. Create a session using the service's independently documented sign-in flow.
2. Refresh a session without re-entering credentials while the refresh grant remains valid.
3. Revoke the current session and all sessions for an account when explicitly requested.
4. Register, list, rename and revoke a device.
5. Query the current account's effective storage quota and retention policy.

A session response exposes only stable opaque identifiers, expiry timestamps, granted scopes and supported contract versions. Access tokens are short-lived; refresh credentials are stored in the iOS Keychain with device-only accessibility where supported. The contract must define refresh-token rotation and replay detection. A revoked device/session must not start new uploads, and outstanding upload sessions must become unusable after the server's documented revocation propagation bound.

Minimum scopes are `vault:read`, `vault:write`, `vault:delete` and `devices:manage`. The client requests only the scopes required for the selected operation. The server authorizes every object operation against the authenticated account; client-supplied account or tenant identifiers are never authorization evidence.

## 4. Recording metadata resource

The remote resource is a backup object, not a call record. It contains only user-selected audio and the minimum metadata required to list, verify and restore it.

Required fields:

- `recording_id`: opaque server-generated identifier.
- `client_recording_id`: stable random UUID generated locally and reused across retries.
- `device_id`: opaque registered-device identifier.
- `media_type`: validated media type from the supported import set.
- `byte_length`: positive integer, bounded by the advertised maximum object size.
- `duration_ms`: non-negative integer measured by the local import pipeline.
- `sha256`: lowercase hexadecimal SHA-256 digest of the exact uploaded bytes.
- `created_at`: RFC 3339 UTC timestamp for the local recording/import event, clearly distinguished from server receipt time.
- `uploaded_at`: server-assigned timestamp.
- `retention`: effective policy identifier and expiry timestamp or explicit no-expiry value.

Optional user-visible title/label must be user-authored, length-bounded and treated as untrusted text. Do not upload original file paths, EXIF/location data, call participants, phone numbers, contact names, transcripts, consent assertions or inferred call metadata. The contract must document how unknown legacy provenance is represented; the client must not manufacture a source category.

List APIs return opaque pagination cursors, stable ordering and deletion state. The server must not expose another account's objects through guessed IDs or cursor manipulation.

## 5. Resumable upload protocol

Upload is a three-stage transaction:

1. **Create upload:** client sends `client_recording_id`, media type, byte length, SHA-256 and the minimal metadata. An idempotency key is mandatory.
2. **Transfer bytes:** server returns an opaque upload ID, an expiry, maximum chunk size and the next expected byte offset. The client transfers bounded chunks and resumes only from a server-confirmed offset. Each chunk is bound to the upload ID and offset; out-of-order or overlapping writes are rejected.
3. **Commit:** client requests finalization. The server verifies exact byte length and SHA-256 before making the object visible in the account catalog. A mismatch fails closed and leaves no visible recording.

The create and commit operations are idempotent for the same authenticated account, idempotency key and request body. Reusing a key with a different body returns a conflict. The server returns the canonical committed object only after durable media and metadata commit. A transport success or HTTP 202 is not proof of commit.

The client retains the local source until it receives a committed object whose digest and byte length match the local source. It may retry an interrupted transfer after re-authentication, provided the server confirms the upload session is still valid. Expired or abandoned upload sessions are garbage-collected under a documented bounded cleanup period.

## 6. Integrity, deduplication and conflict semantics

- SHA-256 is computed over the exact stored media bytes; no transcoding or normalization occurs in the backup path.
- The server verifies the digest independently and returns the verified digest and byte length on commit and restore.
- A digest match does not imply cross-account deduplication or permit cross-account existence disclosure.
- Duplicate `client_recording_id` plus identical content returns the original committed resource; the same ID with different content returns a conflict.
- A hash mismatch, truncated upload, unsupported media type or quota violation must never create a visible partial object.
- The client validates downloaded byte length and digest before importing the restored object through the existing local `RecordingImportService`.

## 7. Retention and deletion

- The server advertises its default and maximum retention choices before sync is enabled.
- Retention is evaluated server-side and is visible in the object metadata; the client must not infer that local retention automatically controls remote retention.
- Explicit remote deletion is idempotent. The API returns a deletion receipt with an opaque object ID, request time and effective deletion status.
- Deletion must cover media, metadata, derived copies, replicas and restore eligibility according to the published deletion SLA. Backups that cannot be synchronously purged must be described with a bounded expiry deadline.
- Account deletion and device revocation have explicit bulk semantics and must not leave orphaned user-accessible objects.
- A failed or uncertain remote delete is shown as pending/failed; the app must not claim completion or silently remove the only local copy.
- Retention-policy changes state whether they apply prospectively or retroactively and how existing objects are reconciled.

## 8. Quota, rate limits and error model

The service exposes current usage, quota, maximum object size, allowed media types, per-operation rate limits and retry guidance. Quota is checked before accepting an upload and again at commit.

Stable machine-readable error codes include:

- `authentication_required`, `session_expired`, `session_revoked`
- `permission_denied`, `device_revoked`
- `unsupported_contract_version`, `capability_required`
- `unsupported_media_type`, `object_too_large`, `quota_exceeded`
- `upload_offset_conflict`, `upload_expired`, `integrity_mismatch`
- `idempotency_conflict`, `object_not_found`, `retention_conflict`
- `rate_limited`, `temporarily_unavailable`

Errors include a safe message, stable code, retryability, optional `Retry-After`, request ID and field-level validation details where safe. They never contain SQL, stack traces, storage keys, internal hostnames, credentials, phone numbers or another account's data.

## 9. Client state machine

Each local-to-remote object follows an explicit state machine:

`local_only → queued → upload_created → transferring → verifying → committed`

Recoverable states include `paused`, `auth_required`, `retry_wait` and `quota_blocked`. Terminal or user-action states include `rejected`, `integrity_failed`, `cancelled` and `remote_deleted`.

- State changes are persisted locally before scheduling the next background operation.
- Cancellation stops future transfer work and revokes the remote upload session when supported; it never deletes the local original.
- On relaunch, the client reconciles each nonterminal upload with the server before resuming.
- A server commit that succeeded while the client lost the response is recovered by idempotency key or `client_recording_id`, not by creating another object.
- The UI distinguishes local availability from remote backup state.

## 10. Independent conformance suite

The contract repository must ship provider-neutral fixtures and executable conformance tests for:

- session expiry, refresh rotation, replay detection, logout and device revocation
- cross-account object access denial and guessed-ID/cursor isolation
- upload interruption at every chunk boundary, offset conflict and expiry
- idempotent create/commit after lost responses and conflicting idempotency-key reuse
- digest mismatch, byte-length mismatch, malformed/truncated media and unsupported type
- quota boundary, maximum object size, rate limiting and `Retry-After`
- retention update, explicit deletion, uncertain deletion and account deletion
- restore digest verification and compatibility across supported contract versions
- safe error bodies and absence of credentials, participant data and storage internals in logs

The iOS client must pass the published mock-server conformance suite. The server implementation (including any Ghif adapter) must pass the same contract suite without requiring client-specific routes or database knowledge. The independent contract release, schema version, test-suite version and implementation commit are recorded separately.

## 11. Decisions required before contract v1

The independent contract maintainers must explicitly decide and publish:

- identity provider and sign-in mechanism
- session lifetime, refresh rotation, device binding and revocation SLA
- object maximum size, chunk size, upload expiry and abandoned-upload cleanup
- supported media types and whether the service stores original bytes only
- quota model, billing behavior and rate-limit policy
- default retention, deletion SLA, backup expiry and account deletion semantics
- metadata minimization and whether user-authored labels are supported
- regional storage/data residency and encryption/key ownership
- compatibility policy, version lifecycle and conformance-suite ownership

Until these decisions are approved and a separately versioned contract is published, this proposal does not authorize implementation of a production Remote Vault client or server.

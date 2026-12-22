# Ghif Mobile Client

This package contains optional Ghif mobile API adapters and a privacy-minimized telemetry queue. It is intentionally separate from `CallRecorderCore`, the recording library, and `RemoteVaultClient`. Nothing in this package is called by the offline recording/import path unless an app integration explicitly opts in.

## Contract pin

The implementation follows Ghif's client API and mobile telemetry contracts at repository `mojtaba-arvin/ghif`, immutable source commit `80f78050beb83106b81dbf93b3643e326742db3c`:

- `docs/contracts/MOBILE_CLIENT_API_V1.yaml` — stable `1.0.0`, including resumable recording uploads, processing status and transcript result retrieval (contract blob `982aafce8cfd4b8566c0c32f4d439de5adb6f66f`)
- `tests/fixtures/mobile-client-api-v1.json` — shared auth/device/recording fixtures (source blob `b01dc58902f86d703d39277defa3ec79b204323b`)
- `docs/contracts/MOBILE_TELEMETRY_V1.yaml` — stable `1.0.0` (contract blob `6dd91e023518b7799c9d2bc12e7f94a73290188e`)
- `docs/contracts/MOBILE_TELEMETRY_EVENT_V1.schema.json` — stable event schema (blob `5477be0fd50f87e1498964d9ffa493d2994fbd2a`)

The auth/device/recording and telemetry API contracts are stable and version-pinned. Ghif #175 remains open for exact-version consumer conformance and deployment qualification; this documentation pin does not imply production telemetry activation. The API origin is operator-supplied; this package has no baked-in production host. Debug builds may use HTTP only for simulator loopback (`localhost`, `127.0.0.1`, or `::1`); release builds require HTTPS.

## Authentication and devices

- OTP request/verify, one-time refresh rotation, current-session inspection, logout, device list/register/revoke use only documented `/v1` routes.
- OTP phone and code are sent only in HTTPS request bodies, never URLs or logs.
- Access and refresh tokens are stored through `KeychainGhifCredentialStore` as non-synchronizable, device-only Keychain data. Tokens are not returned from `verifyOTP`.
- Concurrent expired-session requests share one refresh operation; a consumed refresh token is never retried after another request has rotated it.
- Logout clears local credentials even if remote revocation fails; the thrown error means remote revocation could not be confirmed.
- The installation ID is a random UUID persisted in Keychain. No IMEI, serial number, advertising ID, phone number, or other hardware identifier is read.
- The HTTP transport uses HTTPS-only origins, an ephemeral non-caching/no-cookie session, and rejects redirects to prevent forwarding OTPs or tokens.

## Upload resource and storage bounds

- Upload-session metadata is validated before arithmetic or part requests. The iOS client accepts part sizes from 16 bytes through 16 MiB and at most 1,024 parts, even if a server response advertises larger values.
- The 16 MiB part ceiling matches the request-body limit; the 1,024-part ceiling bounds request amplification for the 512 MiB maximum recording.
- The Ghif retry directory and queued WAV copies use complete file protection and are excluded from device backups.
- A failed file copy removes its partial destination; an interrupted upload retains only the protected retry copy and resumes from server-confirmed part receipts.

## Telemetry queue guarantees

- Disabled unless the caller explicitly constructs it with `enabled: true`.
- Maximum 500 events, 1 MiB queued event payload, seven-day event age.
- Maximum 50 events and 64 KiB per batch.
- Bounded exponential retry with jitter and a 15-minute maximum delay.
- Oldest events are dropped on overflow and the local drop count is observable.
- Events remain bound to the account that queued them. Account switching is rejected unless the caller explicitly discards the previous account's queue; logout requires an explicit discard when events remain.
- Event payloads exclude account/device IDs, phone numbers, media references, call content, credentials, and arbitrary free-form properties.

## Scope boundary

The package provides OTP/session/device client primitives, resumable checksummed recording upload and transcript-result retrieval through Ghif, a local telemetry queue, an explicit authenticated one-batch sender, and a sync coordinator. Recording upload uses only Ghif's versioned API; the mobile client has no VoxPipe URL, credentials, or direct service dependency. The sender is never started automatically: app integration must opt in, bind the authenticated account, and invoke one bounded flush from its own lifecycle. A batch is removed only after the server receipt acknowledges the exact event IDs; 429 and transient server/transport failures schedule bounded retry. The package does not enable the Ghif feature flag, register APNs, implement account deletion receipts, or enable Remote Vault. The auth/device adapter targets stable Mobile Client API `1.0.0`. The telemetry sender targets stable telemetry contract `1.0.0` and remains opt-in/manual until exact-version consumer conformance and deployment qualification under Ghif #175 are accepted. No production account, phone number, credential, media, or real user telemetry is used.


## Local simulator endpoint

The local product Compose stack publishes only the GHif API on loopback. Build the native Ghif Simulator target with the explicit debug-only exception:

\`\`\`sh
GHIF_API_BASE_URL=http://127.0.0.1:8080 \
GHIF_CLIENT_ID=ghif-local-mobile-client \
GHIF_API_ALLOW_LOCAL_HTTP=true \
scripts/ios/build_ghif_simulator.sh
\`\`\`

The client accepts HTTP only for simulator loopback hosts in Debug builds. Release builds continue to require HTTPS. The app copies selected WAV files into its private retry queue, persists the idempotency key before network work, resumes using server part receipts after relaunch, and displays the transcript fetched from Ghif.

# RemoteVaultClient

An optional Swift package for a provider-neutral remote recording vault. The iOS app integrates it behind a user-controlled opt-in; the existing local import/library/playback/export/delete path remains available without an account or network.

## Security and privacy boundaries

- Sync is disabled by default. Enqueue and resume both fail closed unless the user has opted in.
- Bearer credentials are stored in Keychain using `AfterFirstUnlockThisDeviceOnly`; credentials are never persisted in queue files or logs.
- The queue file uses first-unlock protection and is excluded from device backups; it contains opaque IDs and minimal metadata, not audio or bearer credentials.
- Before scheduling background work, the queue creates a separate app-private audio staging copy with iOS `completeUntilFirstUserAuthentication` file protection and excludes it from device backups. The local library original is not modified.
- Queue metadata stores opaque server IDs, the local recording UUID, the protected staging path, byte count, SHA-256 and minimal recording metadata; bearer credentials and audio bytes are not stored in the queue file.
- The staging source is removed after verified remote completion or cancellation; it is retained only while a job is paused or retryable.
- Upload parts are file-backed `URLSession` background tasks on iOS. The app forwards background-session relaunch callbacks to the uploader.
- Durable queue state is written after each server receipt. On relaunch, the client queries the server and verifies every acknowledged part against the retained local source before skipping it.
- Upload completion is accepted only after the server reports an available recording with the exact byte count and SHA-256. A finalizing response is polled with a bounded wait.
- Local originals are never deleted by this package. Remote completion does not trigger local deletion.
- Deleting a local recording cancels local background tasks and removes its staging copy. While sync is enabled, the client also requests server-side cancellation of an incomplete upload; while sync is off, it performs local cleanup only. A completed remote backup is preserved.
- Disabling sync cancels active background part tasks and pauses future work; it does not silently delete remote recordings or revoke an account/device.
- The client downloads owned, available recordings through the authenticated same-origin content endpoint. It disables redirects, requests one range of at most 8 MiB, verifies each Content-Digest and strong ETag, resumes from an app-private checkpoint, restarts when If-Range detects a changed representation, and verifies final byte count and SHA-256 before making the file available to the app.
- Audio, filenames, tokens and participant details must not be written to telemetry, analytics, crash reports or ordinary logs.

## Current wire adapter status

`DraftRemoteVaultHTTPClient` implements the Remote Vault Contract OpenAPI `1.0.0-draft.7` paths and payloads. That contract is explicitly draft-only. Do not ship a production endpoint integration or claim stable-v1 compatibility until the independent contract is frozen, published and passes conformance against a deployable service. `RemoteVaultAPI` is the compatibility seam for replacing this adapter without changing queue, opt-in, Keychain or app integration.

## App integration

The XcodeGen app includes this local package and a Remote Vault settings screen. The user must enter an HTTPS endpoint, save a bearer credential to Keychain, and explicitly enable sync. Newly imported recordings are then enqueued; existing local recordings are not bulk-uploaded merely by toggling the setting. The app resumes durable pending jobs on launch and foreground activation.

## Restore integration and remaining external gate

The app exposes completed backups from this device's durable upload queue and imports a restored file through the existing audio-validation boundary. The local library original and remote copy are preserved. The resumable partial file and ETag checkpoint remain in app-private Application Support after an interrupted transfer.

The adapter targets draft.7, not a stable release. Keep production sync disabled until the independent contract reaches stable v1 and the target server passes shared live conformance and security acceptance. Simulator/package CI does not prove iOS background scheduling, process termination/relaunch, reboot or lock-state behavior on physical hardware. The client must not add Ghif-specific types, endpoints or storage assumptions.

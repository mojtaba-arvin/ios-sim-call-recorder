# Remote Vault client acceptance

## Automated evidence

The `RemoteVaultClient` package tests run in the macOS Release Preflight job. They cover:
- opt-in defaults to disabled and can be switched off again;
- enqueue fails closed without explicit opt-in;
- a simulated interrupted multi-part transfer resumes from server receipts;
- acknowledged parts are re-read from the local source and their SHA-256 values are verified before being skipped;
- the server's final recording state, byte count and SHA-256 are checked;
- the original local audio file remains present after successful remote completion;
- staged audio copies are removed after success or local deletion, while pending jobs remain resumable.

The app-hosted XCTest workflow compiles the XcodeGen integration, including the Remote Vault settings screen and background-session delegate handoff.

## Runtime behavior

- No remote request is made unless the user enters an HTTPS endpoint, stores a bearer credential in Keychain, and enables the explicit opt-in.
- New recordings imported while sync is enabled are queued. Enabling sync does not silently upload the existing library.
- The queue and upload staging files live under app-private Application Support, use first-unlock protection and are excluded from device backups. A separate audio staging copy and part files use `completeUntilFirstUserAuthentication` protection so iOS background transfer can read them after the first device unlock; the library original keeps its existing protection.
- Staging copies are deleted after verified completion or cancellation. If a local recording is deleted or expires, local tasks and the staged copy are removed. Server-side cancellation is requested only while opt-in is enabled; with sync disabled, cleanup is local-only. A completed remote backup is not silently deleted.
- Uploads use file-backed background URLSession tasks with a stable task description. The app forwards the system background-session completion callback.
- On launch/foreground, the queue queries the same server upload, validates each durable receipt against the retained local source, and continues missing parts.
- A server completion response is accepted only when the recording is `available` and the server-reported size and SHA-256 match the local source.
- Sync never deletes local media. Turning opt-in off cancels active background part tasks and pauses the durable queue; it does not delete remote data or revoke credentials.

## Restore behavior

The client targets Contract `1.0.0-draft.7` and implements authenticated same-origin content download with redirects disabled. Each request is bounded to 8 MiB; every 206 response must match the requested Content-Range, a strong ETag and its RFC 9530 Content-Digest. The app persists the completed byte count and ETag after each durable chunk, resumes after restart, discards old partial bytes when If-Range returns a changed representation, and verifies the final byte count and SHA-256 against recording metadata. A user-visible restore action lists completed backups known to this device and imports them through the existing audio validation pipeline. The local library and remote copy are preserved.

The restore API deliberately rejects unbounded 200 responses and cross-origin redirects. HTTP 401/404/409 and local storage failures leave the original local library unchanged. Interrupted partial files remain private to the configured endpoint and are excluded from device backups.

## Required external gates

The HTTP adapter currently targets Remote Vault Contract `1.0.0-draft.4`, which is not a stable release. Keep production sync disabled until the contract is frozen and a deployable service passes the shared conformance and security gates.

Simulator/package tests do not prove OS scheduling under real device suspension, force-quit, reboot, lock-state file protection or background relaunch. Before claiming physical-device acceptance, test on a real iPhone:
1. Start a large synthetic upload, background the app and lock the device.
2. Allow iOS to suspend the process; confirm upload progress can continue through the background session.
3. Force-quit/relaunch and verify the queue reconciles server receipts without duplicate parts.
4. Disable sync during a multi-part transfer and confirm no subsequent part is scheduled.
5. Interrupt network connectivity and relaunch/foreground after connectivity returns.
6. Confirm the local original remains playable and exportable after success, interruption and server rejection.

Do not attach real call audio, tokens, participant data or unredacted logs as evidence.

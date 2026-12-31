# Privacy and Consent Policy

- Collect the minimum data needed to import, process or troubleshoot a recording.
- Do not persist original filenames, phone numbers, contact names or raw provider payloads unless an approved product requirement and retention policy explicitly require them.
- Keep imported media in app-private storage with platform file protection.
- The optional RemoteVault draft background-sync feature uses a separate staging copy protected with `completeUntilFirstUserAuthentication` and excluded from backup so background transfers can resume after first unlock. Sync is disabled by default; turning it off cancels active transfers and pauses pending jobs but does not delete completed remote copies. This weaker protection class and retention behavior must be disclosed and accepted before production release.
- Make export and external transfer user initiated and visible.
- Never place recordings, tokens, phone numbers or personal conversation content in source control, CI artifacts, ordinary logs or public issue comments.
- Treat participant_ref as an opaque identifier, not a free-form label: enforce a bounded ASCII identifier grammar, allow canonical UUIDs, and reject phone-shaped numeric values at API, webhook and outbox boundaries before provider metadata is created.
- When persisted outbox validation fails, clear the rejected payload before dead-lettering; retain only the bounded error code and operational metadata.
- Consent must be represented by verifiable evidence from a trusted component; a caller-controlled non-empty string or boolean is not proof.
- A failed or ambiguous consent check must fail closed.
- Retention defaults to user control; deletion behavior and recovery implications must be documented.
- Telemetry is off by default and requires explicit opt-in; opt-out must stop delivery and discard queued events, and every later opt-in must purge pre-consent events before enabling delivery. Consent transitions are last-intent-wins: a stale async opt-in must never override a newer opt-out or sign-out. Recheck the consent generation after batch selection and at the transport boundary before sending. If purge cannot be confirmed, keep delivery disabled and fail sign-out closed.
- Security reviews must cover backups, staging files, crash reports, analytics and third-party processors.

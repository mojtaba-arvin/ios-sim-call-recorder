# Ghif Mobile Client

This package currently contains the opt-in, bounded mobile telemetry event model and local queue. It is intentionally separate from `CallRecorderCore`, the recording library, and `RemoteVaultClient`.

## Contract pin

The implementation follows the published Ghif mobile telemetry draft at repository `mojtaba-arvin/ghif`, source commit `e4f8d5cd1eda0908888d814b7c32d2121dad01ea`:

- `docs/contracts/MOBILE_TELEMETRY_V1.yaml` — `1.0.0-draft.1`
- `docs/contracts/MOBILE_TELEMETRY_EVENT_V1.schema.json`
- `tests/fixtures/mobile-telemetry-v1/`

The server derives account and device ownership from the authenticated session. Event payloads therefore contain no account ID, device ID, phone number, media reference, call content, credential, or arbitrary free-form property.

## Queue guarantees

- Disabled unless the caller explicitly constructs it with `enabled: true`.
- Maximum 500 events, 1 MiB queued event payload, seven-day event age.
- Maximum 50 events and 64 KiB per batch.
- Bounded exponential retry with jitter and a 15-minute maximum delay.
- Oldest events are dropped on overflow and the local drop count is observable.
- Events remain bound to the account that queued them. Account switching is rejected unless the caller explicitly discards the previous account's queue; logout requires an explicit discard when events remain.
- The package has no dependency on recording workflows and exposes no synchronous work to the recording path.

This slice implements the local queue and strict event envelope only. Auth/session/device HTTP adapters, transport, production activation, and APNs remain separate work. The draft contract is a deterministic integration target, not a production activation claim.

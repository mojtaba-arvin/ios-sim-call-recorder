# ADR-0004: Build a Ghif-branded iOS client without a source fork

- Status: Accepted by product direction
- Date: 2026-12-11
- Owners: iOS app repository; Ghif owns backend APIs and product data.
- Related: [Issue #247](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/247), [Issue #248](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/248), [Ghif #174](https://github.com/mojtaba-arvin/ghif/issues/174), [Ghif #175](https://github.com/mojtaba-arvin/ghif/issues/175), [Remote Vault client #190](https://github.com/mojtaba-arvin/ios-sim-call-recorder/issues/190).

## Context

The current iOS product is an offline audio-import and recording-library companion; it does not intercept Phone.app audio or provide a universal native SIM-call recorder. Ghif needs a separately branded iOS client but should not require a fork or repeated edits to the shared app. The existing Remote Vault client is an optional backup/restore integration and must not become an identity dependency.

## Decision

### Product and module ownership

- This repository owns the Swift app shell, local recording/import library, media validation, playback/export/deletion, iOS permissions and app lifecycle.
- Ghif owns phone identity, OTP challenges, sessions, device registry, server-side recording metadata, product event ingestion, KPI aggregation and notification orchestration.
- Ghif-specific networking and presentation live in an app integration layer. The Swift recording/import core and Remote Vault package remain product-neutral.
- Remote Vault is an independently versioned, optional backup/restore contract; it does not define Ghif account creation, OTP delivery or product analytics.

### Branded build configurations

- Provide explicit standalone and Ghif Xcode configurations/schemes from the same source revision.
- Preserve the existing standalone bundle identifier, display name, icons, entitlements and offline behavior.
- Give Ghif a distinct bundle identifier, display name, icon set, accent/brand resources and public runtime configuration.
- Use configuration-specific build settings, Info.plist substitutions and asset catalogs. Keep shared Swift package APIs and source stable.
- Treat app groups, keychain access groups, URL schemes, associated domains and APNs entitlements as explicit per-product identifiers; never accidentally share identifiers between standalone and Ghif.
- Inject only public settings such as API base URL and public client ID. Signing identities, provisioning profiles, private keys and backend credentials remain owner-controlled and outside source control.
- Optional integrations are enabled explicitly per configuration and remain independently disableable.

### Optional Ghif client adapters

The app integration layer may provide independent adapters for:
1. OTP/session authentication, refresh, logout and revocation.
2. Device registration, listing and revocation.
3. Privacy-minimized product telemetry.
4. APNs token registration and notification preferences.
5. Optional Remote Vault backup/restore.

The offline companion remains fully usable without an account, network, push permission or Ghif availability. Authenticated remote sync is opt-in. Failure of auth, telemetry, APNs or Remote Vault must not block local import, playback, export or deletion.

### Identity and privacy

- Store session credentials in Keychain and follow Ghif's documented session rotation/revocation contract.
- Use a stable app-installation identifier with explicit lifecycle; do not require hardware serials, IMEI, phone number or advertising identifiers.
- Never emit phone numbers, contacts, audio bytes, transcripts, raw filenames, signed media URLs or credentials as analytics properties.
- Event delivery is allowlisted, consent-aware, bounded and retryable. Analytics must not block local media workflows.
- Remote Vault credentials and endpoint configuration remain separate from Ghif account/session credentials.

## Alternatives considered

- **Fork the iOS repository:** rejected because it duplicates app and media lifecycle code and complicates upstream maintenance.
- **Embed Ghif APIs in the Swift core or Remote Vault package:** rejected because it mixes product identity with local media and provider-neutral backup concerns.
- **Treat branding as only a display-name change:** insufficient because bundle identity, entitlements, app groups, icons and runtime configuration also differ.
- **Require Ghif login for local use:** rejected because it breaks the existing offline companion product.

## Consequences

- The same source can produce distinct standalone and Ghif app identities.
- Ghif owns its visual assets and distribution credentials without maintaining a fork.
- The API contract must be reconciled before client implementation; branding alone does not deliver auth/device/telemetry behavior.
- Simulator/build evidence is not physical-device, carrier, legal, provider or App Store acceptance.
- Existing Remote Vault #190 remains a distinct deferred optional track and is not expanded into Ghif identity.

## Validation

- Build both configurations from one revision and verify bundle IDs, display names, icons, entitlements and URL/keychain namespaces.
- Run existing Swift package, simulator and Release Preflight checks for standalone and automated validation for Ghif configuration.
- Test adapters with deterministic fixtures for offline launch, expired session, logout, duplicate registration, denied APNs permission and telemetry failure.
- Report mock, simulator, physical-device and live-service evidence separately.

## Revisit conditions

Revisit if Xcode target/entitlement constraints prevent safe dual identity, Ghif API contracts change, or privacy/legal review requires a different event or account boundary.

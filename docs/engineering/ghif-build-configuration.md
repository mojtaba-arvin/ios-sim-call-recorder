# Ghif build configuration

**Canonical cross-platform profile:** [Ghif brand profile contract](https://github.com/mojtaba-arvin/ghif/blob/main/docs/white-label/README.md) and [JSON Schema](https://github.com/mojtaba-arvin/ghif/blob/main/docs/white-label/brand-profile.schema.json) (`ghif.brand-profile/v1`). This Ghif-owned profile is the source of truth for approved display name, platform identifiers, palette, asset digests and public runtime configuration. This repository remains responsible for validating and packaging the iOS-specific values below. Do not copy placeholder/test identifiers into a production profile.

The `Ghif` scheme builds the same app and Share Extension targets as the standalone `CallRecorderApp` scheme. It does not fork the Swift recording core or make the offline library depend on Ghif.

## Identity separation

| Setting | Standalone | Ghif |
|---|---|---|
| App bundle ID | `com.mojtabaarvin.callrecorder` | Required `GHIF_BUNDLE_IDENTIFIER` |
| Share Extension ID | `com.mojtabaarvin.callrecorder.share` | `GHIF_BUNDLE_IDENTIFIER.share` |
| App Group | `group.com.mojtabaarvin.callrecorder` | Required `GHIF_APP_GROUP_IDENTIFIER` |
| Keychain service | `com.mojtabaarvin.callrecorder.remote-vault` | Required `GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE` |
| Background upload session | `com.mojtabaarvin.callrecorder.remote-vault.uploads` | Required `GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER` |
| Display name | Call Recorder | Required `GHIF_DISPLAY_NAME` |
| Accent color | Existing system blue | Required `GHIF_ACCENT_COLOR_HEX` |
| App icon | No custom asset catalog in the current standalone target | `GhifAppIcon` from Ghif-owned asset catalog |

The app and Share Extension resolve the App Group from their own generated Info.plist and use separate entitlement files. The standalone identifiers remain unchanged. No explicit Keychain access-group entitlement, URL scheme, associated domain or APNs entitlement is introduced; the distinct bundle IDs and Keychain service names prevent cross-product namespace reuse.

The Ghif App Group must be registered to the owner-controlled Apple Developer Team before signing. This repository does not contain signing identities, profiles, API keys or private credentials.

## Required build inputs

A real build requires all of these public, non-secret values:

- `GHIF_BUNDLE_IDENTIFIER`
- `GHIF_DISPLAY_NAME`
- `GHIF_APP_GROUP_IDENTIFIER`
- `GHIF_ACCENT_COLOR_HEX` in `#RRGGBB` format
- `GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE`
- `GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER`
- `Apps/Ghif/Resources/BrandAssets.xcassets/GhifAppIcon.appiconset` with an opaque 1024×1024 universal PNG.

The build validator rejects the standalone bundle/App Group/Keychain/background-session identifiers, unresolved build-setting placeholders, invalid colors, missing assets and test-only identifiers in provided mode. Profile-driven builds additionally require a complete profile revision/source pin, profile and archive SHA-256 values, and a valid on-primary/secondary palette. Profile identifiers use non-empty reverse-DNS segments, revisions use a real month (`01`–`12`), and display names/API URLs reject Xcode build-setting expansion syntax and invalid ports. Do not choose production identifiers on behalf of Ghif.

## Preferred pinned profile build

Once Ghif publishes an owner-approved profile and iOS asset archive, use the profile-driven helper rather than manually copying an asset catalog:

```sh
python3 scripts/ios/build_ghif_from_profile.py \
  --repository mojtaba-arvin/ghif \
  --commit <full-40-character-commit-sha> \
  --profile-path <repository-relative-profile-json-path>
```

The helper fetches the profile and its iOS archive from the **same immutable commit**. It rejects branch/tag refs, unknown or duplicate JSON fields, unsupported feature activation, non-HTTPS runtime configuration, mismatched SHA-256, non-canonical or unsafe ZIP entries, files outside the declared `assetCatalogPath`, test-only asset markers and invalid app-icon catalogs. The icon validator checks PNG chunk order and CRCs, the complete bounded DEFLATE payload and scanline filters, and rejects transparency chunks; the workspace and asset destination must not traverse symlinked paths. It extracts only into a temporary workspace, refuses to overwrite an existing owner asset catalog, copies the validated catalog into the Ghif build path for the simulator build, and removes that temporary copy afterward.

The profile's iOS bundle ID, App Group, Keychain service, background-session identifier, display name and primary color feed the existing build settings. The on-primary/secondary palette values, optional API base URL/client ID, profile revision, source commit, profile SHA-256 and asset-archive SHA-256 are embedded in both app and Share Extension Info.plists for traceability. Runtime URL/client ID are public configuration only; do not put credentials or tokens in the profile.

The helper currently rejects profiles that enable `identityDevice`, `telemetry`, `push` or `remoteVault`. The stable Ghif Mobile Client API 1.0.0 and telemetry 1.0.0 contracts and their iOS consumers are now merged (Ghif #174/#175 closed; iOS #278/#281/#284/#286/#291 merged), but this does not automatically activate profile capabilities. The canonical Ghif profile currently keeps all four features disabled, and the iOS profile helper still fails closed until a separate reviewed implementation maps approved profile flags to runtime behavior while preserving telemetry opt-in/off-by-default. Push-token lifecycle and Remote Vault remain separately gated; Remote Vault v1 is still draft.7. Keep the profile flags disabled unless the profile owner and release owner explicitly approve a future implementation. The profile helper does not publish a profile, create a release, sign an app or enable any service.

## Local build

After placing the Ghif-owned asset catalog in the path above and supplying the owner-approved public identifiers:

```sh
GHIF_BRAND_ASSETS_MODE=provided \
GHIF_BUNDLE_IDENTIFIER="$GHIF_BUNDLE_IDENTIFIER" \
GHIF_DISPLAY_NAME="$GHIF_DISPLAY_NAME" \
GHIF_APP_GROUP_IDENTIFIER="$GHIF_APP_GROUP_IDENTIFIER" \
GHIF_ACCENT_COLOR_HEX="$GHIF_ACCENT_COLOR_HEX" \
GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE="$GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE" \
GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER="$GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER" \
bash scripts/ios/build_ghif_simulator.sh
```

The wrapper validates the configuration, regenerates the Xcode project with `GHIF_BUILD_ENABLED=true` so Ghif-only assets do not enter the standalone build, builds the `Ghif` scheme with `xcodebuild`, and verifies the generated app and Share Extension Info.plist identities and matching version metadata. Unsigned simulator builds default to `MARKETING_VERSION=0.1.0` and `CURRENT_PROJECT_VERSION=1`; these are build inputs only, not a release or release tag. The iOS archive workflow supplies its own run-number build metadata. This is an unsigned simulator build, not a signed archive, TestFlight upload, marketplace submission or physical-device acceptance.

## CI test fixture

The unit tests may generate a neutral 1024×1024 icon fixture in a temporary workspace with `scripts/ios/create_test_ghif_assets.py`. The fixture is marked, uses `com.example.ghif.test` identities, and is accepted only with `GHIF_BRAND_ASSETS_MODE=test` and `GHIF_ALLOW_TEST_BRANDING=true`. The generator refuses to overwrite an existing asset catalog. The fixture is never committed, packaged for distribution or represented as Ghif branding. Release Preflight now validates and builds the real pinned Ghif profile separately.

Ghif #208 published profile revision `2026.12.1` and immutable Android/iOS archives in commit `4eb74d58a70a7996153b8bffe8316c5f9430c0a7`. The Release Preflight workflow now invokes `scripts/ios/build_ghif_from_profile.py` against that exact commit on the iPhone 16 runner, verifying the canonical profile, archive digest and real app icon catalog before building the Ghif simulator configuration. The selected bundle ID and App Group are candidate build values; registration in the Apple Developer team and signing remain separate release-owner checks.

## Local simulator development (no production identity)

The native Ghif integration can be run against the disposable GHif + VoxPipe backend without a published brand profile or production Apple identifiers. Start the backend from a sibling GHif checkout first:

```sh
cd ../ghif
python3 scripts/product_dev.py up
```

Then, from this repository:

```sh
SIMULATOR_NAME="iPhone 16" bash scripts/ios/run_ghif_local_simulator.sh
```

The runner creates a neutral, CI-style test icon only in the local workspace and builds the existing Ghif app/Share Extension targets with explicitly non-production values:

- Bundle ID: `com.example.ghif.local.test`
- App Group: `group.com.example.ghif.local.test`
- Keychain service and background session: isolated `.test` namespaces
- Display name: `Ghif Local`
- API: `http://127.0.0.1:8080`
- Client ID: `ghif-ios-local`

The API URL is accepted only because `GHIF_API_ALLOW_LOCAL_HTTP=true` is explicitly supplied and the app is built with the Debug configuration. The API client independently rejects non-loopback HTTP and release builds. The Ghif Info.plist enables local networking for the simulator; no arbitrary remote cleartext exception is added.

Open the app's Settings menu, choose **Ghif Account & Telemetry**, and sign in with the reserved local number `+12025550123`. After requesting the code, read the current one-time code only from the API container:

```sh
cd ../ghif
otp_dir="$(mktemp -d)"
chmod 700 "$otp_dir"
docker compose --env-file .env.product.local -f compose.product.yaml cp ghif-api:/run/ghif-dev/otp.json "$otp_dir/otp.json"
python3 -c 'import json,os,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["code"]); os.remove(sys.argv[1]); os.rmdir(os.path.dirname(sys.argv[1]))' "$otp_dir/otp.json"
```

The file contains only the one-time code. The app stores its rotating credentials in the simulator Keychain and uses only GHif's versioned API for account, device, upload, processing status and transcript result operations. VoxPipe remains private to the backend worker.

These `.test` identifiers and neutral assets are for local simulator execution only. They are not a Ghif brand profile, a production app identity, a signed archive or a distributable build. Remote Vault is not required for this path.

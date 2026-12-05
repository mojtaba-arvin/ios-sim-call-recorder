# Optional Iranian iOS marketplace compatibility

**Bundle identifier:** `com.mojtabaarvin.callrecorder`  
**Product boundary:** local audio-file import, library, playback and sharing. This app does not capture native Phone.app/SIM-call audio.

## Development completion is independent of owner release actions

The repository's software Definition of Done is based on source review, deterministic automated tests, simulator coverage, security checks, and reproducible device-target archive validation. It does not require:

- installing or accepting the app on the owner's physical iPhone;
- Apple Developer distribution credentials, a signed Production IPA, TestFlight processing, or a release tag;
- marketplace account access, submission, review, approval, or publication.

Those are optional, owner-triggered distribution activities after the software is complete. Never request, generate, store, or use the owner's production signing key unless the owner explicitly requests a release operation. The existing manual signed-build workflow remains available for that later purpose and must fail closed when owner-controlled secrets are absent.

A later physical-device or marketplace report is handled as a new, reproducible defect against the exact app version/build and source SHA. It does not keep the development project perpetually open.

## Reusable artifact baseline

The `.github/workflows/ios-marketplace-archive.yml` workflow produces an unsigned Release `.xcarchive` for the generic physical iOS destination (Any iOS Device / arm64), with bundle identity, build provenance and SHA-256. It is not a Simulator bundle and is not represented as a signed IPA.

Repository-owned validation must verify, where tooling permits:

- archive exists and is structurally valid;
- `Info.plist` bundle identifier, version and build metadata;
- iPhoneOS platform and arm64 executable;
- app and embedded extension bundle identifiers;
- required App Group identifiers and extension configuration;
- archive provenance and SHA-256;
- no signing secrets, private media or credentials in source/artifacts/logs.

These checks are suitable for CI and do not require a physical iPhone or marketplace account.

## SibApp (optional packaging target)

Public SibApp developer material describes SibApp Export as a macOS application that can accept an Xcode project/workspace or an Xcode archive and export an IPA. Published guidance identifies macOS 13+ and Xcode, and the archive destination must be **Any iOS Device (arm64)** rather than Simulator. The app bundle identifier and version/build must remain consistent.

Repository-owned preparation and tests:
1. Generate the Xcode project with XcodeGen and validate the app/extension project configuration.
2. Build the Release device archive in CI using the generic iOS device destination.
3. Inspect the archive's app/extension bundle identifiers, Info.plists, extension embedding and App Group declarations.
4. Keep a reproducible local handoff recipe for opening the archive in SibApp Export.
5. Where a CLI/API is publicly documented and automatable, add a deterministic adapter/contract test; do not pretend a proprietary GUI tool was executed by CI.

**Compatibility statement:** the repository can validate the archive and prepare the documented SibApp handoff. Exporter GUI behavior, final IPA signature, marketplace review and installation are not claimed unless separately observed. They are optional release checks, not development blockers.

Official public references:
- [SibApp developer channel](https://t.me/s/sibappdev)
- [SibApp Export information](https://sibapp.com/campaign/sibappexport)
- [SibApp pre-release testing instructions](https://sibapp.com/campaign/testapp)

## Sibche (optional packaging target)

Do not infer Sibche requirements from SibApp or from Sibche's CodePush/hot-update documentation. The public material reviewed for this repository does not establish a complete, authoritative iOS submission contract for accepted archive/IPA type, signing/re-signing, extension/App Group entitlement handling, metadata, privacy declarations, review, or update behavior.

Repository-owned preparation and tests:
1. Produce the same unsigned, provenance-verified generic iOS device archive.
2. Validate bundle ID/version/build, architecture, embedded extension and App Group declarations.
3. Maintain a marketplace-neutral artifact manifest and a list of unresolved Sibche-specific contract fields.
4. Keep the packaging integration optional and isolated. Add an adapter only when a public, testable interface or documented local handoff exists.
5. Do not invent signing, upload, review or installation behavior.

**Compatibility statement:** repository-owned archive preparation and structural validation can be completed without a Sibche account. Unknown publisher-specific behavior is documented as unknown; it is not an open development task and does not block the app.

Public entry points:
- [Sibche developer panel](https://panel.sibche.com/)
- [Sibche website](https://sibche.com/)

## Optional integration design

Marketplace support is additive, not mandatory. The core app must remain buildable and testable without SibApp, Sibche, App Store Connect, marketplace SDKs, marketplace credentials, or network access. Marketplace-specific scripts/configuration must be isolated behind optional workflows or adapters and must not alter core app behavior.

## Release safety and truthful claims

- Preserve `com.mojtabaarvin.callrecorder` unless an owner-approved marketplace migration explicitly requires otherwise.
- Never commit certificates, provisioning profiles, API keys, backend credentials or private audio.
- Never upload an App Store Connect-signed IPA to a marketplace unless its documented process explicitly accepts it.
- Do not claim marketplace approval, physical-device acceptance, or native SIM-call recording without the corresponding evidence.
- A later owner-requested installation or publisher submission is an operational release action, not part of software-development completion.

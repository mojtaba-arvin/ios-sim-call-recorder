# CallRecorderCore

A reusable Swift Package containing the platform-neutral domain and validation primitives shared by the iOS audio-import companion.

## Requirements

- Swift tools 5.9 or newer
- iOS 16+ when integrated into an iOS application
- macOS 13+ for macOS package consumers and local package development
- No third-party Swift package dependencies

The package is intentionally independent of the XcodeGen application project, Python backend, Twilio, AWS/Terraform, Ghif and any cloud account.

## Build and test

From the repository root:

```sh
swift package --package-path Packages/CallRecorderCore describe
swift test --package-path Packages/CallRecorderCore
```

From this directory:

```sh
swift package describe
swift test
```

These commands exercise the package and its XCTest target only. They do not build or sign the iOS app, create an IPA, install on an iPhone, or validate external services.

## Package boundary

The current public library includes the reusable recording-domain types, import metadata/validation, retention policy, evidence models and pathway/session abstractions. App-specific file coordination, AVFoundation playback, SwiftUI presentation, filesystem catalog persistence and OS integration remain in the app target.

The package has no mandatory network, account, provider, database or cloud integration. Its pathway and consent abstractions are contracts/evidence models; they do not grant access to private Phone.app audio or implement unrestricted cellular-call recording. Provider-specific adapters and experimental capture routes must remain optional and outside the local import/library path.

## Integration

The app consumes the local package through the path dependency declared in the repository's root `project.yml`:

```yaml
packages:
  CallRecorderCore:
    path: Packages/CallRecorderCore
```

Other Swift applications can consume this package by adding the package directory as a local Swift Package dependency. The package is not currently published as a versioned remote package; consumers should pin a repository revision if vendoring or referencing this repository.

## Compatibility and change policy

- Preserve source compatibility for the app's package dependency unless a separately reviewed breaking change is required.
- Keep package tests runnable without XcodeGen or app-target resources.
- Add deterministic tests for new domain behavior and failure cases.
- Do not place credentials, audio files, personal call content or machine-specific paths in package fixtures.
- Do not add a provider/cloud dependency to satisfy local package behavior.

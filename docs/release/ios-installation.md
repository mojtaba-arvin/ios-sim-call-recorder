# Install the iOS app on a physical iPhone

## Choose the installation or distribution route

| Goal | Use this route | Apple signing secrets | What you receive |
|---|---|---|---|
| Install on your own iPhone for development/testing | Xcode + Personal Team (steps below) | No | App installed directly from your Mac; free provisioning is temporary |
| Share a beta through TestFlight | GitHub Actions **iOS signed device build** after configuring the four owner-controlled secrets below | Yes | App Store Connect-signed IPA; TestFlight processing is a separate step |
| Prepare a candidate for SibApp | **iOS marketplace archive** workflow, then evaluate the unsigned archive with SibApp Export on macOS | No for the CI archive; marketplace export requirements apply separately | Unsigned `.xcarchive` ZIP, not an IPA; compatibility with SibApp Export is not yet proven |
| Submit to Sibche | Confirm the current requirements with Sibche, then produce the exact requested package | Unknown until Sibche confirms | No submission-ready artifact is claimed until its signing/package rules are confirmed |

These routes are intentionally separate. A successful simulator test, unsigned archive, signed IPA, TestFlight upload, marketplace submission and physical-device smoke test are different evidence stages. Do not treat one as proof of another.

## What this build does

The current app is a local audio-import and library utility. You can select audio files from Files or another app, validate and copy them into private app storage, browse/search/sort them, play and seek, share/export, delete, and choose a local retention period.

It does **not** record the private audio stream of Apple's Phone app or promise native SIM-call recording. A signed installation does not change that platform limitation.

## Fastest manual installation: Xcode directly to your iPhone

This route does not require the repository's GitHub signing secrets or an App Store distribution certificate. You need a Mac, Xcode, an Apple Account, a USB cable (or already-paired wireless debugging), and the iPhone.

1. Install/open Xcode and accept its license. In Xcode → Settings → Accounts, sign in with your Apple Account. A free Apple Account can use a **Personal Team** for development signing; free provisioning is temporary (typically 7 days), so reinstall/re-sign from Xcode when it expires. A paid Apple Developer Program membership is not required for this direct development install.
2. On the Mac, install XcodeGen if needed and generate the project:
   ```sh
   brew install xcodegen
   git clone https://github.com/mojtaba-arvin/ios-sim-call-recorder.git
   cd ios-sim-call-recorder
   GHIF_BUILD_ENABLED=false xcodegen generate
   open CallRecorder.xcodeproj
   ```
   If you already have the repository, just run `GHIF_BUILD_ENABLED=false xcodegen generate` from its root.
3. Connect and unlock the iPhone. Accept **Trust This Computer** on the phone. On iOS 16 or later, enable **Settings → Privacy & Security → Developer Mode** if prompted, then restart and confirm.
4. In Xcode, select the **CallRecorderApp** target → **Signing & Capabilities**. Enable **Automatically manage signing** and choose your **Personal Team** (or paid team). Keep the bundle identifier exactly `com.mojtabaarvin.callrecorder`.
5. In **Build Settings** for the app target, search for **Code Signing Allowed** and set it to **Yes** for the active configuration. The repository disables signing by default for CI/simulator builds, so this override is needed for a physical-device build.
6. In Xcode's run-destination selector, choose your connected iPhone (not a simulator), then press **Run**. Xcode will create/use a development provisioning profile and install the app directly on the phone. If iOS blocks first launch, open **Settings → General → VPN & Device Management** and trust the developer profile shown there.
7. Open **Call Recorder** on the iPhone. Keep the Mac/Xcode route available for reinstalling after a free Personal Team provisioning profile expires.

This direct Xcode path installs the app on your phone; it does not produce a shareable, permanent IPA. A manually installable IPA for other devices requires device-specific Development/Ad Hoc provisioning and appropriate signing assets. TestFlight/App Store distribution uses the separate workflow below.

## Optional Iranian iOS marketplaces: SibApp and Sibche

Marketplace packaging is optional and is not part of software-development completion. The core app, automated tests and unsigned device archive must remain independent of marketplace accounts, credentials, SDKs and network access.

The repository-owned compatibility baseline is documented in [Optional Iranian iOS marketplace compatibility](ios-marketplace-distribution.md). The CI workflow `.github/workflows/ios-marketplace-archive.yml` creates an unsigned Release `.xcarchive` for **Any iOS Device (arm64)**, with bundle identity, provenance and SHA-256. It validates a device archive, not a signed IPA or publisher approval.

### SibApp

Public SibApp developer material documents SibApp Export as a macOS GUI workflow for an Xcode project/workspace or archive. Published prerequisites include macOS 13+ and Xcode. Use the generic device archive destination, preserve `com.mojtabaarvin.callrecorder` and version/build metadata, and follow the [official SibApp developer channel](https://t.me/s/sibappdev). Repository CI validates the archive structure and prepares the handoff; it does not claim that the proprietary GUI exporter was run.

### Sibche

Do not infer Sibche packaging or signing rules from SibApp or from CodePush documentation. The public sources reviewed do not provide a complete authoritative iOS submission contract. The repository validates its own device archive and records unresolved publisher-specific fields; it does not require developer-panel access or a publisher response to finish development.

### Optional release boundary

A future owner-requested marketplace release may use the relevant publisher's then-current documented process. Actual upload, review, approval and physical installation are operational release actions. They are not CI gates, software Definition-of-Done criteria, or reasons to keep development issues open. Keep any marketplace adapter isolated and optional.

Do not upload an App Store Connect-signed IPA to a marketplace unless that marketplace's current documentation explicitly accepts it. Never provide private signing keys, source code, backend credentials or private audio to a marketplace.

## Signed distribution build (TestFlight route)

The repository's GitHub Actions workflow creates an App Store Connect-signed IPA. It requires an active Apple Developer Program team, the explicit App ID `com.mojtabaarvin.callrecorder`, an App Store distribution certificate exported as a password-protected `.p12`, an App Store provisioning profile for that App ID and team, and permission to add GitHub Actions repository secrets.

Create these repository secrets under **Settings → Secrets and variables → Actions**:

| Secret | Value |
|---|---|
| `IOS_DISTRIBUTION_CERTIFICATE_BASE64` | Base64 of the distribution `.p12` file |
| `IOS_DISTRIBUTION_CERTIFICATE_PASSWORD` | Password used when exporting the `.p12` |
| `IOS_APP_STORE_PROFILE_BASE64` | Base64 of the App Store provisioning profile |
| `IOS_TEAM_ID` | 10-character Apple Developer Team ID |

Generate base64 locally without committing the source files:

```sh
base64 < distribution.p12 | pbcopy
base64 < AppStore.mobileprovision | pbcopy
```

Paste each output into its matching GitHub secret. Keep the certificate, password and profile private. Do not put them in workflow inputs, repository files, issue comments or logs. Rotate/revoke the certificate if it is exposed.

After the workflow is merged and independently reviewed:

1. Open **Actions → iOS signed device build → Run workflow** on `main`.
2. Wait for the `Archive and export signed iPhone app` job to finish successfully.
3. Download the `call-recorder-ios-<run number>` artifact from that workflow run.
4. The ZIP contains the signed IPA and `BUILD-INFO.txt`.

The workflow now fails closed unless all four secrets exist and the certificate/profile pass pre-archive verification. It checks certificate subject Team ID, Apple Distribution identity type, certificate validity dates and Apple code-signing trust chain; profile creation/expiration dates, Team ID, iOS platform, exact application identifier, App Store distribution flags and embedded developer-certificate fingerprint; and, after export, the IPA's iPhoneOS bundle identifier, arm64 executable, embedded profile, actual signer certificate, signed entitlements and `codesign --verify --deep --strict`. The signed entitlements must be permitted by the profile. It writes the exact IPA SHA-256 and verification result to build provenance and uploads the checksum and sanitized `SIGNING-VERIFICATION.json` report with the IPA.

A separate `iOS signing verifier fixtures` workflow runs deterministic standard-library tests without Apple credentials. The manual signing workflow runs the same fixture suite before checking secrets. Missing/invalid secrets fail the manual run before archive/export. Do not start that workflow until the owner has explicitly provisioned the four secrets and authorized the run.

The verifier validates the App Store Connect distribution profile type; it is not a SibApp/Sibche packaging verifier. Marketplace requirements remain separate.

The IPA uses App Store Connect distribution signing. Upload it to the app's App Store Connect record with Apple's Transporter app, then distribute it through TestFlight. TestFlight processing and installation on a real iPhone are separate acceptance steps; a successful archive alone does not prove installation.

## Simulator-only development

For simulator-only development, follow the commands in [the app shell build guide](../architecture/ios-app-import-shell.md). Simulator app bundles are not installable on a physical iPhone.

## Optional owner-operated device acceptance

The owner may install a completed build on a physical iPhone and exercise import, playback, share/export, deletion, retention, recovery, VoiceOver and Dynamic Type before choosing to publish. This is an optional release-confidence activity, not a development completion gate. Any reproducible defect reported afterward is triaged against the exact version/build and source SHA. Do not claim native SIM, Bluetooth or external-accessory capture without its separate evidence.

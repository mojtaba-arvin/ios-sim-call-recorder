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
   xcodegen generate
   open CallRecorder.xcodeproj
   ```
   If you already have the repository, just run `xcodegen generate` from its root.
3. Connect and unlock the iPhone. Accept **Trust This Computer** on the phone. On iOS 16 or later, enable **Settings → Privacy & Security → Developer Mode** if prompted, then restart and confirm.
4. In Xcode, select the **CallRecorderApp** target → **Signing & Capabilities**. Enable **Automatically manage signing** and choose your **Personal Team** (or paid team). Keep the bundle identifier exactly `com.mojtabaarvin.callrecorder`.
5. In **Build Settings** for the app target, search for **Code Signing Allowed** and set it to **Yes** for the active configuration. The repository disables signing by default for CI/simulator builds, so this override is needed for a physical-device build.
6. In Xcode's run-destination selector, choose your connected iPhone (not a simulator), then press **Run**. Xcode will create/use a development provisioning profile and install the app directly on the phone. If iOS blocks first launch, open **Settings → General → VPN & Device Management** and trust the developer profile shown there.
7. Open **Call Recorder** on the iPhone. Keep the Mac/Xcode route available for reinstalling after a free Personal Team provisioning profile expires.

This direct Xcode path installs the app on your phone; it does not produce a shareable, permanent IPA. A manually installable IPA for other devices requires device-specific Development/Ad Hoc provisioning and appropriate signing assets. TestFlight/App Store distribution uses the separate workflow below.

## Iranian iOS marketplaces: SibApp and Sibche

The existing GitHub workflow below exports an **App Store Connect distribution IPA**. Do not submit that artifact to SibApp or Sibche as though it were a marketplace-ready package: their developer distribution paths are separate and must be confirmed with each marketplace.

### SibApp

SibApp's official developer channel documents **SibApp Export** as its recommended project-to-IPA route. It accepts an Xcode project/workspace or an Xcode archive, lets the developer set the bundle identifier and version, and produces an IPA which is then uploaded through the SibApp developer panel. The documented workflow requires macOS 13+ and Xcode; the tool itself is advertised as not requiring the developer to supply an Apple Developer account. See the [official SibApp developer channel instructions](https://t.me/s/sibappdev).

For this repository, generate `CallRecorder.xcodeproj` with XcodeGen, open/build the **CallRecorderApp** scheme for **Any iOS Device (arm64)** (never an iOS Simulator destination), archive it, and use SibApp Export on the archive. Keep the bundle identifier `com.mojtabaarvin.callrecorder` and version/build metadata consistent. Upload the resulting IPA through the SibApp developer panel only after obtaining developer access and confirming its current review checklist with `dev@sibapp.com`.

### Automated marketplace archive (new CI route)

The `.github/workflows/ios-marketplace-archive.yml` workflow builds a Release `.xcarchive` for the generic physical iOS destination on GitHub's macOS runner. It intentionally disables code signing, requires no Apple signing secrets, validates the bundle ID, iPhoneOS platform and arm64 executable, and uploads a ZIP of the archive plus build provenance. It never creates a Simulator package.

Run it from **Actions → iOS marketplace archive → Run workflow**, or let a pull-request change to app/project/workflow files trigger it. Download `call-recorder-marketplace-archive-<run number>` and extract the archive ZIP.

**Important limitation:** this CI artifact is an unsigned Xcode archive, not an IPA. It is a candidate input for SibApp Export, not a proven compatible package. The repository has no SibApp Export CLI/API integration, and the proprietary macOS export tool cannot currently be run in GitHub Actions. Open the archive in Xcode Organizer and try it with the current SibApp Export desktop app on macOS 13+; record the tool version, export result and resulting IPA metadata before treating the path as verified. If it rejects the unsigned archive, create the archive locally from the Xcode project/workspace using **Any iOS Device (arm64)** and follow SibApp's documented export flow. Do not upload the unsigned archive itself as though it were an IPA.

### Sibche

Sibche exposes a [developer panel](https://panel.sibche.com/) from its official website, but its public pages currently do not expose a complete, verifiable technical submission specification (accepted IPA signing state, metadata dimensions, review policy, or update rules). Obtain developer access and the current submission checklist from the panel or Sibche at `hi@sibche.com` before treating any IPA as accepted. Do not assume that SibApp Export's acceptance or packaging rules automatically apply to Sibche.

### Release gate for both marketplaces

- Produce a device archive from the Release configuration for **Any iOS Device (arm64)**; never package a Simulator build.
- Confirm the exact IPA signing/re-signing process and required metadata with each marketplace before upload.
- Preserve the bundle identifier `com.mojtabaarvin.callrecorder` across updates so the marketplace can treat later versions as updates to the same app.
- Supply truthful product description, app icon, real-device screenshots, version/build number, privacy disclosures, support contact, and any review/test instructions requested by the marketplace.
- Never hand over source code, backend access, or your private signing certificate/private key. Deliver only the artifact and review materials needed by the marketplace.
- Require the marketplace to confirm whether it re-signs the IPA, which signing channel it uses, how revocation/re-signing affects users, and how app updates are delivered.
- A successful IPA export or marketplace upload is not proof of marketplace approval or successful installation. Record a real-device installation and smoke-test result for each marketplace separately.

**Important product-scope blocker:** this app currently imports and manages audio files; it does not capture native iPhone Phone/SIM call audio. Marketplace packaging cannot add that capability. Do not submit it with a call-recording claim until that feature is implemented and independently validated on a physical iPhone.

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

## Acceptance still required

- Install on a physical iPhone and record the exact model and iOS version.
- Exercise file import, playback, seeking, share/export, deletion, retention and relaunch recovery.
- Confirm VoiceOver and Dynamic Type behavior.
- Do not claim any cellular, Bluetooth or external accessory capture pathway until its separate physical-device protocol has passed.

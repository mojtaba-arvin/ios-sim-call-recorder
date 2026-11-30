# Install the iOS app on a physical iPhone

## What this build does

The current app is a local audio-import and library utility. You can select audio files from Files or another app, validate and copy them into private app storage, browse/search/sort them, play and seek, share/export, delete, and choose a local retention period.

It does **not** record the private audio stream of Apple's Phone app or promise native SIM-call recording. A signed installation does not change that platform limitation.

## Requirements for a signed iPhone build

The repository cannot sign an iPhone app on your behalf. The repository owner must have:

- An active Apple Developer Program team.
- The explicit App ID `com.mojtabaarvin.callrecorder` registered in that team.
- An App Store distribution certificate exported as a password-protected `.p12`.
- An App Store provisioning profile for that App ID and team.
- Permission to add GitHub Actions repository secrets.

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

## Build and retrieve the IPA

1. Merge the signed-device-build workflow to `main` after required repository checks and review.
2. Open **Actions → iOS signed device build → Run workflow** on `main`.
3. Wait for the `Archive and export signed iPhone app` job to finish successfully.
4. Download the `call-recorder-ios-<run number>` artifact from that workflow run.
5. The ZIP contains the signed IPA and `BUILD-INFO.txt`.

The IPA uses App Store Connect distribution signing. Upload it to the app's App Store Connect record with Apple's Transporter app or the supported App Store Connect upload workflow, then distribute it through TestFlight to your registered testers. TestFlight processing and installation on a real iPhone are separate acceptance steps; a successful archive alone does not prove installation.

## Build and test without Apple distribution signing

For simulator-only development, follow the commands in [the app shell build guide](../architecture/ios-app-import-shell.md). Simulator app bundles are not installable on a physical iPhone.

## Local Xcode alternative

On a Mac with Xcode, open the generated `CallRecorder.xcodeproj`, select the `CallRecorderApp` target, set your own Apple Developer Team under **Signing & Capabilities**, connect your iPhone, select it as the run destination and press **Run**. This uses your local Xcode signing setup; do not commit your signing identity or provisioning profile.

## Acceptance still required

- Install the TestFlight build on a physical iPhone and record the exact model and iOS version.
- Exercise file import, playback, seeking, share/export, deletion, retention and relaunch recovery.
- Confirm VoiceOver and Dynamic Type behavior.
- Do not claim any cellular, Bluetooth or external accessory capture pathway until its separate physical-device protocol has passed.

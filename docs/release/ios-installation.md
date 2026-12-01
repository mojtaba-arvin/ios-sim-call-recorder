# Install the iOS app on a physical iPhone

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

The IPA uses App Store Connect distribution signing. Upload it to the app's App Store Connect record with Apple's Transporter app, then distribute it through TestFlight. TestFlight processing and installation on a real iPhone are separate acceptance steps; a successful archive alone does not prove installation.

## Simulator-only development

For simulator-only development, follow the commands in [the app shell build guide](../architecture/ios-app-import-shell.md). Simulator app bundles are not installable on a physical iPhone.

## Acceptance still required

- Install on a physical iPhone and record the exact model and iOS version.
- Exercise file import, playback, seeking, share/export, deletion, retention and relaunch recovery.
- Confirm VoiceOver and Dynamic Type behavior.
- Do not claim any cellular, Bluetooth or external accessory capture pathway until its separate physical-device protocol has passed.

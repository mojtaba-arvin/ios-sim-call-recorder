# iOS marketplace distribution checklist

**Bundle identifier:** `com.mojtabaarvin.callrecorder`  
**Product boundary:** this build is the audio-file import/library utility. It is not a native Phone.app or SIM-call recorder.

## Artifact paths

| Artifact | Workflow | Signing/distribution | Status |
|---|---|---|---|
| App Store Connect IPA | `.github/workflows/ios-device-release.yml` | Owner-provided Apple distribution certificate and provisioning profile; signed export | Separate from marketplace packaging |
| Marketplace evaluation archive | `.github/workflows/ios-marketplace-archive.yml` | Unsigned device `.xcarchive`; no IPA is produced | Build artifact only; marketplace compatibility not yet verified |

Run **iOS marketplace archive** manually from GitHub Actions. The artifact includes the zipped `.xcarchive`, `BUILD-INFO.txt` (commit, run, bundle ID, version and build number), and a SHA-256 checksum. The workflow does not require Apple signing secrets and does not upload source code or credentials.

## SibApp

1. Obtain the unsigned archive artifact from a successful workflow run.
2. Test the archive with the current official SibApp Export tool on a supported macOS/Xcode environment.
3. Record whether the tool opens the archive, exports an IPA, and whether that IPA installs and launches on a physical iPhone.
4. If the unsigned archive is rejected, use a local Xcode archive/export path with the signing mode required by SibApp. Record the exact Xcode/tool versions and steps; do not describe the unsigned CI artifact as an accepted upload artifact.
5. Confirm current submission requirements in the official SibApp developer channel before submission.

**Status: NOT VERIFIED.** The workflow only supplies an unsigned archive for compatibility evaluation.

## Sibche

1. Request the current signing/re-signing, archive/IPA, metadata, review, privacy and update requirements from Sibche developer support or its developer panel.
2. Record the dated response and distinguish confirmed requirements from assumptions.
3. Build/export the artifact using the confirmed process.
4. Record a separate physical-device install and smoke test before claiming acceptance.

**Status: REQUIREMENTS UNCONFIRMED.** Do not infer Sibche requirements from SibApp.

## Release safety

- Preserve `com.mojtabaarvin.callrecorder` across builds.
- Never commit certificates, provisioning profiles, API keys, backend credentials or private audio.
- Do not upload App Store Connect-signed artifacts to a marketplace unless that marketplace explicitly confirms the format and signing are accepted.
- Do not market or submit this app with native SIM/Phone.app call-recording claims. The current app imports and manages audio files; physical SIM/carrier capture remains unproven.
- A successful simulator test or archive build is not a physical-device installation result or marketplace approval.

## Evidence still required

- [ ] SibApp confirms the archive/signing/export route and accepts a produced IPA.
- [ ] SibApp physical-device installation and smoke test.
- [ ] Sibche supplies current written technical submission requirements.
- [ ] Sibche physical-device installation and smoke test.

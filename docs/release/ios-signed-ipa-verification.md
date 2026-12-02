# Signed iOS IPA verification

This repository's manual App Store Connect signing workflow is fail-closed and its job runs only when manually dispatched against `main`. It does not create signing material and must not be run until the owner configures all four repository secrets and authorizes the run.

## Required owner-provisioned secrets

- `IOS_DISTRIBUTION_CERTIFICATE_BASE64`: password-protected Apple Distribution `.p12`.
- `IOS_DISTRIBUTION_CERTIFICATE_PASSWORD`: password for that `.p12`.
- `IOS_APP_STORE_PROFILE_BASE64`: App Store provisioning profile for `com.mojtabaarvin.callrecorder`.
- `IOS_TEAM_ID`: 10-character Apple Developer Team ID.

Never commit the certificate, private key, profile, password or decoded files. The workflow imports them into a temporary keychain, uses files under the runner temporary directory, and removes the keychain/profile/certificate PEM in an `always()` cleanup step.

## Automated checks

Before archiving, `scripts/ios/verify_signed_ipa.py --profile ...` validates:

- Certificate subject CN is an Apple Distribution identity and its OU Team ID matches.
- Certificate SHA-256 fingerprint is well formed, its validity interval includes the current UTC time, and macOS `security verify-cert -p codeSign` accepts its trust chain.
- Provisioning profile CMS decodes to a valid plist, its creation and expiration dates include the current UTC time, its Team ID and application identifier match the app, its platform includes iOS, it is not an Ad Hoc/enterprise profile, and its DeveloperCertificates includes the exact distribution certificate.

After export, the workflow extracts exactly one `.app` from the IPA and validates:

- Bundle identifier `com.mojtabaarvin.callrecorder`, iPhoneOS platform and arm64 executable.
- `codesign --verify --deep --strict` succeeds.
- The signer certificate extracted from the app signature exactly matches the imported distribution certificate.
- The embedded provisioning profile passes the same date, Team ID, app ID, platform, distribution and certificate checks.
- Every signed entitlement is present and allowed by the embedded profile, including exact app ID/team identity and `get-task-allow=false`.

The artifact contains the IPA, `BUILD-INFO.txt`, `SIGNING-VERIFICATION.json`, and SHA-256 checksum. The sanitized JSON report records the certificate subject/team/fingerprint/validity/chain result, provisioning profile UUID/name/team/app ID/platform/creation/expiry and entitlement-key names, the signer-to-imported-certificate match, app bundle/platform/architecture, and the successful strict codesign verification. It deliberately omits private keys, passwords, full certificate blobs and decoded profile contents. The provenance records commit, workflow run, bundle ID, version/build, IPA hash and verifier pass.

## Deterministic fixture suite

Run locally with Python 3:

```sh
python3 -m unittest discover -s scripts/tests -p 'test_verify_signed_ipa.py' -v
```

The fixture suite covers a valid signing tuple and rejection of expired/not-yet-valid certificates, expired/future/malformed profiles, wrong Team ID/application ID/platform, invalid certificate chain, non-distribution identity, certificate/profile mismatch, malformed metadata, development entitlements, entitlement escalation, and Ad Hoc device allowlists. These tests exercise the pure metadata policy and do not claim to validate a real Apple signature or certificate chain.

## Evidence stages

1. Fixture CI proves deterministic verifier policy only.
2. A manually authorized run with owner secrets may produce a signed IPA.
3. The workflow verifier proves the exact exported IPA/app signature and profile tuple.
4. Physical iPhone installation and smoke tests are separate.
5. TestFlight processing/tester availability is separate again.

No signed IPA, device installation, TestFlight or marketplace success is claimed until the corresponding exact artifact/run/device evidence exists.

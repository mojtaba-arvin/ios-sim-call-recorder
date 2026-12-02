# Offline Audio Vault acceptance matrix

**Scope:** the local iOS import/library companion only. This matrix does not certify native Phone.app/SIM call capture, carrier behavior, a signed IPA, TestFlight, or marketplace acceptance.

## Automated acceptance matrix

The app-owned XCTest target is `CallRecorderAppTests`, currently backed by `Apps/CallRecorderApp/Tests/RecordingImportServiceTests.swift`. Tests use generated local WAV fixtures and isolated temporary directories; no private audio, credentials, network service, or live provider is used.

| Capability / failure | Automated evidence | Current status / boundary |
|---|---|---|
| Files import | `testFirstImportSeedsKnownGoodBackup`, `testLongAudioIsDecodedInBoundedChunks` | Service-level local file import covered; real Files/File Provider security-scoped behavior still requires iPhone testing |
| Multi-select / per-file reporting | `testImportBatchReportListsEveryFailureSeparately`; `ImportBatchReport` is used by the sequential per-URL loop | All file failures are listed separately in the transient status message; UI-level multi-selection still needs manual device verification |
| Incoming Share Sheet import | No Share Extension target or share-extension entry point in `project.yml` | Not implemented; do not claim support. Outgoing share/export is implemented separately |
| Duplicate detection | `testIdenticalAudioIsNotImportedTwiceEvenWhenFilenameDiffers`, `testConcurrentImportsOfIdenticalAudioCommitExactlyOneItem` | Deterministic SHA-256 deduplication covered |
| Library / catalog | `testFirstImportSeedsKnownGoodBackup`, `testCorruptPrimaryRestoresValidatedBackup`, `testMissingCatalogCopiesFailClosedWhenManagedMediaExists`, `testInvalidPrimaryAndBackupFailClosedWithoutDeletingMedia`, `testInvalidCatalogExtensionFailsClosedBeforePathConstruction` | Local catalog and fail-closed recovery covered |
| Playback lookup | `testLongAudioIsDecodedInBoundedChunks` | Decoding and private playback URL covered; audible playback/audio routes need physical-device verification |
| Outgoing share/export | App presents `UIActivityViewController` for the selected private media URL | Implementation inspected; actual destination-provider behavior and cancellation require device testing |
| Delete | `testDeleteRemovesManagedMediaAndCatalogEntry` | Media and catalog removal covered |
| Retention | `testRetentionRemovesExpiredMediaAndCatalogEntry` | Deterministic expiry and deletion covered |
| Interrupted operation recovery | `testMaintenanceRemovesOnlyKnownOrphansAndAbandonedStaging`, `testPartialCopyFailureRemovesStagedBytesAndDoesNotCommit` | Simulated partial copy cleanup and next-maintenance reconciliation covered; process kill/OS lease expiry require device testing |
| Cancellation | `testCancelledImportCreatesNoStagingOrLibraryRecord`, `testProviderCancellationDuringCopyDiscardsStagingAndPreservesSource`, `testFilesPickerCancellationIsNotReportedAsAnImportError` | Pre-copy cancellation is deterministic and picker cancellation is not marked as an error; cancellation during a synchronous File Provider copy is observed after the copy returns and the staged file is discarded |
| Malformed / corrupt audio | `testTruncatedAudioPayloadIsRejectedAndStagingIsCleaned`, `testUnknownContainerIsRejectedAndStagingIsCleaned`, `testFilenameContainerMismatchIsRejectedBeforeCommit`, `testWAVDeclaredDataChunkBeyondPhysicalFileIsRejected`, `testEmptySourceIsRejectedBeforeStaging` | Rejected inputs do not become visible library records |
| Files-provider failure | `testUnavailableFilesProviderSourceLeavesNoPartialRecord` | Missing/unavailable source is simulated; actual iCloud/File Provider extension errors require device testing |
| Insufficient storage | `testLowStorageIsReportedBeforeCopyAndStagingRemainsEmpty` | Available-space provider is injected; actual device free-space behavior needs device testing |
| Import provenance | `testImportPersistsUserSelectedSourceWithoutInventingCallMetadata`, `testInvalidCatalogImportSourceFailsClosed` | Persists and validates only user-selected source category; legacy records remain unknown (`nil`) rather than receiving fabricated origin data |

## Offline boundary

- `project.yml` defines only the iOS app target, app-hosted XCTest target and local `CallRecorderCore` package dependency.
- `Packages/CallRecorderCore/Package.swift` has no external package dependencies.
- The app source search found no `URLSession` references. The local import, catalog, playback, delete and export path does not call backend endpoints.
- `.github/workflows/ios-app.yml` runs the simulator build and app-hosted XCTest automatically for app-owned pull-request changes and main pushes. It does not install or invoke Python/Twilio/AWS/Terraform/backend services or require their secrets.
- The repository-wide Release Preflight still has separate backend/PostgreSQL and Terraform jobs. Their results are not the evidence for local Audio Vault acceptance; use the dedicated iOS app workflow for that acceptance.
- GitHub checkout and the hosted Xcode toolchain are CI infrastructure; they are not app runtime dependencies.
- Offline device acceptance still requires installing the app, enabling Airplane Mode, disabling Wi-Fi/cellular data and repeating import, library, playback, delete and export to an on-device destination.

## Manual physical-iPhone checklist

Record device model, exact iOS version/build, app commit/build, test date, outcome and sanitized evidence. Never attach private audio or personal call data.

### Files and provider behavior
- [ ] Import one supported audio file from On My iPhone.
- [ ] Import from iCloud Drive after the file is downloaded.
- [ ] Import a cloud-only file and observe provider download/progress behavior.
- [ ] Import multiple files containing one valid file, one duplicate, one unsupported file and one unavailable provider item; verify each result is accounted for and successful imports remain available.
- [ ] Cancel the Files picker before selection and verify no library mutation.
- [ ] Revoke/move the source during provider access where safely reproducible; verify a clear per-file error and no partial item.
- [ ] Verify incoming Share Sheet import is not offered/claimed until a separately implemented Share Extension exists.

### Offline and media behavior
- [ ] Enable Airplane Mode, disable Wi-Fi and cellular data, then import, browse, play, seek, share to an on-device destination and delete.
- [ ] Verify playback through speaker and headphones; unplug/re-route audio during playback and confirm safe pause behavior.
- [ ] Verify playback interruption by a system audio interruption and confirm no automatic resume.
- [ ] Export through the outgoing system share sheet to Files and cancel the sheet; confirm the original library item remains intact.
- [ ] Verify the app does not upload media or require an account.

### Storage, lifecycle and recovery
- [ ] Repeat import with low free storage; verify actionable failure and no visible partial library entry.
- [ ] Background the app during a large import, allow the background lease to expire, then foreground and verify staging reconciliation.
- [ ] Force-quit/relaunch during a copy where safely reproducible; verify completed records remain valid and incomplete staging is cleaned.
- [ ] Lock the device and verify complete file protection; after reboot, verify expected first-unlock behavior.
- [ ] Test deletion while playback or the share sheet is active; confirm stale media is not reopened.
- [ ] Test 30/90/365-day retention with controlled test data and verify the selected policy is local and opt-in.

### Accessibility
- [ ] Complete `docs/testing/ios-accessibility-review.md` with VoiceOver enabled.
- [ ] Verify import progress, per-file failures, library entries, playback, seeking, share, retention and deletion are announced meaningfully.
- [ ] Verify largest Dynamic Type sizes, landscape, Switch Control, Voice Control and Reduce Motion.
- [ ] Confirm no status relies on color alone.

## Evidence classes — do not conflate

| Evidence class | What it proves | What it does not prove |
|---|---|---|
| Swift Package | Core package compiles and its XCTest suite passes | App UI, simulator, device, signing or distribution |
| Simulator | App target builds and supported app-hosted XCTest passes on named simulator runtime | Files provider behavior on a real device, physical playback, VoiceOver hardware behavior or carrier audio |
| Physical iPhone | The exact installed build works on the recorded device/iOS tuple | Valid signing provenance unless certificate/profile are separately verified; marketplace acceptance |
| Signing / IPA | A signed archive/IPA was exported and its certificate/profile identity and validity were checked | Installation success or TestFlight/marketplace acceptance |
| TestFlight | Apple processed the build and made it available to the authorized tester group | SibApp/Sibche acceptance or native SIM recording |
| Marketplace | The named marketplace accepted the exact submitted package and the installed build passed its smoke test | Acceptance by another marketplace or native Phone.app capture |

No acceptance stage may be inferred from an earlier stage.

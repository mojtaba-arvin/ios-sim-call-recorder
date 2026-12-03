# Offline Audio Vault acceptance matrix

**Scope:** the local iOS import/library companion only. This matrix does not certify native Phone.app/SIM call capture, carrier behavior, a signed IPA, TestFlight, or marketplace acceptance.

## Automated acceptance matrix

The app has two automated test targets: `CallRecorderAppTests` (service/unit tests in `Apps/CallRecorderApp/Tests`) and `CallRecorderAppUITests` (simulator UI acceptance in `Apps/CallRecorderApp/UITests/AudioVaultAcceptanceUITests.swift`). The UI suite uses generated synthetic WAV fixtures; the service suite covers synthetic M4A, MP3, WAV, CAF and AIFF. Share Extension inbox and service-integration tests use isolated local storage. All tests require no private audio, credentials, network service or live provider. PR #220 (merged as `5460838d4e4cabed27f3b6ee3241639f714f4195`) adds full AVFoundation import/decode coverage for all five advertised containers.

| Capability / failure | Automated evidence | Current status / boundary |
|---|---|---|
| Files import | `testFirstImportSeedsKnownGoodBackup`, `testLongAudioIsDecodedInBoundedChunks` | Service-level local file import covered; real Files/File Provider security-scoped behavior still requires iPhone testing |
| Actual container decoding | `testImportDecodesDeterministicM4AWAVCAFAndAIFFFixtures` (including embedded synthetic MP3) | Full import-service path, managed-media reopen and actual AVFoundation frame decoding for all five advertised containers; PR #220 merged |
| Malformed compressed audio | `testTruncatedM4APayloadIsRejectedWithoutPartialCatalogOrMedia` | Truncated M4A is rejected and leaves no staging file, managed media or catalog |
| Multi-select / per-file reporting | `testImportBatchReportListsEveryFailureSeparately`; `ImportBatchReport` is used by the sequential per-URL loop | All file failures are listed separately in the transient status message; UI-level multi-selection still needs manual device verification |
| Incoming Share Sheet import | `ShareImportInboxTests` plus `testShareInboxUsesExistingImportServiceAndRecordsShareProvenance`; `CallRecorderShareExtension` target | Implemented as a single-item extension limited to the five supported audio container UTIs (M4A, MP3, WAV, CAF and AIFF). The extension stages a protected App Group handoff; the app imports through the existing `RecordingImportService`. Physical provider activation and signed App Group entitlement verification remain pending in #222 |
| Duplicate detection | `testIdenticalAudioIsNotImportedTwiceEvenWhenFilenameDiffers`, `testConcurrentImportsOfIdenticalAudioCommitExactlyOneItem` | Deterministic SHA-256 deduplication covered |
| Library / catalog | `testFirstImportSeedsKnownGoodBackup`, `testCorruptPrimaryRestoresValidatedBackup`, `testMissingCatalogCopiesFailClosedWhenManagedMediaExists`, `testInvalidPrimaryAndBackupFailClosedWithoutDeletingMedia`, `testInvalidCatalogExtensionFailsClosedBeforePathConstruction` | Local catalog and fail-closed recovery covered |
| Playback lookup | `testLongAudioIsDecodedInBoundedChunks` | Decoding and private playback URL covered; audible playback/audio routes need physical-device verification |
| Playback request lifecycle | `testNewPlaybackRequestInvalidatesEarlierLookup`, `testStaleLookupCompletionCannotClearNewerPlaybackRequest`, `testDeleteInvalidatesOnlyTheMatchingInFlightPlaybackRequest`, `testRetentionReconciliationInvalidatesOnlyMissingRecording`, `testViewTeardownInvalidatesAllPlaybackRequests`, `testFinishingCurrentPlaybackRequestClearsGate` | Stale asynchronous AVPlayer file lookups are rejected after a newer request, delete, retention reconciliation or teardown; does not prove audible output, route changes or interruption behavior |
| Outgoing share/export | `testOutgoingShareSheetCanBeOpenedAndDismissedWithoutDeletingRecording` exercises the system share sheet with a generated fixture | Simulator verifies presentation/dismissal and library preservation; actual destination-provider write/read remains device-only |
| Delete | `testDeleteRemovesManagedMediaAndCatalogEntry` | Media and catalog removal covered |
| Retention | `testRetentionRemovesExpiredMediaAndCatalogEntry` | Deterministic expiry and deletion covered |
| Interrupted operation recovery | `testMaintenanceRemovesOnlyKnownOrphansAndAbandonedStaging`, `testPartialCopyFailureRemovesStagedBytesAndDoesNotCommit` | Simulated partial copy cleanup and next-maintenance reconciliation covered; process kill/OS lease expiry require device testing |
| Cancellation | `testCancelledImportCreatesNoStagingOrLibraryRecord`, `testProviderCancellationDuringCopyDiscardsStagingAndPreservesSource`, `testFilesPickerCancellationIsNotReportedAsAnImportError` | Pre-copy cancellation is deterministic and picker cancellation is not marked as an error; cancellation during a synchronous File Provider copy is observed after the copy returns and the staged file is discarded |
| Malformed / corrupt audio | `testTruncatedAudioPayloadIsRejectedAndStagingIsCleaned`, `testUnknownContainerIsRejectedAndStagingIsCleaned`, `testFilenameContainerMismatchIsRejectedBeforeCommit`, `testWAVDeclaredDataChunkBeyondPhysicalFileIsRejected`, `testEmptySourceIsRejectedBeforeStaging` | Truncated uncompressed WAV and other malformed inputs are rejected without partial media/catalog state |
| Files-provider failure | `testUnavailableFilesProviderSourceLeavesNoPartialRecord` | Missing/unavailable source is simulated; actual iCloud/File Provider extension errors require device testing |
| Insufficient storage | `testLowStorageIsReportedBeforeCopyAndStagingRemainsEmpty` | Available-space provider is injected; actual device free-space behavior needs device testing |
| Import provenance | `testImportPersistsUserSelectedSourceWithoutInventingCallMetadata`, `testInvalidCatalogImportSourceFailsClosed` | Persists and validates only user-selected source category; legacy records remain unknown (`nil`) rather than receiving fabricated origin data |

## Simulator UI acceptance

`CallRecorderAppUITests` is included in the `CallRecorderApp` scheme alongside the app-hosted unit tests. The Debug-only `--ui-testing` launch hook clears only the app's own Application Support vault; `--ui-testing-seed-recording` creates and imports ordered one- and two-second silent synthetic WAV fixtures. These arguments are not used in Release builds and never access user-selected or private audio.

The UI suite verifies initial import/status accessibility, search filtering, deterministic sort interactions and retention controls, outgoing share-sheet presentation/dismissal without deleting the item, and primary-action reachability at an accessibility Dynamic Type size. This is simulator accessibility-tree evidence, not a substitute for VoiceOver interaction on a physical iPhone.

## Offline boundary

- `project.yml` defines the iOS app target, audio Share Extension, app-hosted unit-test target, dedicated UI-test target and local `CallRecorderCore` package dependency. The app and extension share only the private `group.com.mojtabaarvin.callrecorder` handoff container.
- `Packages/CallRecorderCore/Package.swift` has no external package dependencies.
- The app source search found no `URLSession` references. The local import, catalog, playback, delete and export path does not call backend endpoints.
- `.github/workflows/release-preflight.yml` is the canonical automatic PR/main gate for app-hosted XCTest on named iPhone 16 and iPhone 16 Pro simulator destinations. `.github/workflows/ios-app.yml` remains available through manual dispatch for focused app-only diagnostics; it is not an automatic duplicate. Neither path installs or invokes Python/Twilio/AWS/Terraform/backend services in the app runtime or requires their secrets.
- The repository-wide Release Preflight still has separate backend/PostgreSQL and Terraform jobs. Their results are not the evidence for local Audio Vault acceptance; use its named iPhone simulator XCTest jobs for app acceptance evidence.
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
- [ ] After installing a signed build, execute the incoming Share Extension provider/entitlement scenarios tracked in #222; simulator inbox tests do not prove physical provider activation.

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


## Physical-device execution record (complete per device/build)

Do not mark this section complete from simulator results. Run on a real iPhone with a build whose commit SHA is recorded. Use synthetic/public test audio only; do not capture or attach private calls, caller data or personal recordings.

Record one row per scenario:

| Field | Required value |
|---|---|
| Test run ID | Unique local identifier, e.g. `iphone-2026-12-02-01` |
| Device | Exact iPhone model and hardware generation |
| OS | Exact iOS version and build number |
| App | Installed app version, build number and full source commit SHA |
| Install route | Xcode development / verified signed IPA / TestFlight / marketplace (name it) |
| Network state | Airplane Mode on/off; Wi-Fi and cellular data state recorded separately |
| Test data | Synthetic fixture name, codec/container, duration and byte size |
| Scenario | Checklist item ID below |
| Result | PASS / FAIL / BLOCKED / NOT RUN |
| Evidence | Sanitized screenshot/log filename and exact observation; never attach private audio |
| Follow-up | Reproduction steps and linked issue for any failure |

### Offline mode — device-only

- [ ] **OFF-01:** Install/launch the recorded build, enable Airplane Mode, then explicitly disable Wi-Fi and Bluetooth if the test requires no radio connectivity; confirm Wi-Fi and cellular data are unavailable in Control Center/Settings.
- [ ] **OFF-02:** With networking unavailable, import a local file, browse/search the library, play/seek, export to an on-device Files location and delete. Expected: each operation completes without login, backend request, network prompt or cloud dependency.
- [ ] **OFF-03:** Relaunch while still offline. Expected: catalog and retained files remain available; no sign-in gate or remote refresh is required.

### Files and File Provider — device-only

- [ ] **FILES-01:** Import a supported audio file from **On My iPhone**. Expected: exactly one new library entry, correct duration/size, source file unchanged.
- [ ] **FILES-02:** Import a downloaded iCloud Drive file. Expected: provider access completes and one managed private copy is committed.
- [ ] **FILES-03:** Import a cloud-only iCloud Drive file. Record whether iOS downloads it, progress/latency and any provider prompt. Expected: success only after coordinated access completes; otherwise a clear per-file failure with no partial catalog item.
- [ ] **FILES-04:** Multi-select valid, duplicate, unsupported and unavailable files together. Expected: each input has an individual outcome; successful imports remain usable; duplicates do not create a second entry.
- [ ] **FILES-05:** Cancel the picker before selecting. Expected: no error state, no staging residue and no catalog mutation.
- [ ] **FILES-06:** If safely reproducible, move/revoke/unmount a provider source during access. Expected: a clear per-file error, source preserved and no visible partial library record. Record the provider and exact reproduction; do not simulate by deleting unrelated user files.

### AVPlayer playback and audio routes — device-only

- [ ] **AUDIO-01:** Play a known-good fixture through the built-in speaker. Confirm audible output, correct recording selection, pause/resume, seek and end-of-file reset.
- [ ] **AUDIO-02:** Repeat with wired/USB-C headphones and Bluetooth output where available. Record route and whether both channels are audible; do not infer carrier or call-audio capture.
- [ ] **AUDIO-03:** Disconnect headphones during playback. Expected: playback pauses and does not unexpectedly route private audio to the speaker.
- [ ] **AUDIO-04:** Trigger a system audio interruption (for example, an allowed alarm or another media app). Expected: playback pauses and does not automatically resume when the interruption ends.
- [ ] **AUDIO-05:** Delete the currently selected/playing item. Expected: playback stops, stale lookup cannot reopen the deleted file, and the library no longer lists it.
- [ ] **AUDIO-06:** Test silent/corrupt/unsupported media. Expected: an actionable failure; no false playing state or persistent partial library record.

### Outgoing Share Sheet — device-only

- [ ] **SHARE-01:** Open the outgoing system Share Sheet for a known-good item. Expected: the selected private media URL is offered; the library item remains unchanged.
- [ ] **SHARE-02:** Save/export to an on-device Files destination. Expected: exported file exists and can be reopened independently; compare byte size and, where appropriate, SHA-256 with the managed source.
- [ ] **SHARE-03:** Cancel/dismiss the Share Sheet. Expected: no deletion, catalog mutation or partial export in the library.
- [ ] **SHARE-04:** Delete the selected item while the share sheet is active if iOS permits the interaction. Expected: app invalidates the stale share request and does not present/reopen a deleted item.
- [ ] **SHARE-05:** Verify no upload/account is required for local Files export. Any third-party destination that requires a network is recorded separately from local app capability.

### Incoming Share Extension — device-only

The incoming Share Extension is implemented separately from outgoing export. Automated tests cover inbox publication/removal, unsupported and empty files, directory masquerading as audio, orphan cleanup after interrupted handoff, and the full inbox-to-RecordingImportService path with `.shareSheet` provenance. The extension accepts one audio provider item (including multiple audio-compatible representations), rejects mixed/multi-file payloads, and does not write the recording catalog.

- [ ] **SHARE-IN-01:** On a physical iPhone, share one supported audio file from Files or Voice Memos. Expected: the extension is offered only for M4A, MP3, WAV, CAF and AIFF, not unrelated/unsupported audio or other media; Post stages the item and returning to Call Recorder imports it through the normal validator/catalog.
- [ ] **SHARE-IN-02:** Cancel the extension before Post. Expected: no App Group inbox item and no catalog mutation.
- [ ] **SHARE-IN-03:** Try unsupported, mixed-type and multi-file selections. Expected: the extension is not offered or rejects the payload; no partial inbox/catalog item.
- [ ] **SHARE-IN-04:** Repeat in Airplane Mode with Wi-Fi/cellular disabled. Expected: local handoff and import do not require a backend/account.
- [ ] **SHARE-IN-05:** Inspect the signed app and `.appex` entitlements/provisioning profiles; both must authorize `group.com.mojtabaarvin.callrecorder`.
- [ ] **SHARE-IN-06:** Force-quit after a successful handoff but before app import, then relaunch. Expected: the queue is reconciled once and duplicate detection prevents duplicate catalog records.
- [ ] **SHARE-IN-07:** Share a corrupt/truncated supported-container file. Expected: normal import validation rejects it without partial managed media/catalog state.

These real-provider and signing checks are tracked in #222. A successful unsigned archive or simulator inbox test is not a physical-device PASS.

### VoiceOver and accessibility — device-only

- [ ] **AX-01:** Enable VoiceOver before launch. Verify screen title, import action, progress/status, each library item and its date/duration/size are announced in a meaningful order.
- [ ] **AX-02:** Import a valid file, a duplicate and a malformed file. Expected: completion, duplicate and error outcomes are announced, not communicated only by color or animation.
- [ ] **AX-03:** Verify play/pause, seek position/time, share, retention and delete labels/hints; operate all without sight.
- [ ] **AX-04:** Repeat at the largest accessibility Dynamic Type size. Verify controls/status are not clipped and the list remains navigable.
- [ ] **AX-05:** Check Switch Control, Voice Control and Reduce Motion where available. Record unavailable features as BLOCKED, not PASS.

### Force-quit, background and recovery — device-only

- [ ] **REC-01:** Start importing a large synthetic fixture, then force-quit the app from the app switcher during the copy if the timing is reproducible. Relaunch. Expected: completed catalog entries remain valid; abandoned staging is removed; no partial library entry appears; original source remains intact.
- [ ] **REC-02:** Repeat with the app backgrounded and allow its background execution lease to expire. Record whether iOS suspends/terminates the process. Expected after relaunch: the same completed/incomplete distinction as REC-01.
- [ ] **REC-03:** Force-quit after a successful import and relaunch. Expected: the completed item remains playable and shareable.
- [ ] **REC-04:** Lock the device during an import/playback, then unlock. Record first-unlock/file-protection behavior; do not mark as passed if the test never exercised the locked state.
- [ ] **REC-05:** Repeat delete/retention followed by relaunch. Expected: expired/deleted items do not reappear and catalog/media remain consistent.

### Device-run sign-off

For every PASS, include the exact device/OS/build tuple, full commit SHA, scenario ID, date and sanitized evidence. A failed or blocked scenario stays open with a reproduction or blocker. Do not combine multiple device models or builds into one evidence row. Do not use a simulator, source inspection or fixture-only XCTest as a substitute for any item marked device-only.

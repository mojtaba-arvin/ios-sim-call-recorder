import AVFoundation
import CallRecorderCore
import XCTest
@testable import CallRecorder

final class RecordingImportServiceTests: XCTestCase {
    private var temporaryRoot: URL!
    private var catalogDirectory: URL!
    private var recordingsDirectory: URL!
    private var stagingDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CallRecorderTests-\(UUID().uuidString)", isDirectory: true)
        catalogDirectory = temporaryRoot.appendingPathComponent("Catalog", isDirectory: true)
        recordingsDirectory = temporaryRoot.appendingPathComponent("Recordings", isDirectory: true)
        stagingDirectory = temporaryRoot.appendingPathComponent("Staging", isDirectory: true)
        try FileManager.default.createDirectory(at: catalogDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: recordingsDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let temporaryRoot {
            try? FileManager.default.removeItem(at: temporaryRoot)
        }
        try super.tearDownWithError()
    }

    func testImportBatchReportListsEveryFailureSeparately() {
        let report = ImportBatchReport(
            importedCount: 1,
            duplicateCount: 1,
            failures: [
                ImportFileFailure(fileName: "broken.wav", message: "Audio data is unreadable."),
                ImportFileFailure(fileName: "provider.m4a", message: "The file provider is unavailable.")
            ]
        )

        XCTAssertTrue(report.isError)
        XCTAssertTrue(report.statusMessage.contains("Imported 1 recording(s)."))
        XCTAssertTrue(report.statusMessage.contains("Skipped 1 duplicate(s)."))
        XCTAssertTrue(report.statusMessage.contains("broken.wav: Audio data is unreadable."))
        XCTAssertTrue(report.statusMessage.contains("provider.m4a: The file provider is unavailable."))
    }

    func testFilesPickerCancellationIsNotReportedAsAnImportError() {
        XCTAssertTrue(isImportPickerCancellation(CancellationError()))
        XCTAssertTrue(isImportPickerCancellation(CocoaError(.userCancelled)))
        XCTAssertFalse(isImportPickerCancellation(CocoaError(.fileReadNoSuchFile)))
    }

    func testShareInboxUsesExistingImportServiceAndRecordsShareProvenance() async throws {
        let originalURL = temporaryRoot.appendingPathComponent("shared-source.wav")
        try writeValidWAV(to: originalURL)

        let inbox = ShareImportInbox(
            containerURL: temporaryRoot.appendingPathComponent("shared-app-group"),
            protectFiles: false
        )
        let item = try inbox.enqueue(from: originalURL)
        let serviceRoot = temporaryRoot.appendingPathComponent("share-import-storage")
        let service = RecordingImportService(storageRootURL: serviceRoot)

        let imported = try await service.importRecording(
            from: inbox.fileURL(for: item),
            source: .shareSheet
        )
        XCTAssertEqual(imported.source, RecordingImportSource.shareSheet.rawValue)

        let library = try await service.recordings()
        XCTAssertEqual(library.map(\.id), [imported.id])
        let catalogURL = serviceRoot.appendingPathComponent("Catalog/recordings.json")
        let catalogData = try Data(contentsOf: catalogURL)
        let catalog = try JSONDecoder().decode([ImportedRecording].self, from: catalogData)
        XCTAssertEqual(catalog.first?.source, RecordingImportSource.shareSheet.rawValue)

        inbox.remove(item)
        XCTAssertTrue(try inbox.pendingItems().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: originalURL.path))
    }

    func testFailedShareImportKeepsInboxOriginalForRetry() async throws {
        let originalURL = temporaryRoot.appendingPathComponent("invalid-shared.wav")
        try Data("not a valid WAV payload".utf8).write(to: originalURL)

        let inbox = ShareImportInbox(
            containerURL: temporaryRoot.appendingPathComponent("retry-shared-app-group"),
            protectFiles: false
        )
        let item = try inbox.enqueue(from: originalURL)
        let service = RecordingImportService(
            storageRootURL: temporaryRoot.appendingPathComponent("retry-share-import-storage")
        )

        do {
            _ = try await service.importRecording(
                from: inbox.fileURL(for: item),
                source: .shareSheet
            )
            XCTFail("Malformed shared audio must be rejected")
        } catch {
            XCTAssertTrue(FileManager.default.fileExists(atPath: inbox.fileURL(for: item).path))
            XCTAssertEqual(try inbox.pendingItems(), [item])
        }
    }

    func testImportPersistsUserSelectedSourceWithoutInventingCallMetadata() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("source-provenance.wav")
        try writeValidWAV(to: sourceURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        let imported = try await service.importRecording(from: sourceURL, source: .filesApp)
        XCTAssertEqual(imported.source, RecordingImportSource.filesApp.rawValue)

        let catalogData = try Data(contentsOf: catalogDirectory.appendingPathComponent("recordings.json"))
        let catalog = try JSONDecoder().decode([ImportedRecording].self, from: catalogData)
        XCTAssertEqual(catalog.first?.source, RecordingImportSource.filesApp.rawValue)

        let serialized = String(decoding: catalogData, as: UTF8.self).lowercased()
        XCTAssertFalse(serialized.contains("caller"))
        XCTAssertFalse(serialized.contains("phonenumber"))
        XCTAssertFalse(serialized.contains("consent"))
        XCTAssertFalse(serialized.contains("sim"))
        XCTAssertFalse(serialized.contains("capture"))
    }

    func testCancelledImportCreatesNoStagingOrLibraryRecord() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("cancelled.wav")
        try writeValidWAV(to: sourceURL)
        let service = RecordingImportService(storageRootURL: temporaryRoot)

        let task = Task<ImportedRecording, Error> {
            withUnsafeCurrentTask { currentTask in
                currentTask?.cancel()
            }
            return try await service.importRecording(from: sourceURL, source: .filesApp)
        }

        do {
            _ = try await task.value
            XCTFail("A cancelled import must not begin copying")
        } catch is CancellationError {
            // Expected: cancellation is checked before staging or catalog mutation.
        }

        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: catalogDirectory.appendingPathComponent("recordings.json").path
        ))
    }

    func testProviderCancellationDuringCopyDiscardsStagingAndPreservesSource() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("cancel-after-copy.wav")
        try writeValidWAV(to: sourceURL)
        let originalSource = try Data(contentsOf: sourceURL)

        let service = RecordingImportService(
            storageRootURL: temporaryRoot,
            copyOperation: { _, destinationURL in
                try Data("partial copy before provider cancellation".utf8).write(to: destinationURL)
                throw CancellationError()
            }
        )

        do {
            _ = try await service.importRecording(from: sourceURL, source: .filesApp)
            XCTFail("Cancellation during the coordinated copy must discard staging")
        } catch is CancellationError {
            // Expected: provider cancellation after a partial write prevents commit.
        }

        XCTAssertEqual(try Data(contentsOf: sourceURL), originalSource)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
    }

    func testPartialCopyFailureRemovesStagedBytesAndDoesNotCommit() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("interrupted-copy.wav")
        try writeValidWAV(to: sourceURL)

        let service = RecordingImportService(
            storageRootURL: temporaryRoot,
            copyOperation: { _, destinationURL in
                try Data("partial-copy".utf8).write(to: destinationURL)
                throw CocoaError(.fileWriteOutOfSpace)
            }
        )

        let originalSource = try Data(contentsOf: sourceURL)
        do {
            _ = try await service.importRecording(from: sourceURL, source: .filesApp)
            XCTFail("A copy that fails after writing partial bytes must not commit")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileWriteOutOfSpace)
        }

        XCTAssertEqual(try Data(contentsOf: sourceURL), originalSource)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: catalogDirectory.appendingPathComponent("recordings.json").path
        ))
    }

    func testUnavailableFilesProviderSourceLeavesNoPartialRecord() async throws {
        let missingURL = temporaryRoot.appendingPathComponent("provider-unavailable.wav")
        let service = RecordingImportService(storageRootURL: temporaryRoot)

        do {
            _ = try await service.importRecording(from: missingURL, source: .filesApp)
            XCTFail("A missing Files-provider URL must be reported")
        } catch {
            // File-provider and NSFileCoordinator error domains vary by OS version.
            XCTAssertFalse(error is CancellationError)
        }

        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
    }

    func testDeleteRemovesManagedMediaAndCatalogEntry() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("delete-me.wav")
        try writeValidWAV(to: sourceURL)
        let service = RecordingImportService(storageRootURL: temporaryRoot)
        let imported = try await service.importRecording(from: sourceURL, source: .filesApp)
        let managedURL = try await service.playbackURL(for: imported.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: managedURL.path))

        try await service.deleteRecording(id: imported.id)

        XCTAssertFalse(FileManager.default.fileExists(atPath: managedURL.path))
        let remainingRecordings = try await service.recordings()
        XCTAssertTrue(remainingRecordings.isEmpty)
        do {
            _ = try await service.playbackURL(for: imported.id)
            XCTFail("Deleted recordings must no longer resolve for playback or export")
        } catch let error as RecordingImportServiceError {
            guard case .recordingNotFound = error else {
                return XCTFail("Expected recordingNotFound, got \(error)")
            }
        }
    }

    func testFirstImportSeedsKnownGoodBackup() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("sample.wav")
        try writeValidWAV(to: sourceURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        let imported = try await service.importRecording(from: sourceURL, source: .filesApp)
        XCTAssertGreaterThanOrEqual(imported.durationSeconds, 1.0)

        let primary = try Data(contentsOf: catalogDirectory.appendingPathComponent("recordings.json"))
        let backup = try Data(contentsOf: catalogDirectory.appendingPathComponent("recordings.json.backup"))
        XCTAssertEqual(
            try JSONDecoder().decode([ImportedRecording].self, from: primary),
            try JSONDecoder().decode([ImportedRecording].self, from: backup)
        )
        XCTAssertFalse(String(decoding: primary, as: UTF8.self).contains("sample.wav"))
        let storedFiles = try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertEqual(storedFiles.count, 1)
        XCTAssertEqual(storedFiles[0].deletingPathExtension().lastPathComponent, imported.id.uuidString)
    }

    func testIdenticalAudioIsNotImportedTwiceEvenWhenFilenameDiffers() async throws {
        let firstURL = temporaryRoot.appendingPathComponent("first-copy.wav")
        let secondURL = temporaryRoot.appendingPathComponent("renamed-copy.wav")
        try writeValidWAV(to: firstURL)
        try FileManager.default.copyItem(at: firstURL, to: secondURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        let first = try await service.importRecording(from: firstURL, source: .filesApp)
        XCTAssertEqual(first.contentSHA256?.count, 64)

        // Simulate a catalog written by the previous app version, before
        // content hashes existed. The next import must backfill it safely.
        let catalogURL = catalogDirectory.appendingPathComponent("recordings.json")
        var legacyCatalog = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [[String: Any]]
        )
        legacyCatalog[0].removeValue(forKey: "contentSHA256")
        legacyCatalog[0].removeValue(forKey: "source")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyCatalog)
        try legacyData.write(to: catalogURL, options: .atomic)

        do {
            _ = try await service.importRecording(from: secondURL, source: .filesApp)
            XCTFail("Identical audio content must not create a second library item")
        } catch let error as RecordingImportServiceError {
            guard case .duplicateRecording = error else {
                return XCTFail("Expected duplicateRecording, got \(error)")
            }
        }

        let library = try await service.recordings()
        XCTAssertEqual(library.count, 1)
        XCTAssertEqual(library.first?.id, first.id)
        XCTAssertEqual(library.first?.contentSHA256?.count, 64)
        XCTAssertNil(library.first?.source, "Legacy imports must remain unknown rather than receiving fabricated provenance")
        let storedFiles = try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertEqual(storedFiles.count, 1)
        let stagedFiles = try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(stagedFiles.isEmpty)
    }

    func testImportDecodesDeterministicM4AWAVCAFAndAIFFFixtures() async throws {
        // Synthetic AAC/PCM fixtures are generated with AVFoundation. MP3 uses a tiny
        // embedded synthetic 440 Hz tone because AVFoundation has no portable MP3 encoder.
        for container in RecordingAudioContainer.allCases {
            let sourceURL = temporaryRoot.appendingPathComponent("fixture.\(container.rawValue)")
            if container == .mp3 {
                try writeValidMP3(to: sourceURL)
            } else {
                try writeValidAudio(to: sourceURL, container: container)
            }

            let service = RecordingImportService(storageRootURL: temporaryRoot)
            let imported = try await service.importRecording(from: sourceURL, source: .filesApp)
            XCTAssertEqual(imported.fileExtension, container.rawValue)
            XCTAssertGreaterThan(imported.durationSeconds, 0)

            let managedURL = try await service.playbackURL(for: imported.id)
            let decoded = try AVAudioFile(forReading: managedURL)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(
                pcmFormat: decoded.processingFormat,
                frameCapacity: AVAudioFrameCount(min(decoded.length, 4_096))
            ))
            try decoded.read(into: buffer)
            XCTAssertGreaterThan(buffer.frameLength, 0, "Imported \(container.rawValue) must decode actual frames")
        }

        let library = try await RecordingImportService(storageRootURL: temporaryRoot).recordings()
        XCTAssertEqual(Set(library.map(\.fileExtension)), Set(["m4a", "mp3", "wav", "caf", "aiff"]))
    }

    func testTruncatedM4APayloadIsRejectedWithoutPartialCatalogOrMedia() async throws {
        let validURL = temporaryRoot.appendingPathComponent("valid.m4a")
        try writeValidAudio(to: validURL, container: .m4a)
        let validData = try Data(contentsOf: validURL)
        XCTAssertGreaterThan(validData.count, 128)
        let truncatedURL = temporaryRoot.appendingPathComponent("truncated.m4a")
        try Data(validData.prefix(validData.count * 3 / 4)).write(to: truncatedURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        do {
            _ = try await service.importRecording(from: truncatedURL, source: .filesApp)
            XCTFail("A truncated compressed M4A payload must not be committed")
        } catch let error as RecordingImportServiceError {
            guard case .unreadableAudio = error else {
                return XCTFail("Expected unreadableAudio, got \(error)")
            }
        }

        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: catalogDirectory.appendingPathComponent("recordings.json").path
        ))
    }

    func testTruncatedAudioPayloadIsRejectedAndStagingIsCleaned() async throws {
        let validURL = temporaryRoot.appendingPathComponent("valid.wav")
        try writeValidWAV(to: validURL)
        var truncatedData = try Data(contentsOf: validURL)
        truncatedData.removeLast(1_024)
        let truncatedURL = temporaryRoot.appendingPathComponent("truncated.wav")
        try truncatedData.write(to: truncatedURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        do {
            _ = try await service.importRecording(from: truncatedURL, source: .filesApp)
            XCTFail("A truncated WAV payload must not be imported")
        } catch let error as RecordingImportServiceError {
            guard case .unreadableAudio = error else {
                return XCTFail("Expected unreadableAudio, got \(error)")
            }
        }

        let stagedFiles = try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        )
        let importedFiles = try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(stagedFiles.isEmpty)
        XCTAssertTrue(importedFiles.isEmpty)
    }

    func testLowStorageIsReportedBeforeCopyAndStagingRemainsEmpty() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("low-space.wav")
        try writeValidWAV(to: sourceURL)

        let service = RecordingImportService(
            storageRootURL: temporaryRoot,
            minimumFreeStorageBytes: 128 * 1_048_576,
            availableStorageProvider: { 1_024 }
        )
        do {
            _ = try await service.importRecording(from: sourceURL, source: .filesApp)
            XCTFail("An import must fail before copying when the safety reserve is unavailable")
        } catch let error as RecordingImportServiceError {
            guard case .insufficientStorage(let required, let available) = error else {
                return XCTFail("Expected insufficientStorage, got \(error)")
            }
            XCTAssertGreaterThan(required, available)
            XCTAssertEqual(available, 1_024)
        }

        let stagedFiles = try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        )
        let importedFiles = try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(stagedFiles.isEmpty)
        XCTAssertTrue(importedFiles.isEmpty)
    }

    func testEmptySourceIsRejectedBeforeStaging() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("empty.wav")
        try Data().write(to: sourceURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        do {
            _ = try await service.importRecording(from: sourceURL, source: .filesApp)
            XCTFail("An empty source must be rejected")
        } catch let error as RecordingImportServiceError {
            guard case .validation(.emptyFile) = error else {
                return XCTFail("Expected emptyFile, got \(error)")
            }
        }

        let stagedFiles = try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(stagedFiles.isEmpty)
    }

    func testUnknownContainerIsRejectedAndStagingIsCleaned() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("not-audio.wav")
        try Data("not an audio container".utf8).write(to: sourceURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        do {
            _ = try await service.importRecording(from: sourceURL, source: .filesApp)
            XCTFail("An unknown audio container must be rejected")
        } catch let error as RecordingImportServiceError {
            guard case .unsupportedContainer = error else {
                return XCTFail("Expected unsupportedContainer, got \(error)")
            }
        }

        let stagedFiles = try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        )
        let importedFiles = try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(stagedFiles.isEmpty)
        XCTAssertTrue(importedFiles.isEmpty)
    }

    func testFilenameContainerMismatchIsRejectedBeforeCommit() async throws {
        let validURL = temporaryRoot.appendingPathComponent("valid-container.wav")
        try writeValidWAV(to: validURL)
        let validWAV = try Data(contentsOf: validURL)
        XCTAssertEqual(String(decoding: validWAV.prefix(4), as: UTF8.self), "RIFF")

        let sourceURL = temporaryRoot.appendingPathComponent("misleading.m4a")
        try validWAV.write(to: sourceURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        do {
            _ = try await service.importRecording(from: sourceURL, source: .filesApp)
            XCTFail("A WAV payload named as M4A must be rejected")
        } catch let error as RecordingImportServiceError {
            guard case .validation(.extensionContainerMismatch) = error else {
                return XCTFail("Expected extensionContainerMismatch, got \(error)")
            }
        }

        let stagedFiles = try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        )
        let importedFiles = try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(stagedFiles.isEmpty)
        XCTAssertTrue(importedFiles.isEmpty)
    }

    func testWAVDeclaredDataChunkBeyondPhysicalFileIsRejected() async throws {
        let validURL = temporaryRoot.appendingPathComponent("valid-header.wav")
        try writeValidWAV(to: validURL)
        var data = try Data(contentsOf: validURL)
        let dataChunk = try XCTUnwrap(data.range(of: Data("data".utf8)))
        let lengthOffset = dataChunk.upperBound
        data.replaceSubrange(lengthOffset..<(lengthOffset + 4), with: [0xFF, 0xFF, 0xFF, 0x7F])
        let malformedURL = temporaryRoot.appendingPathComponent("invalid-chunk-length.wav")
        try data.write(to: malformedURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        do {
            _ = try await service.importRecording(from: malformedURL, source: .filesApp)
            XCTFail("A WAV data chunk extending beyond the physical file must be rejected")
        } catch let error as RecordingImportServiceError {
            guard case .unreadableAudio = error else {
                return XCTFail("Expected unreadableAudio, got \(error)")
            }
        }

        let stagedFiles = try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        )
        let importedFiles = try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertTrue(stagedFiles.isEmpty)
        XCTAssertTrue(importedFiles.isEmpty)
    }

    func testLongAudioIsDecodedInBoundedChunks() async throws {
        let sourceURL = temporaryRoot.appendingPathComponent("long.wav")
        try writeValidWAV(to: sourceURL, durationSeconds: 60)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        let imported = try await service.importRecording(from: sourceURL, source: .filesApp)

        XCTAssertEqual(imported.durationSeconds, 60, accuracy: 0.01)
        let playbackURL = try await service.playbackURL(for: imported.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: playbackURL.path))
    }

    func testCorruptPrimaryRestoresValidatedBackup() async throws {
        let entry = makeEntry()
        try writeCatalog([entry], named: "recordings.json.backup")
        try Data("{broken".utf8).write(to: catalogDirectory.appendingPathComponent("recordings.json"))
        try Data("audio".utf8).write(to: mediaURL(for: entry))

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        let result = try await service.recordings()

        XCTAssertEqual(result, [entry])
        let restored = try JSONDecoder().decode(
            [ImportedRecording].self,
            from: Data(contentsOf: catalogDirectory.appendingPathComponent("recordings.json"))
        )
        XCTAssertEqual(restored, [entry])
    }

    func testMissingCatalogCopiesFailClosedWhenManagedMediaExists() async throws {
        let orphanedMedia = recordingsDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")
        try Data("preserve this media".utf8).write(to: orphanedMedia)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        do {
            _ = try await service.recordings()
            XCTFail("Missing catalog copies with existing media must fail closed")
        } catch let error as RecordingImportServiceError {
            guard case .catalogCorrupted = error else {
                return XCTFail("Expected catalogCorrupted, got \(error)")
            }
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: orphanedMedia.path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: catalogDirectory.appendingPathComponent("recordings.json").path
        ))
    }

    func testInvalidPrimaryAndBackupFailClosedWithoutDeletingMedia() async throws {
        let entry = makeEntry()
        let media = mediaURL(for: entry)
        try Data("audio".utf8).write(to: media)
        try Data("{bad-primary".utf8).write(to: catalogDirectory.appendingPathComponent("recordings.json"))
        try Data("{bad-backup".utf8).write(to: catalogDirectory.appendingPathComponent("recordings.json.backup"))

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        do {
            _ = try await service.recordings()
            XCTFail("Expected corrupt catalog to fail closed")
        } catch {
            XCTAssertTrue(FileManager.default.fileExists(atPath: media.path))
        }
    }

    func testInvalidCatalogImportSourceFailsClosed() async throws {
        let entry = makeEntry(source: "phone-app-capture")
        try writeCatalog([entry], named: "recordings.json")
        let service = RecordingImportService(storageRootURL: temporaryRoot)

        do {
            _ = try await service.recordings()
            XCTFail("Unknown provenance must not be accepted as an imported-media source")
        } catch let error as RecordingImportServiceError {
            guard case .catalogCorrupted = error else {
                return XCTFail("Expected catalogCorrupted, got \(error)")
            }
        }
    }

    func testInvalidCatalogExtensionFailsClosedBeforePathConstruction() async throws {
        let entry = ImportedRecording(
            id: UUID(),
            fileExtension: "../../outside",
            byteCount: 5,
            durationSeconds: 1,
            importedAt: Date(),
            contentSHA256: nil
        )
        try writeCatalog([entry], named: "recordings.json")
        let service = RecordingImportService(storageRootURL: temporaryRoot)

        do {
            _ = try await service.recordings()
            XCTFail("Expected invalid catalog entry to be rejected")
        } catch {
            XCTAssertTrue(FileManager.default.fileExists(atPath: catalogDirectory.appendingPathComponent("recordings.json").path))
        }
    }

    func testRetentionRemovesExpiredMediaAndCatalogEntry() async throws {
        let entry = makeEntry(importedAt: Date(timeIntervalSince1970: 1))
        let media = mediaURL(for: entry)
        try Data("audio".utf8).write(to: media)
        try writeCatalog([entry], named: "recordings.json")

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        let result = try await service.recordings(retentionDays: 30)

        XCTAssertTrue(result.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: media.path))
    }

    func testMaintenanceRemovesOnlyKnownOrphansAndAbandonedStaging() async throws {
        let entry = makeEntry()
        try Data("referenced".utf8).write(to: mediaURL(for: entry))
        try writeCatalog([entry], named: "recordings.json")

        let orphan = recordingsDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")
        let unknown = recordingsDirectory.appendingPathComponent("keep-me.txt")
        let directoryNamedLikeAudio = recordingsDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")
        let staged = stagingDirectory.appendingPathComponent("partial-import")
        try Data("orphan".utf8).write(to: orphan)
        try Data("unknown".utf8).write(to: unknown)
        try FileManager.default.createDirectory(at: directoryNamedLikeAudio, withIntermediateDirectories: false)
        try Data("partial".utf8).write(to: staged)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        _ = try await service.recordings()

        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unknown.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directoryNamedLikeAudio.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
    }

    func testConcurrentImportsOfIdenticalAudioCommitExactlyOneItem() async throws {
        let firstURL = temporaryRoot.appendingPathComponent("concurrent-first.wav")
        let secondURL = temporaryRoot.appendingPathComponent("concurrent-second.wav")
        try writeValidWAV(to: firstURL)
        try FileManager.default.copyItem(at: firstURL, to: secondURL)

        let service = RecordingImportService(storageRootURL: temporaryRoot)
        let outcomes = await withTaskGroup(of: String.self, returning: [String].self) { group in
            group.addTask {
                do {
                    _ = try await service.importRecording(from: firstURL, source: .filesApp)
                    return "imported"
                } catch RecordingImportServiceError.duplicateRecording {
                    return "duplicate"
                } catch {
                    return "error: \(error)"
                }
            }
            group.addTask {
                do {
                    _ = try await service.importRecording(from: secondURL, source: .filesApp)
                    return "imported"
                } catch RecordingImportServiceError.duplicateRecording {
                    return "duplicate"
                } catch {
                    return "error: \(error)"
                }
            }

            var values: [String] = []
            for await value in group { values.append(value) }
            return values
        }

        XCTAssertEqual(outcomes.filter { $0 == "imported" }.count, 1, outcomes.joined(separator: ", "))
        XCTAssertEqual(outcomes.filter { $0 == "duplicate" }.count, 1, outcomes.joined(separator: ", "))
        XCTAssertFalse(outcomes.contains { $0.hasPrefix("error:") }, outcomes.joined(separator: ", "))

        let library = try await service.recordings()
        XCTAssertEqual(library.count, 1)
        XCTAssertEqual(library.first?.contentSHA256?.count, 64)

        let storedFiles = try FileManager.default.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: nil
        )
        let stagedFiles = try FileManager.default.contentsOfDirectory(
            at: stagingDirectory,
            includingPropertiesForKeys: nil
        )
        XCTAssertEqual(storedFiles.count, 1)
        XCTAssertTrue(stagedFiles.isEmpty)
    }

    private func writeValidMP3(to url: URL) throws {
        // Generated offline with FFmpeg/libmp3lame: 440 Hz sine, 0.5 s, mono,
        // 8 kHz, 16 kbit/s. This is synthetic test media, not a third-party recording.
        let fixture = """
        /+MoxAAdKKqIX08AAAubclAAfv379+/f3vSA8ePHjylLv379+/34bJBL+F+A7gLYEMMM463o8ePAQrB8/lDnygf6PfrBw5iAH31g4GMgD76wIc0A/yju/B8HAQBAEAQB8HwfB8CAgCAIBgHwfD8oCAY3/+D4PgQEAQBBwHB8H31Agk0i7wBAyE3/////AABM/+MoxA4dqdpsAZyQAAwRCoEMFhL9/j//5iMdGBA2eoVRocvaToPVpIIKHiEBndKWBiGARoHkgbSGzBZEFhX/4pEPlDVo5QoIUEQ0XL//4uUmhzhziiRUipkRYi3//+Yl0umReLyJdLqQNf/iUJA0JTp7///sXS8AB+MQMAavoI9FC+rcQsACAOAYBeATABAG/+MoxBofYmYmPdcQAEBgBoBwBgP4HkBgmoIUBgpIXkBhNK18Bh+QWMBg/4HQBgVIFYBgKYAyBgA4BSBgHQA2BgBwAqA0AAFv+t/J8n2+3g39v/Uf/z//f7e7eX7/+C1aft++vXlNOSyf9et1Gj7dmcX/oP//+m7//rf//6k+7BgACpg6HxiQOpkGRRm2cRpc/+MoxB8iDEoAAO/ogKWb/y8YkgPBnLV7c5qlwvOYeqDzGDKAXI8CdBBXA4NwDdPwNCyEeI29Z/0m8z9T/bzB/P/bzpb/8nPpet/X9n8/51/V8m/o/P+dbzR/f1q86/oP5f9Zt6z3lB/T/9P5ZevS9Rv99W/ndarON5Z/9ZbUiAgIAYJGoGEicBEYgHKgDbqP/+MoxBkgVGIEAK/qgAPjXwxFUUzOQwmbzUYRDEw8gGIMG9A8TBAAMoDQCWAyyaQMVDwDCIvFytb1n/O/MPv9uxk3t/50//5X+3rf1/V9D1t6m81bzb1v535k3t8951/OfMPWVPWe8pN6H/r+z+j60vv6vofNqkeAAoy6U8A7er1t/cehDQJAIAIKgYMEIGBS/+MoxBoYOa4uXK/kgIAALcwAMKCMCwS4jAUwfokAoQQAiGAEgDYBZgvAMMPCW/9/b537fb02//63/81+3Ttzu71aPt2/dW+vL4hyWHt/r1atH2fd/98///v//////75+AEADDAMAEwwDIAFMBRAYzAngJAwC4D9MJTDOTD4xpE0/1BLM5WD9jBFAMgwGQBvM/+MoxDwbUKYYAV8QAApQEswCkBdMAhABgEAKGAGADEod31atGjbu9fy3/+/d69OjTu/316sjks7/6nV6//tV/////zCAJjCQEkzDB4LP//3namTDAIAgFDCQRDFQTvMDQPPqH9MdwTfsGBgeI64YwA4YkBIY+F4dleaYKAb+T6SDOwG/igctqAcrAFJgZ0mA/+MoxFEuo8JUAZ2gAMC/9rNtBCBAxIcLHxEwbLDGYoULI//t/h04xoYrEAxzQ+MTmQUQuKX////IiK3FxkiMuMmSwy44yQIGOP////yQIeQckCbIORApkTIgUyfIgd//////J8iB0nyIHSfIgiXyIIm5OMbk4eWqFOS7bbgAf7MzMv7MzMpcYMzNxgICFUKA/+MoxBkc6LbBv8MIAoE36qoCDT1gqCwNQVBUGnwVBY9WCoNB2CoLA08qCoNA08SgsDQdgqDQNHoLA0DWIgaPYiBrUDR7LA1xEe1A1yx7iL3//lgaBqIgaBoOQaBoGnKBoGgZiIGgaOpMQU1FMy4xMDCqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq
        """
        let data = try XCTUnwrap(Data(base64Encoded: fixture))
        try data.write(to: url, options: .atomic)

        let decoded = try AVAudioFile(forReading: url)
        XCTAssertGreaterThan(decoded.length, 0)
        XCTAssertEqual(decoded.processingFormat.sampleRate, 8_000, accuracy: 1)
        XCTAssertEqual(decoded.processingFormat.channelCount, 1)
    }

    private func writeValidAudio(
        to url: URL,
        container: RecordingAudioContainer,
        durationSeconds: Int = 1
    ) throws {
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 1,
            interleaved: false
        ))
        let settings: [String: Any]
        if container == .m4a {
            settings = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64_000
            ]
        } else {
            settings = format.settings
        }

        do {
            let audioFile = try AVAudioFile(
                forWriting: url,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: 44_100
            ))
            for _ in 0..<durationSeconds {
                buffer.frameLength = 44_100
                try audioFile.write(from: buffer)
            }
        }

        let decodedFile = try AVAudioFile(forReading: url)
        let decodedDuration = Double(decodedFile.length) / decodedFile.processingFormat.sampleRate
        XCTAssertGreaterThanOrEqual(
            decodedDuration,
            Double(durationSeconds) * 0.95,
            "The generated \(container.rawValue) fixture must contain decodable audio frames"
        )
    }

    private func writeValidWAV(to url: URL, durationSeconds: Int = 1) throws {
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 1,
            interleaved: false
        ))

        // Keep the writer's lifetime inside this helper so AVAudioFile is
        // deallocated and its WAV header is finalized before the importer reads it.
        do {
            let audioFile = try AVAudioFile(
                forWriting: url,
                settings: format.settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
            for _ in 0..<durationSeconds {
                buffer.frameLength = 44_100
                try audioFile.write(from: buffer)
            }
        }

        let decodedFile = try AVAudioFile(forReading: url)
        let decodedDuration = Double(decodedFile.length) / decodedFile.processingFormat.sampleRate
        XCTAssertGreaterThanOrEqual(
            decodedDuration,
            Double(durationSeconds),
            "The generated fixture must contain the requested decodable duration"
        )
    }

    private func makeEntry(importedAt: Date = Date(), source: String? = nil) -> ImportedRecording {
        ImportedRecording(
            id: UUID(),
            fileExtension: "m4a",
            byteCount: 5,
            durationSeconds: 1,
            importedAt: importedAt,
            contentSHA256: nil,
            source: source
        )
    }

    private func mediaURL(for entry: ImportedRecording) -> URL {
        recordingsDirectory
            .appendingPathComponent(entry.id.uuidString)
            .appendingPathExtension(entry.fileExtension)
    }

    private func writeCatalog(_ entries: [ImportedRecording], named name: String) throws {
        let data = try JSONEncoder().encode(entries)
        try data.write(to: catalogDirectory.appendingPathComponent(name))
    }
}


final class PlaybackRequestGateTests: XCTestCase {
    func testNewPlaybackRequestInvalidatesEarlierLookup() {
        var gate = PlaybackRequestGate()
        let firstRecording = UUID()
        let secondRecording = UUID()
        let first = gate.begin(recordingID: firstRecording)
        let second = gate.begin(recordingID: secondRecording)

        XCTAssertFalse(gate.accepts(first, availableRecordingIDs: [firstRecording, secondRecording]))
        XCTAssertTrue(gate.accepts(second, availableRecordingIDs: [firstRecording, secondRecording]))
    }

    func testStaleLookupCompletionCannotClearNewerPlaybackRequest() {
        var gate = PlaybackRequestGate()
        let first = gate.begin(recordingID: UUID())
        let secondRecording = UUID()
        let second = gate.begin(recordingID: secondRecording)

        gate.finish(first)

        XCTAssertTrue(gate.isCurrent(second))
        XCTAssertTrue(gate.accepts(second, availableRecordingIDs: [secondRecording]))
    }

    func testDeleteInvalidatesOnlyTheMatchingInFlightPlaybackRequest() {
        var gate = PlaybackRequestGate()
        let recordingID = UUID()
        let otherRecordingID = UUID()
        let request = gate.begin(recordingID: recordingID)

        gate.invalidate(recordingIDs: [otherRecordingID])
        XCTAssertTrue(gate.isCurrent(request))

        gate.invalidate(recordingIDs: [recordingID])
        XCTAssertFalse(gate.isCurrent(request))
        XCTAssertFalse(gate.accepts(request, availableRecordingIDs: [recordingID]))
    }

    func testRetentionReconciliationInvalidatesOnlyMissingRecording() {
        var gate = PlaybackRequestGate()
        let recordingID = UUID()
        let request = gate.begin(recordingID: recordingID)

        gate.invalidateMissing(from: [recordingID])
        XCTAssertTrue(gate.isCurrent(request))

        gate.invalidateMissing(from: [])
        XCTAssertFalse(gate.isCurrent(request))
    }

    func testViewTeardownInvalidatesAllPlaybackRequests() {
        var gate = PlaybackRequestGate()
        let request = gate.begin(recordingID: UUID())

        gate.invalidateAll()

        XCTAssertFalse(gate.isCurrent(request))
    }

    func testFinishingCurrentPlaybackRequestClearsGate() {
        var gate = PlaybackRequestGate()
        let request = gate.begin(recordingID: UUID())

        gate.finish(request)

        XCTAssertFalse(gate.isCurrent(request))
    }
}


final class RecordingLibraryQueryTests: XCTestCase {
    func testSearchMatchesFileExtensionWithoutCaseSensitivity() {
        let wav = entry(fileExtension: "wav")
        let m4a = entry(fileExtension: "m4a")

        let result = RecordingLibraryQuery.filterAndSort([wav, m4a], query: " WAV ", sortOrder: "newest")

        XCTAssertEqual(result.map(\.id), [wav.id])
    }

    func testSearchMatchesFormattedDurationAndSize() {
        let long = entry(byteCount: 3 * 1_048_576, durationSeconds: 150)
        let short = entry(byteCount: 512_000, durationSeconds: 30)

        XCTAssertEqual(
            RecordingLibraryQuery.filterAndSort([long, short], query: "2:30", sortOrder: "newest").map(\.id),
            [long.id]
        )
        XCTAssertEqual(
            RecordingLibraryQuery.filterAndSort([long, short], query: "3.0 MB", sortOrder: "newest").map(\.id),
            [long.id]
        )
    }

    func testSortOrdersNewestOldestLongestAndLargest() {
        let older = entry(importedAt: Date(timeIntervalSince1970: 100), byteCount: 1_000, durationSeconds: 20)
        let newer = entry(importedAt: Date(timeIntervalSince1970: 200), byteCount: 3_000, durationSeconds: 10)
        let longer = entry(importedAt: Date(timeIntervalSince1970: 150), byteCount: 2_000, durationSeconds: 40)
        let recordings = [older, newer, longer]

        XCTAssertEqual(RecordingLibraryQuery.filterAndSort(recordings, query: "", sortOrder: "newest").map(\.id), [newer.id, longer.id, older.id])
        XCTAssertEqual(RecordingLibraryQuery.filterAndSort(recordings, query: "", sortOrder: "oldest").map(\.id), [older.id, longer.id, newer.id])
        XCTAssertEqual(RecordingLibraryQuery.filterAndSort(recordings, query: "", sortOrder: "longest").map(\.id), [longer.id, older.id, newer.id])
        XCTAssertEqual(RecordingLibraryQuery.filterAndSort(recordings, query: "", sortOrder: "largest").map(\.id), [newer.id, longer.id, older.id])
    }

    func testEqualSortKeysUseStableIdentifierTieBreak() {
        let first = entry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let second = entry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)

        let result = RecordingLibraryQuery.filterAndSort([second, first], query: "", sortOrder: "newest")

        XCTAssertEqual(result.map(\.id), [first.id, second.id])
    }

    private func entry(
        id: UUID = UUID(),
        fileExtension: String = "m4a",
        importedAt: Date = Date(timeIntervalSince1970: 100),
        byteCount: Int64 = 1_000,
        durationSeconds: Double = 60
    ) -> ImportedRecording {
        ImportedRecording(
            id: id,
            fileExtension: fileExtension,
            byteCount: byteCount,
            durationSeconds: durationSeconds,
            importedAt: importedAt,
            contentSHA256: nil,
            source: "filesApp"
        )
    }
}

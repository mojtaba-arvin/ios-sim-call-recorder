import CryptoKit
import Foundation
import XCTest
@testable import RemoteVaultClient

actor MockRemoteVaultAPI: RemoteVaultAPI {
    private var receipts: [Int: VaultPartReceipt] = [:]
    private var failedSecondPart = false
    private let partSize = 4
    private var remoteCancelCalls = 0

    func cancelPartUploads(jobID: UUID) async {}
    func cancelUpload(uploadID: String) async throws { remoteCancelCalls += 1 }
    func deleteRecording(recordingID: String) async throws { remoteCancelCalls += 1 }
    func remoteCancellationCount() -> Int { remoteCancelCalls }

    func createRecording(idempotencyKey: String, recordedAt: Date?, durationMilliseconds: Int64?, contentType: String?) async throws -> VaultRecording {
        VaultRecording(recordingID: "recording-1", state: "created", expectedSizeBytes: nil, sizeBytes: nil, sha256: nil)
    }

    func createUpload(recordingID: String, idempotencyKey: String, byteCount: Int64, sha256: String, contentType: String?) async throws -> VaultUploadSession {
        VaultUploadSession(uploadID: "upload-1", recordingID: recordingID, state: "open", partSizeBytes: partSize, partCount: Int((byteCount + Int64(partSize) - 1) / Int64(partSize)), expiresAt: Date().addingTimeInterval(3600), receivedParts: Array(receipts.values))
    }

    func getUpload(uploadID: String) async throws -> VaultUploadSession {
        VaultUploadSession(uploadID: uploadID, recordingID: "recording-1", state: "open", partSizeBytes: partSize, partCount: 3, expiresAt: Date().addingTimeInterval(3600), receivedParts: Array(receipts.values).sorted { $0.partNumber < $1.partNumber })
    }

    func uploadPart(uploadID: String, partNumber: Int, byteRange: Range<Int64>, totalBytes: Int64, fileURL: URL, sha256: String, idempotencyKey: String) async throws -> VaultPartReceipt {
        if partNumber == 2 && !failedSecondPart {
            failedSecondPart = true
            throw RemoteVaultError.httpStatus(503)
        }
        let bytes = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let receipt = VaultPartReceipt(partNumber: partNumber, sizeBytes: Int64(bytes.count), sha256: digest)
        receipts[partNumber] = receipt
        return receipt
    }

    func completeUpload(uploadID: String, idempotencyKey: String) async throws -> VaultRecording {
        VaultRecording(recordingID: "recording-1", state: "available", expectedSizeBytes: 10, sizeBytes: 10, sha256: "72399361da6a7754fec986dca5b7cbaf1c810a28ded4abaf56b2106d06cb78b0")
    }

    func getRecording(recordingID: String) async throws -> VaultRecording {
        VaultRecording(recordingID: recordingID, state: "available", expectedSizeBytes: 10, sizeBytes: 10, sha256: "72399361da6a7754fec986dca5b7cbaf1c810a28ded4abaf56b2106d06cb78b0")
    }
}

final class VaultUploadQueueTests: XCTestCase {
    func testInterruptedUploadResumesFromVerifiedServerReceiptsAndKeepsOriginal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("synthetic-audio.wav")
        let bytes = Data("abcdefghij".utf8)
        try bytes.write(to: source)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = VaultSyncPreferences(defaults: defaults)
        preferences.setEnabled(true)
        let persistence = FileVaultJobPersistence(fileURL: root.appendingPathComponent("queue.json"))
        let api = MockRemoteVaultAPI()
        let queue = try VaultUploadQueue(api: api, preferences: preferences, persistence: persistence, stagingDirectory: root.appendingPathComponent("parts"))

        _ = try await queue.enqueue(fileURL: source)
        await queue.resumePending()
        let interruptedJobs = await queue.allJobs()
        XCTAssertEqual(interruptedJobs.first?.state, .paused)

        // Recreate the queue actor to simulate a process restart and durable-state restore.
        let restoredQueue = try VaultUploadQueue(api: api, preferences: preferences, persistence: persistence, stagingDirectory: root.appendingPathComponent("parts"))
        await restoredQueue.resumePending()
        let jobs = await restoredQueue.allJobs()
        XCTAssertEqual(jobs.count, 1)
        XCTAssertEqual(jobs.first?.state, .completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "Remote sync must never delete the local original.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: jobs[0].localFileURL.path), "The temporary background-upload source copy is removed after verified completion.")
        XCTAssertEqual(try persistence.load().first?.state, .completed)
    }


    func testDeletingLocalRecordingCancelsPendingJobAndRemovesStagedCopy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("synthetic.wav")
        try Data("local-audio".utf8).write(to: source)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = VaultSyncPreferences(defaults: defaults)
        preferences.setEnabled(true)
        let localID = UUID()
        let queue = try VaultUploadQueue(
            api: MockRemoteVaultAPI(),
            preferences: preferences,
            persistence: FileVaultJobPersistence(fileURL: root.appendingPathComponent("queue.json")),
            stagingDirectory: root.appendingPathComponent("parts")
        )

        _ = try await queue.enqueue(fileURL: source, localRecordingID: localID)
        let pending = await queue.allJobs()
        let stagedURL = try XCTUnwrap(pending.first?.localFileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedURL.path))

        await queue.cancelPendingUpload(for: localID)
        let remaining = await queue.allJobs()
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }


    func testLocalOnlyDeletionDoesNotSendRemoteCancellationWhenOptOutIsOff() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let localID = UUID()
        let sourceDirectory = root.appendingPathComponent("parts/Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        let staged = sourceDirectory.appendingPathComponent("staged.audio")
        let bytes = Data("pending-audio".utf8)
        try bytes.write(to: staged)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        var job = VaultUploadJob(localFileURL: staged, localRecordingID: localID, byteCount: Int64(bytes.count), sha256: digest)
        job.recordingID = "recording-pending"
        job.uploadID = "upload-pending"

        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = VaultSyncPreferences(defaults: defaults)
        let persistence = FileVaultJobPersistence(fileURL: root.appendingPathComponent("queue.json"))
        try persistence.save([job])
        let api = MockRemoteVaultAPI()
        let queue = try VaultUploadQueue(
            api: api,
            preferences: preferences,
            persistence: persistence,
            stagingDirectory: root.appendingPathComponent("parts")
        )

        await queue.cancelPendingUpload(for: localID, cancelRemote: false)
        let remoteCancellationCount = await api.remoteCancellationCount()
        let remainingJobs = await queue.allJobs()
        XCTAssertEqual(remoteCancellationCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
        XCTAssertTrue(remainingJobs.isEmpty)
    }

    func testEnqueueFailsClosedWhenOptInIsDisabled() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("synthetic.wav")
        try Data("audio".utf8).write(to: source)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = VaultSyncPreferences(defaults: defaults)
        let queue = try VaultUploadQueue(api: MockRemoteVaultAPI(), preferences: preferences, persistence: FileVaultJobPersistence(fileURL: root.appendingPathComponent("queue.json")), stagingDirectory: root.appendingPathComponent("parts"))

        do {
            _ = try await queue.enqueue(fileURL: source)
            XCTFail("Sync must require explicit opt-in.")
        } catch let error as RemoteVaultError {
            XCTAssertEqual(error, .optInRequired)
        }
    }
}


final class VaultDownloadContractTests: XCTestCase {
    func testContentRangeParserAcceptsOnlyExactSingleRanges() {
        let parsed = DraftRemoteVaultHTTPClient.parseContentRange("bytes 8-15/32")
        XCTAssertEqual(parsed?.start, 8)
        XCTAssertEqual(parsed?.endInclusive, 15)
        XCTAssertEqual(parsed?.total, 32)
        XCTAssertNil(DraftRemoteVaultHTTPClient.parseContentRange("bytes */32"))
        XCTAssertNil(DraftRemoteVaultHTTPClient.parseContentRange("bytes 8-15/*"))
        XCTAssertNil(DraftRemoteVaultHTTPClient.parseContentRange("bytes 8-15/16,20-21/32"))
        XCTAssertNil(DraftRemoteVaultHTTPClient.parseContentRange("bytes 15-8/32"))
    }

    func testContentDigestMustMatchExactRangeBytes() {
        let payload = Data("bounded-range-payload".utf8)
        let digest = Data(SHA256.hash(data: payload)).base64EncodedString()
        XCTAssertTrue(DraftRemoteVaultHTTPClient.matchesContentDigest("sha-256=:\(digest):", data: payload))
        XCTAssertFalse(DraftRemoteVaultHTTPClient.matchesContentDigest("sha-256=:\(digest):", data: Data("different".utf8)))
        XCTAssertFalse(DraftRemoteVaultHTTPClient.matchesContentDigest("sha-256=\(digest)", data: payload))
    }
}

import CryptoKit
import Foundation
import RemoteVaultClient

struct RemoteVaultBackup: Identifiable, Sendable {
    let recordingID: String
    let contentType: String?
    let byteCount: Int64
    var id: String { recordingID }
}

@MainActor
final class RemoteVaultSyncController {
    static let shared = RemoteVaultSyncController()

    private let preferences = VaultSyncPreferences()
    private let credentials = RemoteVaultAppServices.credentialStore
    private var cachedQueue: VaultUploadQueue?
    private var cachedEndpoint: String?

    private init() {}

    func enqueue(recording: ImportedRecording, fileURL: URL) async throws {
        guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
        let queue = try makeQueue()
        let durationMilliseconds = Int64(recording.durationSeconds * 1_000)
        _ = try await queue.enqueue(
            fileURL: fileURL,
            localRecordingID: recording.id,
            recordedAt: recording.importedAt,
            durationMilliseconds: durationMilliseconds > 0 ? durationMilliseconds : nil,
            contentType: contentType(for: recording.fileExtension)
        )
        Task { await queue.resumePending() }
    }

    func completedBackups() async throws -> [RemoteVaultBackup] {
        guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
        let queue = try makeQueue()
        return await queue.allJobs().compactMap { job in
            guard job.state == .completed, let recordingID = job.recordingID else { return nil }
            return RemoteVaultBackup(recordingID: recordingID, contentType: job.contentType, byteCount: job.byteCount)
        }
    }

    func restore(recordingID: String, contentType: String?) async throws -> URL {
        guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
        guard let endpoint = UserDefaults.standard.string(forKey: "remoteVault.baseURL")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              let baseURL = URL(string: endpoint), baseURL.scheme == "https",
              baseURL.host != nil, baseURL.user == nil, baseURL.password == nil,
              baseURL.query == nil, baseURL.fragment == nil else {
            throw RemoteVaultError.optInRequired
        }
        let endpointKey = SHA256.hash(data: Data(endpoint.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = support
            .appendingPathComponent("RemoteVault", isDirectory: true)
            .appendingPathComponent(endpointKey, isDirectory: true)
            .appendingPathComponent("Restores", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: directory.path
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var protectedDirectory = directory
        try protectedDirectory.setResourceValues(values)
        #endif
        let identifier = SHA256.hash(data: Data(recordingID.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let fileURL = directory
            .appendingPathComponent(identifier)
            .appendingPathExtension(try fileExtension(for: contentType))
        let client = try DraftRemoteVaultHTTPClient(
            baseURL: baseURL,
            credentialStore: credentials,
            backgroundUploader: RemoteVaultAppServices.backgroundUploader
        )
        try await client.downloadRecordingContent(recordingID: recordingID, to: fileURL)
        return fileURL
    }

    func resumePending() async {
        guard preferences.isEnabled, let queue = try? makeQueue() else { return }
        await queue.resumePending()
    }

    func pause() async {
        if let cachedQueue { try? await cachedQueue.pauseAll() }
        await RemoteVaultAppServices.backgroundUploader.cancelAllTasks()
    }

    func cancelPendingUpload(for recordingID: UUID) async {
        guard let queue = try? makeQueue() else { return }
        await queue.cancelPendingUpload(for: recordingID, cancelRemote: preferences.isEnabled)
    }

    func reconcile(localRecordingIDs: Set<UUID>) async {
        guard let queue = try? makeQueue() else { return }
        await queue.cancelPendingUploads(notIn: localRecordingIDs, cancelRemote: preferences.isEnabled)
    }

    private func makeQueue() throws -> VaultUploadQueue {
        guard let endpoint = UserDefaults.standard.string(forKey: "remoteVault.baseURL")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !endpoint.isEmpty,
              let baseURL = URL(string: endpoint),
              baseURL.scheme == "https",
              baseURL.host != nil,
              baseURL.user == nil,
              baseURL.password == nil,
              baseURL.query == nil,
              baseURL.fragment == nil else {
            throw RemoteVaultError.optInRequired
        }
        if let cachedQueue, cachedEndpoint == endpoint { return cachedQueue }

        // Separate durable queues per configured origin so a server change can
        // never replay opaque upload IDs against a different service.
        let endpointKey = SHA256.hash(data: Data(endpoint.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let root = support
            .appendingPathComponent("RemoteVault", isDirectory: true)
            .appendingPathComponent(endpointKey, isDirectory: true)
        let parts = root.appendingPathComponent("Parts", isDirectory: true)
        let sources = root.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        #if os(iOS)
        for directory in [root, parts, sources] {
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: directory.path
            )
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var protectedDirectory = directory
            try? protectedDirectory.setResourceValues(values)
        }
        #endif
        let client = try DraftRemoteVaultHTTPClient(
            baseURL: baseURL,
            credentialStore: credentials,
            backgroundUploader: RemoteVaultAppServices.backgroundUploader
        )
        let queue = try VaultUploadQueue(
            api: client,
            preferences: preferences,
            persistence: FileVaultJobPersistence(fileURL: root.appendingPathComponent("upload-queue.json")),
            stagingDirectory: parts,
            sourceDirectory: sources
        )
        cachedEndpoint = endpoint
        cachedQueue = queue
        return queue
    }

    private func fileExtension(for contentType: String?) throws -> String {
        switch contentType?.lowercased() {
        case "audio/mp4": return "m4a"
        case "audio/mpeg": return "mp3"
        case "audio/wav": return "wav"
        case "audio/x-caf": return "caf"
        case "audio/aiff": return "aiff"
        default: throw RemoteVaultError.invalidResponse
        }
    }

    private func contentType(for fileExtension: String) -> String {
        switch fileExtension.lowercased() {
        case "m4a": return "audio/mp4"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "caf": return "audio/x-caf"
        case "aiff", "aif": return "audio/aiff"
        default: return "application/octet-stream"
        }
    }
}

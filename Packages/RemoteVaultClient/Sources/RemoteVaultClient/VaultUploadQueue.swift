import CryptoKit
import Foundation

public protocol VaultJobPersistence: Sendable {
    func load() throws -> [VaultUploadJob]
    func save(_ jobs: [VaultUploadJob]) throws
}

/// JSON persistence in an app-private, file-protected location. Queue metadata contains
/// opaque IDs, a protected staging path, byte count, digest and minimal recording metadata;
/// audio bytes and bearer credentials are never written into the queue file.
public struct FileVaultJobPersistence: VaultJobPersistence {
    private let fileURL: URL

    public init(fileURL: URL) { self.fileURL = fileURL }

    public func load() throws -> [VaultUploadJob] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([VaultUploadJob].self, from: data)
    }

    public func save(_ jobs: [VaultUploadJob]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(jobs)
        #if os(iOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var fileValues = URLResourceValues()
        fileValues.isExcludedFromBackup = true
        var protectedFileURL = fileURL
        try protectedFileURL.setResourceValues(fileValues)
        #else
        try data.write(to: fileURL, options: [.atomic])
        #endif
    }
}

public actor VaultUploadQueue {
    private let api: any RemoteVaultAPI
    private let preferences: VaultSyncPreferences
    private let persistence: any VaultJobPersistence
    private let stagingDirectory: URL
    private let sourceDirectory: URL
    private let fileManager = FileManager.default
    private var jobs: [UUID: VaultUploadJob] = [:]
    private var isResuming = false
    private var resumeRequested = false
    private var cancelledJobIDs = Set<UUID>()

    public init(
        api: any RemoteVaultAPI,
        preferences: VaultSyncPreferences,
        persistence: any VaultJobPersistence,
        stagingDirectory: URL,
        sourceDirectory: URL? = nil
    ) throws {
        self.api = api
        self.preferences = preferences
        self.persistence = persistence
        self.stagingDirectory = stagingDirectory
        self.sourceDirectory = sourceDirectory ?? stagingDirectory.appendingPathComponent("Sources", isDirectory: true)
        for job in try persistence.load() { jobs[job.id] = job }
        try fileManager.createDirectory(at: self.sourceDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: self.stagingDirectory, withIntermediateDirectories: true)
        #if os(iOS)
        for directory in [self.sourceDirectory, self.stagingDirectory] {
            try? fileManager.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: directory.path
            )
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var protectedDirectory = directory
            try? protectedDirectory.setResourceValues(values)
        }
        #endif
        let retainedPaths = Set(jobs.values.filter { $0.state != .completed }.map { $0.localFileURL.standardizedFileURL.path })
        for url in try fileManager.contentsOfDirectory(at: self.sourceDirectory, includingPropertiesForKeys: nil) {
            if !retainedPaths.contains(url.standardizedFileURL.path) {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    public func enqueue(fileURL: URL, localRecordingID: UUID? = nil, recordedAt: Date? = nil, durationMilliseconds: Int64? = nil, contentType: String? = nil) async throws -> UUID {
        guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
        let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else { throw RemoteVaultError.invalidLocalFile }
        let digest = try Self.sha256(fileURL: fileURL)
        let jobID = UUID()
        let stagedSource = sourceDirectory
            .appendingPathComponent(jobID.uuidString)
            .appendingPathExtension(fileURL.pathExtension)
        try fileManager.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        do {
            try fileManager.copyItem(at: fileURL, to: stagedSource)
            #if os(iOS)
            try fileManager.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: stagedSource.path
            )
            var sourceValues = URLResourceValues()
            sourceValues.isExcludedFromBackup = true
            var protectedSourceURL = stagedSource
            try protectedSourceURL.setResourceValues(sourceValues)
            #endif
            let stagedValues = try stagedSource.resourceValues(forKeys: [.fileSizeKey])
            guard stagedValues.fileSize == size,
                  try Self.sha256(fileURL: stagedSource).lowercased() == digest.lowercased() else {
                throw RemoteVaultError.integrityMismatch
            }
            let job = VaultUploadJob(
                id: jobID,
                localFileURL: stagedSource,
                localRecordingID: localRecordingID,
                byteCount: Int64(size),
                sha256: digest,
                recordedAt: recordedAt,
                durationMilliseconds: durationMilliseconds,
                contentType: contentType
            )
            jobs[job.id] = job
            try persist()
            return job.id
        } catch {
            try? fileManager.removeItem(at: stagedSource)
            throw error
        }
    }

    /// Reconciles durable server receipts before resuming. Missing local originals
    /// fail closed; originals are never removed by this package.
    public func resumePending() async {
        guard preferences.isEnabled else { return }
        if isResuming {
            resumeRequested = true
            return
        }
        isResuming = true
        defer {
            isResuming = false
            if resumeRequested {
                resumeRequested = false
                if preferences.isEnabled {
                    Task { await self.resumePending() }
                }
            }
        }
        var attempted = Set<UUID>()
        while let id = jobs.keys
            .filter({ !attempted.contains($0) && jobs[$0]?.state != .completed })
            .sorted(by: { $0.uuidString < $1.uuidString })
            .first {
            attempted.insert(id)
            guard var job = jobs[id] else { continue }
            do {
                job = try await run(
                    job,
                    recordedAt: job.recordedAt,
                    durationMilliseconds: job.durationMilliseconds,
                    contentType: job.contentType
                )
                guard jobs[id] != nil, !cancelledJobIDs.contains(id) else { continue }
                jobs[id] = job
                try persist()
                if job.state == .completed, isManagedSourceURL(job.localFileURL) {
                    try? fileManager.removeItem(at: job.localFileURL)
                }
            } catch {
                guard var latest = jobs[id] else { continue }
                latest.state = .paused
                latest.lastErrorCode = (error as? RemoteVaultError).map(Self.safeErrorCode) ?? "TRANSFER_INTERRUPTED"
                jobs[id] = latest
                try? persist()
            }
        }
    }

    public func allJobs() -> [VaultUploadJob] {
        jobs.values.sorted { $0.createdAt < $1.createdAt }
    }

    public func cancelPendingUpload(for localRecordingID: UUID, cancelRemote: Bool = true) async {
        let pending = jobs.values.filter { $0.localRecordingID == localRecordingID && $0.state != .completed }
        for job in pending {
            cancelledJobIDs.insert(job.id)
            await api.cancelPartUploads(jobID: job.id)
            if cancelRemote {
                if let uploadID = job.uploadID {
                    try? await api.cancelUpload(uploadID: uploadID)
                } else if let recordingID = job.recordingID {
                    try? await api.deleteRecording(recordingID: recordingID)
                }
            }
            if isManagedSourceURL(job.localFileURL) {
                try? fileManager.removeItem(at: job.localFileURL)
            }
            jobs.removeValue(forKey: job.id)
        }
        try? persist()
    }

    public func cancelPendingUploads(notIn localRecordingIDs: Set<UUID>, cancelRemote: Bool = true) async {
        let orphaned = jobs.values.compactMap(\.localRecordingID).filter { !localRecordingIDs.contains($0) }
        for id in Set(orphaned) {
            await cancelPendingUpload(for: id, cancelRemote: cancelRemote)
        }
    }

    public func pauseAll() throws {
        for id in jobs.keys {
            guard var job = jobs[id], job.state != .completed else { continue }
            job.state = .paused
            jobs[id] = job
        }
        try persist()
    }

    private func run(_ initial: VaultUploadJob, recordedAt: Date?, durationMilliseconds: Int64?, contentType: String?) async throws -> VaultUploadJob {
        try ensureNotCancelled(initial.id)
        guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
        guard isManagedSourceURL(initial.localFileURL),
              FileManager.default.fileExists(atPath: initial.localFileURL.path) else {
            throw RemoteVaultError.invalidLocalFile
        }
        let currentValues = try initial.localFileURL.resourceValues(forKeys: [.fileSizeKey])
        guard let currentSize = currentValues.fileSize,
              Int64(currentSize) == initial.byteCount,
              try Self.sha256(fileURL: initial.localFileURL).lowercased() == initial.sha256.lowercased() else {
            throw RemoteVaultError.integrityMismatch
        }
        var job = initial
        job.state = .uploading
        job.lastErrorCode = nil
        jobs[job.id] = job
        try persist()

        if job.recordingID == nil {
            let recording = try await api.createRecording(
                idempotencyKey: "ios-rec-\(job.id.uuidString)",
                recordedAt: recordedAt,
                durationMilliseconds: durationMilliseconds,
                contentType: contentType
            )
            if cancelledJobIDs.contains(job.id) {
                try? await api.deleteRecording(recordingID: recording.recordingID)
                throw RemoteVaultError.jobCancelled
            }
            guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
            job.recordingID = recording.recordingID
            jobs[job.id] = job
            try persist()
        }
        guard let recordingID = job.recordingID else { throw RemoteVaultError.invalidResponse }

        if job.uploadID == nil {
            let upload = try await api.createUpload(
                recordingID: recordingID,
                idempotencyKey: "ios-upload-\(job.id.uuidString)",
                byteCount: job.byteCount,
                sha256: job.sha256,
                contentType: contentType
            )
            if cancelledJobIDs.contains(job.id) {
                try? await api.cancelUpload(uploadID: upload.uploadID)
                throw RemoteVaultError.jobCancelled
            }
            guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
            job.uploadID = upload.uploadID
            jobs[job.id] = job
            try persist()
        }
        guard let uploadID = job.uploadID else { throw RemoteVaultError.invalidResponse }

        let session = try await api.getUpload(uploadID: uploadID)
        try ensureNotCancelled(job.id)
        guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
        guard session.partSizeBytes > 0, session.partSizeBytes <= 8 * 1_048_576 else {
            throw RemoteVaultError.invalidResponse
        }
        let expectedPartCount = Int((job.byteCount + Int64(session.partSizeBytes) - 1) / Int64(session.partSizeBytes))
        guard session.partCount == expectedPartCount else { throw RemoteVaultError.invalidResponse }
        if session.state == "completed" {
            let recording = try await api.getRecording(recordingID: recordingID)
            try ensureNotCancelled(job.id)
            try Self.verify(recording, job: job)
            job.state = .completed
            return job
        }
        if session.state == "finalizing" {
            job.state = .finalizing
            jobs[job.id] = job
            try persist()
            let recording = try await api.completeUpload(
                uploadID: uploadID,
                idempotencyKey: "ios-complete-\(job.id.uuidString)"
            )
            try ensureNotCancelled(job.id)
            try Self.verify(recording, job: job)
            job.state = .completed
            return job
        }
        guard session.state == "open" else { throw RemoteVaultError.httpStatus(409) }
        let handle = try FileHandle(forReadingFrom: job.localFileURL)
        var verifiedReceipts = Set<Int>()
        for receipt in session.receivedParts {
            let offset = Int64(receipt.partNumber - 1) * Int64(session.partSizeBytes)
            let expectedLength = min(Int64(session.partSizeBytes), job.byteCount - offset)
            guard receipt.partNumber > 0, expectedLength > 0,
                  receipt.sizeBytes == expectedLength else {
                try? handle.close()
                throw RemoteVaultError.integrityMismatch
            }
            try handle.seek(toOffset: UInt64(offset))
            guard let part = try handle.read(upToCount: Int(expectedLength)),
                  Int64(part.count) == expectedLength else {
                try? handle.close()
                throw RemoteVaultError.invalidLocalFile
            }
            let localHash = SHA256.hash(data: part).map { String(format: "%02x", $0) }.joined()
            guard localHash.lowercased() == receipt.sha256.lowercased() else {
                try? handle.close()
                throw RemoteVaultError.integrityMismatch
            }
            verifiedReceipts.insert(receipt.partNumber)
        }
        job.completedParts = verifiedReceipts
        try persist()
        defer { try? handle.close() }
        try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)

        for part in 1...max(1, session.partCount) {
            guard !job.completedParts.contains(part) else { continue }
            try ensureNotCancelled(job.id)
            guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
            let offset = Int64(part - 1) * Int64(session.partSizeBytes)
            let length = min(Int64(session.partSizeBytes), job.byteCount - offset)
            guard length > 0 else { continue }
            try handle.seek(toOffset: UInt64(offset))
            guard let bytes = try handle.read(upToCount: Int(length)), Int64(bytes.count) == length else {
                throw RemoteVaultError.invalidLocalFile
            }
            let partDigest = SHA256.hash(data: bytes)
            let partHash = partDigest.map { String(format: "%02x", $0) }.joined()
            let partKey = "ios-part-\(job.id.uuidString)-\(part)"
            if await api.isPartUploadRunning(idempotencyKey: partKey) {
                throw RemoteVaultError.transferInProgress
            }
            guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
            let partURL = stagingDirectory.appendingPathComponent("\(job.id.uuidString)-\(part).part")
            #if os(iOS)
            try bytes.write(to: partURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var partValues = URLResourceValues()
            partValues.isExcludedFromBackup = true
            var protectedPartURL = partURL
            try protectedPartURL.setResourceValues(partValues)
            #else
            try bytes.write(to: partURL, options: [.atomic])
            #endif
            defer { try? FileManager.default.removeItem(at: partURL) }
            _ = try await api.uploadPart(
                uploadID: uploadID,
                partNumber: part,
                byteRange: offset..<(offset + length),
                totalBytes: job.byteCount,
                fileURL: partURL,
                sha256: partHash,
                idempotencyKey: partKey
            )
            try ensureNotCancelled(job.id)
            guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
            job.completedParts.insert(part)
            jobs[job.id] = job
            try persist()
        }

        try ensureNotCancelled(job.id)
        guard preferences.isEnabled else { throw RemoteVaultError.optInRequired }
        job.state = .finalizing
        jobs[job.id] = job
        try persist()
        let completed = try await api.completeUpload(uploadID: uploadID, idempotencyKey: "ios-complete-\(job.id.uuidString)")
        try ensureNotCancelled(job.id)
        try Self.verify(completed, job: job)
        job.state = .completed
        return job
    }

    private func isManagedSourceURL(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let root = sourceDirectory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let candidate = url.resolvingSymlinksInPath().standardizedFileURL.path
        return candidate.hasPrefix(root)
    }

    private func ensureNotCancelled(_ jobID: UUID) throws {
        if cancelledJobIDs.contains(jobID) { throw RemoteVaultError.jobCancelled }
    }

    private func persist() throws { try persistence.save(Array(jobs.values)) }

    private static func safeErrorCode(_ error: RemoteVaultError) -> String {
        switch error {
        case .optInRequired: return "OPT_IN_REQUIRED"
        case .missingCredential: return "MISSING_CREDENTIAL"
        case .invalidResponse: return "INVALID_RESPONSE"
        case .httpStatus(let status): return "HTTP_\(status)"
        case .transferInProgress: return "TRANSFER_ALREADY_RUNNING"
        case .jobCancelled: return "JOB_CANCELLED"
        case .invalidLocalFile: return "INVALID_LOCAL_FILE"
        case .integrityMismatch: return "INTEGRITY_MISMATCH"
        case .unsupportedDraftContract: return "UNSUPPORTED_DRAFT_CONTRACT"
        }
    }

    private static func verify(_ recording: VaultRecording, job: VaultUploadJob) throws {
        guard recording.state == "available",
              recording.sizeBytes == job.byteCount,
              recording.sha256?.lowercased() == job.sha256.lowercased() else {
            throw RemoteVaultError.integrityMismatch
        }
    }

    private static func sha256(fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

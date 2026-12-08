import CryptoKit
import Foundation

public protocol RemoteVaultAPI: Sendable {
    func createRecording(idempotencyKey: String, recordedAt: Date?, durationMilliseconds: Int64?, contentType: String?) async throws -> VaultRecording
    func createUpload(recordingID: String, idempotencyKey: String, byteCount: Int64, sha256: String, contentType: String?) async throws -> VaultUploadSession
    func getUpload(uploadID: String) async throws -> VaultUploadSession
    func isPartUploadRunning(idempotencyKey: String) async -> Bool
    func cancelPartUploads(jobID: UUID) async
    func cancelUpload(uploadID: String) async throws
    func deleteRecording(recordingID: String) async throws
    func uploadPart(uploadID: String, partNumber: Int, byteRange: Range<Int64>, totalBytes: Int64, fileURL: URL, sha256: String, idempotencyKey: String) async throws -> VaultPartReceipt
    func completeUpload(uploadID: String, idempotencyKey: String) async throws -> VaultRecording
    func getRecording(recordingID: String) async throws -> VaultRecording
    func downloadRecordingContent(recordingID: String, to destinationURL: URL) async throws
}

public extension RemoteVaultAPI {
    func isPartUploadRunning(idempotencyKey: String) async -> Bool { false }
    func cancelPartUploads(jobID: UUID) async {}
    func cancelUpload(uploadID: String) async throws {}
    func deleteRecording(recordingID: String) async throws {}
    func downloadRecordingContent(recordingID: String, to destinationURL: URL) async throws { throw RemoteVaultError.unsupportedDraftContract }
}

public final class DraftRemoteVaultHTTPClient: RemoteVaultAPI, @unchecked Sendable {
    private let baseURL: URL
    private let credentialStore: any VaultCredentialStore
    private let session: URLSession
    private let redirectGuard: VaultHTTPRedirectGuard
    private let backgroundUploader: BackgroundURLSessionUploader
    private let downloadSession: URLSession

    /// Implements the published draft.7 wire shape; this is not a stable-v1 promise.
    public init(
        baseURL: URL,
        credentialStore: any VaultCredentialStore,
        backgroundUploader: BackgroundURLSessionUploader = .shared
    ) throws {
        guard (baseURL.scheme == "https" || baseURL.host == "127.0.0.1" || baseURL.host == "localhost"),
              baseURL.user == nil, baseURL.password == nil, baseURL.query == nil, baseURL.fragment == nil else {
            throw RemoteVaultError.invalidResponse
        }
        self.baseURL = baseURL
        self.credentialStore = credentialStore
        let redirectGuard = VaultHTTPRedirectGuard()
        self.redirectGuard = redirectGuard
        self.session = URLSession(configuration: .default, delegate: redirectGuard, delegateQueue: nil)
        self.backgroundUploader = backgroundUploader
        self.downloadSession = URLSession(configuration: .ephemeral, delegate: VaultNoRedirectDelegate(), delegateQueue: nil)
    }

    public func createRecording(idempotencyKey: String, recordedAt: Date?, durationMilliseconds: Int64?, contentType: String?) async throws -> VaultRecording {
        var body: [String: Any] = [:]
        if let recordedAt { body["recorded_at"] = ISO8601DateFormatter().string(from: recordedAt) }
        if let durationMilliseconds { body["duration_ms"] = durationMilliseconds }
        if let contentType { body["content_type_hint"] = contentType }
        return try await send(path: "/v1/recordings", method: "POST", body: try JSONSerialization.data(withJSONObject: body), idempotencyKey: idempotencyKey)
    }

    public func createUpload(recordingID: String, idempotencyKey: String, byteCount: Int64, sha256: String, contentType: String?) async throws -> VaultUploadSession {
        var body: [String: Any] = ["expected_size_bytes": byteCount, "expected_sha256": sha256]
        if let contentType { body["content_type_hint"] = contentType }
        return try await send(path: "/v1/recordings/\(try pathSegment(recordingID))/uploads", method: "POST", body: try JSONSerialization.data(withJSONObject: body), idempotencyKey: idempotencyKey)
    }

    public func getUpload(uploadID: String) async throws -> VaultUploadSession {
        try await send(path: "/v1/uploads/\(try pathSegment(uploadID))", method: "GET")
    }

    public func isPartUploadRunning(idempotencyKey: String) async -> Bool {
        await backgroundUploader.hasTask(idempotencyKey: idempotencyKey)
    }

    public func cancelPartUploads(jobID: UUID) async {
        await backgroundUploader.cancelTasks(matchingPrefix: "ios-part-\(jobID.uuidString)-")
    }

    public func cancelUpload(uploadID: String) async throws {
        try await sendNoContent(path: "/v1/uploads/\(try pathSegment(uploadID))", method: "DELETE", acceptedStatuses: [202, 404])
    }

    public func deleteRecording(recordingID: String) async throws {
        try await sendNoContent(path: "/v1/recordings/\(try pathSegment(recordingID))", method: "DELETE", acceptedStatuses: [202, 404])
    }

    public func uploadPart(uploadID: String, partNumber: Int, byteRange: Range<Int64>, totalBytes: Int64, fileURL: URL, sha256: String, idempotencyKey: String) async throws -> VaultPartReceipt {
        let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        guard Int64(data.count) == byteRange.upperBound - byteRange.lowerBound else { throw RemoteVaultError.invalidLocalFile }
        if await backgroundUploader.hasTask(idempotencyKey: idempotencyKey) {
            throw RemoteVaultError.transferInProgress
        }
        var request = try makeRequest(path: "/v1/uploads/\(try pathSegment(uploadID))/parts/\(partNumber)", method: "PUT")
        request.setValue("bytes \(byteRange.lowerBound)-\(byteRange.upperBound - 1)/\(totalBytes)", forHTTPHeaderField: "Content-Range")
        request.setValue("sha-256=:\(Data(SHA256.hash(data: data)).base64EncodedString()):", forHTTPHeaderField: "Content-Digest")
        request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let response = try await backgroundUploader.upload(request: request, fromFile: fileURL)
        guard VaultOriginPolicy.sameOrigin(baseURL, response.url) else { throw RemoteVaultError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw RemoteVaultError.httpStatus(response.statusCode) }
        // The API contract returns a small JSON part receipt. Fetch it with an
        // idempotent GET of the upload session; the durable receipt is authoritative.
        let upload = try await getUpload(uploadID: uploadID)
        guard let receipt = upload.receivedParts.first(where: { $0.partNumber == partNumber }),
              receipt.sizeBytes == Int64(data.count),
              receipt.sha256.lowercased() == sha256.lowercased() else {
            throw RemoteVaultError.integrityMismatch
        }
        return receipt
    }

    public func completeUpload(uploadID: String, idempotencyKey: String) async throws -> VaultRecording {
        var request = try makeRequest(path: "/v1/uploads/\(try pathSegment(uploadID))/complete", method: "POST")
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              VaultOriginPolicy.sameOrigin(baseURL, http.url) else { throw RemoteVaultError.invalidResponse }
        guard http.statusCode == 200 || http.statusCode == 202 else { throw RemoteVaultError.httpStatus(http.statusCode) }
        if http.statusCode == 200 { return try decode(VaultRecording.self, from: data) }
        // Finalization is asynchronous (202). Poll only the same upload; never
        // create a replacement upload or silently switch API major versions.
        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let state = try await getUpload(uploadID: uploadID)
            if state.state == "completed" { return try await getRecording(recordingID: state.recordingID) }
            if state.state == "failed" || state.state == "cancelled" || state.state == "expired" {
                throw RemoteVaultError.httpStatus(409)
            }
        }
        throw RemoteVaultError.httpStatus(202)
    }

    public func getRecording(recordingID: String) async throws -> VaultRecording {
        try await send(path: "/v1/recordings/\(try pathSegment(recordingID))", method: "GET")
    }


    /// Downloads a verified recording in bounded, resumable ranges. Partial bytes
    /// and the strong ETag are persisted beside the destination; a changed ETag
    /// discards the partial representation before restarting from byte zero.
    public func downloadRecordingContent(recordingID: String, to destinationURL: URL) async throws {
        guard destinationURL.isFileURL else { throw RemoteVaultError.invalidLocalFile }
        let metadata = try await getRecording(recordingID: recordingID)
        guard metadata.state == "available",
              let totalBytes = metadata.sizeBytes, totalBytes > 0,
              let expectedSHA = metadata.sha256?.lowercased(),
              expectedSHA.count == 64 else {
            throw RemoteVaultError.integrityMismatch
        }

        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destinationURL.path) {
            let existingSize = try fileManager.attributesOfItem(atPath: destinationURL.path)[.size] as? NSNumber
            guard existingSize?.int64Value == totalBytes,
                  try Self.sha256(fileURL: destinationURL) == expectedSHA else {
                throw RemoteVaultError.invalidLocalFile
            }
            return
        }
        let directory = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let partialURL = destinationURL.appendingPathExtension("remote-vault-partial")
        let stateURL = destinationURL.appendingPathExtension("remote-vault-resume.json")
        let maximumRangeBytes: Int64 = 8 * 1024 * 1024

        var state: VaultDownloadResumeState?
        if let saved = try? Data(contentsOf: stateURL),
           let decoded = try? JSONDecoder().decode(VaultDownloadResumeState.self, from: saved),
           decoded.recordingID == recordingID,
           decoded.totalBytes == totalBytes,
           decoded.sha256 == expectedSHA,
           decoded.completedBytes > 0,
           decoded.completedBytes <= totalBytes,
           decoded.etag.isEmpty == false,
           !decoded.etag.hasPrefix("W/"),
           let attributes = try? fileManager.attributesOfItem(atPath: partialURL.path),
           (attributes[.size] as? NSNumber)?.int64Value == decoded.completedBytes {
            state = decoded
        } else {
            try? fileManager.removeItem(at: partialURL)
            try? fileManager.removeItem(at: stateURL)
        }

        var restartedAfterETagChange = false
        while true {
            let offset = state?.completedBytes ?? 0
            if offset >= totalBytes { break }
            let endExclusive = min(offset + maximumRangeBytes, totalBytes)
            var request = try makeRequest(path: "/v1/recordings/\(try pathSegment(recordingID))/content", method: "GET")
            request.setValue("bytes=\(offset)-\(endExclusive - 1)", forHTTPHeaderField: "Range")
            if let etag = state?.etag {
                request.setValue(etag, forHTTPHeaderField: "If-Range")
            }

            let (bytes, response) = try await downloadSession.bytes(for: request)
            guard let http = response as? HTTPURLResponse,
                  VaultOriginPolicy.sameOrigin(baseURL, http.url) else {
                throw RemoteVaultError.invalidResponse
            }

            if http.statusCode == 200 {
                // A 200 after If-Range means the representation changed. Do not
                // append it to old bytes; reset and request fresh bounded ranges.
                if offset > 0, !restartedAfterETagChange {
                    try? fileManager.removeItem(at: partialURL)
                    try? fileManager.removeItem(at: stateURL)
                    state = nil
                    restartedAfterETagChange = true
                    continue
                }
                throw RemoteVaultError.invalidResponse
            }
            guard http.statusCode == 206 else {
                throw RemoteVaultError.httpStatus(http.statusCode)
            }
            guard let etag = http.value(forHTTPHeaderField: "ETag"),
                  !etag.isEmpty, !etag.hasPrefix("W/"),
                  let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
                  let parsedRange = Self.parseContentRange(contentRange),
                  parsedRange.start == offset,
                  parsedRange.endInclusive == endExclusive - 1,
                  parsedRange.total == totalBytes,
                  state?.etag == nil || state?.etag == etag else {
                throw RemoteVaultError.integrityMismatch
            }

            let expectedLength = Int(endExclusive - offset)
            var chunk = Data()
            chunk.reserveCapacity(expectedLength)
            for try await byte in bytes {
                guard chunk.count < expectedLength else { throw RemoteVaultError.integrityMismatch }
                chunk.append(byte)
            }
            guard chunk.count == expectedLength,
                  let digestHeader = http.value(forHTTPHeaderField: "Content-Digest"),
                  Self.matchesContentDigest(digestHeader, data: chunk) else {
                throw RemoteVaultError.integrityMismatch
            }

            if !fileManager.fileExists(atPath: partialURL.path) {
                guard fileManager.createFile(atPath: partialURL.path, contents: nil) else {
                    throw RemoteVaultError.invalidLocalFile
                }
            }
            let handle = try FileHandle(forWritingTo: partialURL)
            do {
                try handle.seekToEnd()
                try handle.write(contentsOf: chunk)
                try handle.synchronize()
                try handle.close()
            } catch {
                try? handle.close()
                throw error
            }
            let completed = endExclusive
            state = VaultDownloadResumeState(
                recordingID: recordingID,
                etag: etag,
                totalBytes: totalBytes,
                sha256: expectedSHA,
                completedBytes: completed
            )
            let stateData = try JSONEncoder().encode(state)
            try stateData.write(to: stateURL, options: [.atomic])
            #if os(iOS)
            try fileManager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: partialURL.path)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var partial = partialURL
            try partial.setResourceValues(values)
            try fileManager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: stateURL.path)
            var stateValues = URLResourceValues()
            stateValues.isExcludedFromBackup = true
            var protectedStateURL = stateURL
            try protectedStateURL.setResourceValues(stateValues)
            #endif
        }

        let actualSize = try fileManager.attributesOfItem(atPath: partialURL.path)[.size] as? NSNumber
        guard actualSize?.int64Value == totalBytes,
              try Self.sha256(fileURL: partialURL) == expectedSHA else {
            throw RemoteVaultError.integrityMismatch
        }
        try fileManager.moveItem(at: partialURL, to: destinationURL)
        try? fileManager.removeItem(at: stateURL)
    }

    static func parseContentRange(_ value: String) -> (start: Int64, endInclusive: Int64, total: Int64)? {
        guard value.hasPrefix("bytes ") else { return nil }
        let components = value.dropFirst(6).split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 2 else { return nil }
        let bounds = components[0].split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2,
              let start = Int64(bounds[0]),
              let end = Int64(bounds[1]),
              let total = Int64(components[1]),
              start >= 0, end >= start, total > end else { return nil }
        return (start, end, total)
    }

    static func matchesContentDigest(_ value: String, data: Data) -> Bool {
        guard value.hasPrefix("sha-256=:"),
              value.hasSuffix(":"),
              let supplied = Data(base64Encoded: String(value.dropFirst(9).dropLast())) else {
            return false
        }
        return supplied == Data(SHA256.hash(data: data))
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

    private func send<T: Decodable>(path: String, method: String, body: Data? = nil, idempotencyKey: String? = nil) async throws -> T {
        var request = try makeRequest(path: path, method: method)
        request.httpBody = body
        if let idempotencyKey { request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key") }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: request)
        try validate(response)
        return try decode(T.self, from: data)
    }

    private func sendNoContent(path: String, method: String, acceptedStatuses: Set<Int>) async throws {
        var request = try makeRequest(path: path, method: method)
        request.timeoutInterval = 10
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              VaultOriginPolicy.sameOrigin(baseURL, http.url) else {
            throw RemoteVaultError.invalidResponse
        }
        guard acceptedStatuses.contains(http.statusCode) else {
            throw RemoteVaultError.httpStatus(http.statusCode)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    private func pathSegment(_ value: String) throws -> String {
        guard !value.isEmpty, value != ".", value != "..",
              let encoded = value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) else {
            throw RemoteVaultError.invalidResponse
        }
        return encoded
    }

    private func makeRequest(path: String, method: String) throws -> URLRequest {
        guard let token = try credentialStore.readToken(), !token.isEmpty else { throw RemoteVaultError.missingCredential }
        let relativePath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        var request = URLRequest(url: baseURL.appending(path: relativePath))
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse,
              http.url?.scheme == baseURL.scheme, http.url?.host == baseURL.host, http.url?.port == baseURL.port else {
            throw RemoteVaultError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else { throw RemoteVaultError.httpStatus(http.statusCode) }
    }
}

private struct VaultDownloadResumeState: Codable {
    let recordingID: String
    let etag: String
    let totalBytes: Int64
    let sha256: String
    let completedBytes: Int64
}

private final class VaultNoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

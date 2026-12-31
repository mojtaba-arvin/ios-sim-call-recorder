import CryptoKit
import Foundation

public enum GhifMobileAPIError: Error, Equatable {
    case invalidBaseURL
    case notAuthenticated
    case sessionChanged
    case installationStoreRequired
    case unauthorized
    case rateLimited(retryAfter: TimeInterval)
    case httpFailure(status: Int, serverCode: String?)
    case invalidResponse
    case credentialStoreFailure
}

private struct GhifRefreshRequest: Encodable {
    let refreshToken: String
    enum CodingKeys: String, CodingKey { case refreshToken = "refresh_token" }
}

private struct GhifAPIErrorEnvelope: Decodable {
    let error: String
}

/// Version-pinned OTP/session/device adapter. Tokens are persisted only in the
/// device-only Keychain; request bodies and headers are never logged.
public actor GhifMobileAPIClient {
    private let baseURL: URL
    private let transport: any GhifHTTPTransport
    private let credentialStore: any GhifCredentialStore
    private let installationIdentifierStore: (any GhifInstallationIdentifierStore)?
    private let now: @Sendable () -> Date
    private var credentialGeneration: UInt64 = 0
    private var refreshTask: Task<GhifStoredCredentials, Error>?
    private var refreshTaskGeneration: UInt64?

    /// Uses the app's device-only Keychain stores and a redirect-rejecting HTTPS transport.
    public init(baseURL: URL) throws {
        self.baseURL = try Self.validateBaseURL(baseURL)
        self.transport = URLSessionGhifHTTPTransport()
        self.credentialStore = try KeychainGhifCredentialStore()
        self.installationIdentifierStore = try KeychainGhifInstallationIdentifierStore()
        self.now = { Date() }
    }

    /// Internal injection seam for deterministic tests; credential material is never
    /// part of the public app-facing API.
    init(
        baseURL: URL,
        transport: any GhifHTTPTransport,
        credentialStore: any GhifCredentialStore,
        installationIdentifierStore: (any GhifInstallationIdentifierStore)? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) throws {
        self.baseURL = try Self.validateBaseURL(baseURL)
        self.transport = transport
        self.credentialStore = credentialStore
        self.installationIdentifierStore = installationIdentifierStore
        self.now = now
    }

    private static func validateBaseURL(_ baseURL: URL) throws -> URL {
        guard let components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else {
            throw GhifMobileAPIError.invalidBaseURL
        }
        var allowsLocalHTTP = false
        #if DEBUG
        allowsLocalHTTP = scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host)
        #endif
        guard scheme == "https" || allowsLocalHTTP else {
            throw GhifMobileAPIError.invalidBaseURL
        }
        return baseURL
    }

    /// The API intentionally returns the same response shape for known and unknown numbers.
    public func requestOTP(phone: String, region: String? = nil) async throws -> GhifOtpChallenge {
        let body = try GhifOtpChallengeRequest(phone: phone, region: region)
        let response = try await send(
            path: "v1/auth/otp/challenges",
            method: .post,
            body: try encode(body)
        )
        try requireStatus(response, expected: 202)
        let challenge = try decode(GhifOtpChallenge.self, from: response.body)
        guard challenge.expiresAt > now() else { throw GhifMobileAPIError.invalidResponse }
        return challenge
    }

    /// Verifies the six-digit challenge and saves the returned rotating token pair to Keychain.
    /// No access or refresh token is returned to the caller.
    public func verifyOTP(
        challengeID: UUID,
        code: String,
        displayName: String? = nil
    ) async throws {
        let verificationGeneration = credentialGeneration
        let installationID = try installationIdentifierStore?.loadOrCreate()
        let body = try GhifOtpVerifyRequest(
            challengeID: challengeID,
            code: code,
            clientDeviceID: installationID,
            displayName: displayName,
            platform: installationID == nil ? nil : .ios
        )
        let response = try await send(
            path: "v1/auth/otp/verify",
            method: .post,
            body: try encode(body)
        )
        try requireStatus(response, expected: 200)
        let tokenSet = try decode(GhifTokenSet.self, from: response.body)
        guard tokenSet.expiresAt > now() else { throw GhifMobileAPIError.invalidResponse }
        guard credentialGeneration == verificationGeneration else {
            throw GhifMobileAPIError.sessionChanged
        }
        credentialGeneration &+= 1
        refreshTask = nil
        refreshTaskGeneration = nil
        do {
            try credentialStore.save(GhifStoredCredentials(tokenSet: tokenSet))
        } catch {
            try credentialStore.clear()
            throw error
        }
    }

    /// Explicit refresh is available to app lifecycle code. Authenticated calls
    /// also refresh automatically within 60 seconds of access-token expiry.
    public func refreshSession() async throws {
        _ = try await rotateCredentials()
    }

    public func inspectCurrentSession() async throws -> GhifSessionProjection {
        let response = try await authenticatedRequest(
            path: "v1/auth/session",
            method: .get
        )
        try requireStatus(response, expected: 200)
        return try decode(GhifSessionProjection.self, from: response.body)
    }

    /// Local credentials are cleared even when remote revocation fails. The
    /// thrown error distinguishes an unconfirmed server-side revoke from success.
    public func logoutCurrentSession() async throws {
        let logoutGeneration = credentialGeneration
        var remoteFailure: Error?
        var credentialsInvalidated = false
        for provider in [GhifPushTokenProvider.apns, .fcm] {
            guard try isLogoutGenerationCurrent(logoutGeneration) else {
                credentialsInvalidated = true
                remoteFailure = GhifMobileAPIError.notAuthenticated
                break
            }
            do {
                try await revokePushToken(provider: provider)
            } catch {
                guard try isLogoutGenerationCurrent(logoutGeneration) else {
                    credentialsInvalidated = true
                    remoteFailure = (error as? GhifMobileAPIError) == .sessionChanged
                        ? GhifMobileAPIError.notAuthenticated
                        : error
                    break
                }
                if remoteFailure == nil { remoteFailure = error }
            }
        }
        if !credentialsInvalidated {
            if try isLogoutGenerationCurrent(logoutGeneration) == false {
                credentialsInvalidated = true
                remoteFailure = GhifMobileAPIError.notAuthenticated
            }
        }
        if !credentialsInvalidated {
            do {
                let response = try await authenticatedRequest(
                    path: "v1/auth/logout",
                    method: .post
                )
                guard try isLogoutGenerationCurrent(logoutGeneration) else {
                    credentialsInvalidated = true
                    remoteFailure = GhifMobileAPIError.notAuthenticated
                    throw GhifMobileAPIError.notAuthenticated
                }
                try requireStatus(response, expected: 204)
            } catch {
                if try isLogoutGenerationCurrent(logoutGeneration) {
                    if remoteFailure == nil { remoteFailure = error }
                } else {
                    credentialsInvalidated = true
                    if remoteFailure == nil {
                        remoteFailure = (error as? GhifMobileAPIError) == .sessionChanged
                            ? GhifMobileAPIError.notAuthenticated
                            : error
                    }
                }
            }
        }
        if !credentialsInvalidated {
            do {
                try credentialStore.clear()
            } catch {
                throw GhifMobileAPIError.credentialStoreFailure
            }
            credentialGeneration &+= 1
            refreshTask = nil
            refreshTaskGeneration = nil
        }
        if let remoteFailure { throw remoteFailure }
    }

    /// Returns false when this generation was invalidated and no replacement
    /// credentials remain. A different live credential set is a new session.
    private func isLogoutGenerationCurrent(_ generation: UInt64) throws -> Bool {
        guard credentialGeneration != generation else { return true }
        do {
            if try credentialStore.load() != nil {
                throw GhifMobileAPIError.sessionChanged
            }
        } catch let error as GhifMobileAPIError {
            throw error
        } catch {
            throw GhifMobileAPIError.credentialStoreFailure
        }
        return false
    }

    public func listDevices() async throws -> [GhifDevice] {
        let response = try await authenticatedRequest(path: "v1/devices", method: .get)
        try requireStatus(response, expected: 200)
        return try decode(GhifDeviceList.self, from: response.body).devices
    }

    /// Registration uses a random stable installation UUID, never a hardware identifier.
    public func registerCurrentInstallation(displayName: String? = nil) async throws -> GhifDevice {
        guard let installationIdentifierStore else {
            throw GhifMobileAPIError.installationStoreRequired
        }
        let installationID = try installationIdentifierStore.loadOrCreate()
        let body = try GhifDeviceRequest(
            clientDeviceID: installationID,
            displayName: displayName,
            platform: .ios
        )
        let response = try await authenticatedRequest(
            path: "v1/devices",
            method: .post,
            body: try encode(body)
        )
        try requireStatus(response, expected: 200)
        return try decode(GhifDevice.self, from: response.body)
    }

    /// Registers or rotates an APNs/FCM token for the authenticated iOS installation.
    /// Call only after the user enables notifications and the operating system grants permission;
    /// invoke again when the provider issues a replacement token. Registration is independent of
    /// offline recording, account login is required, and the raw token is never exposed in the response.
    /// Requires a device-bound session, established with registerCurrentInstallation().
    /// The token is sent only in the authenticated request body and is never returned.
    public func registerPushToken(
        provider: GhifPushTokenProvider,
        token: String
    ) async throws -> GhifPushTokenRegistration {
        let body = try GhifPushTokenRegistrationRequest(provider: provider, token: token)
        let response = try await authenticatedRequest(
            path: "v1/push-tokens",
            method: .post,
            body: try encode(body)
        )
        try requireStatus(response, expected: 200)
        let registration = try decode(GhifPushTokenRegistration.self, from: response.body)
        guard registration.provider == provider,
              registration.platform == "ios",
              registration.state == "registered" else {
            throw GhifMobileAPIError.invalidResponse
        }
        return registration
    }

    /// Lists token metadata for the current device-bound session.
    public func listPushTokenRegistrations() async throws -> [GhifPushTokenRegistration] {
        let response = try await authenticatedRequest(
            path: "v1/push-tokens",
            method: .get
        )
        try requireStatus(response, expected: 200)
        return try decode(GhifPushTokenRegistrationList.self, from: response.body).registrations
    }

    /// Requires a device-bound session; an absent registration (404) is already revoked.
    /// A 409 device-binding conflict is surfaced to the caller.
    public func revokePushToken(provider: GhifPushTokenProvider) async throws {
        let response = try await authenticatedRequest(
            path: "v1/push-tokens/" + provider.rawValue,
            method: .delete
        )
        if response.statusCode == 404 { return }
        try requireStatus(response, expected: 204)
    }

    public func revokeDevice(_ deviceID: UUID) async throws {
        let path = "v1/devices/\(deviceID.uuidString.lowercased())"
        let response = try await authenticatedRequest(path: path, method: .delete)
        try requireStatus(response, expected: 204)
    }

    /// Sends one bounded telemetry batch through the authenticated, optional API path.
    /// The caller must provide a synchronous consent predicate; it is rechecked at the transport boundary.
    public func sendTelemetryBatch(
        _ batch: GhifTelemetryBatch,
        shouldSend: @escaping @Sendable () -> Bool
    ) async throws -> GhifTelemetryBatchReceipt {
        try Task.checkCancellation()
        guard shouldSend() else { throw CancellationError() }
        let response = try await authenticatedRequest(
            path: "v1/telemetry/events",
            method: .post,
            body: try encode(batch),
            beforeSend: shouldSend
        )
        // A revocation can race a request that was already on the wire. Do not
        // return an acknowledgement receipt after the consent fence has closed.
        try Task.checkCancellation()
        guard shouldSend() else { throw CancellationError() }
        try requireStatus(response, expected: 200)
        let receipt = try decode(GhifTelemetryBatchReceipt.self, from: response.body)
        try receipt.validate(acknowledges: batch)
        return receipt
    }


    public func createRecordingUpload(
        contentType: String = "audio/wav",
        expectedSize: Int64,
        expectedSha256: String,
        durationMs: Int64,
        idempotencyKey: String
    ) async throws -> GhifUploadSession {
        guard contentType == "audio/wav",
              (Int64(16)...Int64(536_870_912)).contains(expectedSize),
              (Int64(1)...Int64(14_400_000)).contains(durationMs),
              expectedSha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              idempotencyKey.range(of: #"^[A-Za-z0-9._:-]{8,128}$"#, options: .regularExpression) != nil else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        let body = try encode(
            GhifRecordingUploadRequest(
                contentType: contentType,
                expectedSize: expectedSize,
                expectedSha256: expectedSha256,
                durationMs: durationMs
            )
        )
        let response = try await authenticatedRequest(
            path: "v1/recordings/uploads",
            method: .post,
            body: body,
            headers: ["Idempotency-Key": idempotencyKey]
        )
        try requireStatus(response, expected: [201])
        return try decode(GhifUploadSession.self, from: response.body)
    }

    func getRecordingUpload(sessionID: UUID) async throws -> GhifUploadSessionSnapshot {
        let path = "v1/recordings/uploads/" + sessionID.uuidString.lowercased()
        let response = try await authenticatedRequest(path: path, method: .get)
        try requireStatus(response, expected: [200])
        let snapshot = try decode(GhifUploadSessionSnapshot.self, from: response.body)
        guard Set(snapshot.parts.map(\.partNumber)).count == snapshot.parts.count,
              snapshot.parts.allSatisfy({ (1...snapshot.session.expectedParts).contains($0.partNumber) }) else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        return snapshot
    }

    @discardableResult
    public func uploadRecordingPart(
        sessionID: UUID,
        partNumber: Int,
        data: Data,
        sha256: String
    ) async throws -> GhifUploadPartReceipt {
        guard partNumber > 0, !data.isEmpty, data.count <= GhifUploadLimits.maximumPartSizeBytes,
              sha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        let path = "v1/recordings/uploads/" + sessionID.uuidString.lowercased() + "/parts/" + String(partNumber)
        let response = try await authenticatedRequest(
            path: path,
            method: .put,
            body: data,
            headers: [
                "Content-Type": "application/octet-stream",
                "X-Part-SHA256": sha256
            ]
        )
        try requireStatus(response, expected: [200])
        let receipt = try decode(GhifUploadPartReceipt.self, from: response.body)
        guard receipt.partNumber == partNumber,
              receipt.size == Int64(data.count),
              receipt.sha256 == sha256 else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        return receipt
    }

    public func finalizeRecordingUpload(sessionID: UUID) async throws -> GhifRecording {
        let path = "v1/recordings/uploads/" + sessionID.uuidString.lowercased() + "/finalize"
        let response = try await authenticatedRequest(path: path, method: .post)
        try requireStatus(response, expected: [200, 202])
        return try decode(GhifRecording.self, from: response.body)
    }

    public func getRecordingProcessingStatus(recordingID: UUID) async throws -> GhifRecordingProcessingStatus {
        let path = "v1/recordings/" + recordingID.uuidString.lowercased() + "/processing"
        let response = try await authenticatedRequest(path: path, method: .get)
        try requireStatus(response, expected: [200])
        let status = try decode(GhifRecordingProcessingStatus.self, from: response.body)
        guard status.recordingID == recordingID else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
        return status
    }

    public func getRecordingProcessingResult(recordingID: UUID) async throws -> GhifRecordingProcessingResult {
        let path = "v1/recordings/" + recordingID.uuidString.lowercased() + "/processing/result"
        let response = try await authenticatedRequest(path: path, method: .get)
        try requireStatus(response, expected: [200, 202])
        let result = try decode(GhifRecordingProcessingResult.self, from: response.body)
        guard result.recordingID == recordingID else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
        return result
    }

    public func cancelRecordingUpload(sessionID: UUID) async throws {
        let path = "v1/recordings/uploads/" + sessionID.uuidString.lowercased()
        let response = try await authenticatedRequest(path: path, method: .delete)
        try requireStatus(response, expected: [204])
    }

    /// Streams a WAV file in bounded parts. Retrying with the same idempotency
    /// key retrieves the original upload session and skips parts already stored
    /// by the server, including after app termination or a lost response.
    public func uploadRecording(
        at fileURL: URL,
        durationMs: Int64,
        idempotencyKey: String
    ) async throws -> GhifRecording {
        let (expectedSize, expectedSha256) = try Self.recordingFingerprint(at: fileURL)
        let session = try await createRecordingUpload(
            expectedSize: expectedSize,
            expectedSha256: expectedSha256,
            durationMs: durationMs,
            idempotencyKey: idempotencyKey
        )
        guard session.status != "cancelled", session.status != "expired", session.status != "failed",
              session.expectedSize == expectedSize,
              session.expectedSha256 == expectedSha256,
              session.contentType == "audio/wav" else {
            throw GhifMobileAPIModelError.uploadSessionExpired
        }
        let snapshot: GhifUploadSessionSnapshot
        do {
            snapshot = try await getRecordingUpload(sessionID: session.id)
        } catch GhifMobileAPIError.httpFailure(let status, _) where status == 404 || status == 410 {
            throw GhifMobileAPIModelError.uploadSessionExpired
        }
        guard snapshot.session.status != "cancelled",
              snapshot.session.status != "expired",
              snapshot.session.status != "failed" else {
            throw GhifMobileAPIModelError.uploadSessionExpired
        }
        guard snapshot.session.id == session.id,
              snapshot.session.recordingID == session.recordingID,
              snapshot.session.expectedSize == expectedSize,
              snapshot.session.expectedSha256 == expectedSha256 else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        let expectedParts = Int((expectedSize + Int64(session.partSize) - 1) / Int64(session.partSize))
        guard session.partSize >= 16, session.expectedParts == expectedParts else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }

        let storedParts = Dictionary(uniqueKeysWithValues: snapshot.parts.map { ($0.partNumber, $0) })
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        for partNumber in 1...session.expectedParts {
            let offset = Int64(partNumber - 1) * Int64(session.partSize)
            let count = Int(min(Int64(session.partSize), expectedSize - offset))
            try handle.seek(toOffset: UInt64(offset))
            guard let data = try handle.read(upToCount: count), data.count == count else {
                throw GhifMobileAPIError.invalidResponse
            }
            let partHash = Self.sha256(data)
            if let stored = storedParts[partNumber] {
                guard stored.size == data.count, stored.sha256 == partHash else {
                    throw GhifMobileAPIModelError.invalidUploadMetadata
                }
                continue
            }
            _ = try await uploadRecordingPart(
                sessionID: session.id,
                partNumber: partNumber,
                data: data,
                sha256: partHash
            )
        }
        let recording = try await finalizeRecordingUpload(sessionID: session.id)
        guard recording.id == session.recordingID else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        return recording
    }

    public static func sha256(of fileURL: URL) throws -> String {
        try recordingFingerprint(at: fileURL).1
    }

    private static func recordingFingerprint(at fileURL: URL) throws -> (Int64, String) {
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        guard let size = (attributes[.size] as? NSNumber)?.int64Value,
              (Int64(16)...Int64(536_870_912)).contains(size) else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        guard let header = try handle.read(upToCount: 12),
              header.count == 12,
              String(decoding: header.prefix(4), as: UTF8.self) == "RIFF",
              String(decoding: header.suffix(4), as: UTF8.self) == "WAVE" else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        try handle.seek(toOffset: 0)
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (size, digest)
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func authenticatedRequest(
        path: String,
        method: GhifHTTPMethod,
        body: Data? = nil,
        headers: [String: String] = [:],
        beforeSend: (@Sendable () -> Bool)? = nil
    ) async throws -> GhifHTTPResponse {
        let requestGeneration = credentialGeneration
        let initial = try await validCredentials()
        guard credentialGeneration == requestGeneration else {
            throw GhifMobileAPIError.sessionChanged
        }
        var response = try await send(
            path: path,
            method: method,
            body: body,
            accessToken: initial.accessToken,
            headers: headers,
            beforeSend: beforeSend
        )
        guard credentialGeneration == requestGeneration else {
            throw GhifMobileAPIError.sessionChanged
        }

        if response.statusCode == 401 {
            guard let latest = try credentialStore.load() else {
                throw GhifMobileAPIError.unauthorized
            }
            let refreshed: GhifStoredCredentials
            if latest.refreshToken != initial.refreshToken {
                // Another concurrent request already rotated this one-time token.
                if latest.expiresAt.timeIntervalSince(now()) <= 60 {
                    refreshed = try await rotateCredentials(using: latest.refreshToken)
                } else {
                    refreshed = latest
                }
            } else {
                refreshed = try await rotateCredentials(using: initial.refreshToken)
            }
            guard credentialGeneration == requestGeneration else {
                throw GhifMobileAPIError.sessionChanged
            }
            response = try await send(
                path: path,
                method: method,
                body: body,
                accessToken: refreshed.accessToken,
                headers: headers,
                beforeSend: beforeSend
            )
            guard credentialGeneration == requestGeneration else {
                throw GhifMobileAPIError.sessionChanged
            }
            if response.statusCode == 401 {
                let latest = try credentialStore.load()
                if latest?.refreshToken == refreshed.refreshToken {
                    try credentialStore.clear()
                    credentialGeneration &+= 1
                    refreshTask = nil
                    refreshTaskGeneration = nil
                }
                throw GhifMobileAPIError.unauthorized
            }
        }
        return response
    }

    private func validCredentials() async throws -> GhifStoredCredentials {
        guard let current = try credentialStore.load() else {
            throw GhifMobileAPIError.notAuthenticated
        }
        guard current.expiresAt.timeIntervalSince(now()) <= 60 else {
            return current
        }
        return try await rotateCredentials(using: current.refreshToken)
    }

    private func rotateCredentials(using suppliedRefreshToken: String? = nil) async throws -> GhifStoredCredentials {
        let generation = credentialGeneration
        if let refreshTask, refreshTaskGeneration == generation {
            return try await refreshTask.value
        }
        guard let current = try credentialStore.load() else {
            throw GhifMobileAPIError.notAuthenticated
        }
        if let suppliedRefreshToken, suppliedRefreshToken != current.refreshToken {
            // The token was already rotated by another request; never reuse it.
            return current
        }
        let refreshToken = current.refreshToken
        let task = Task {
            try await self.performRefresh(using: refreshToken, generation: generation)
        }
        refreshTask = task
        refreshTaskGeneration = generation
        do {
            let updated = try await task.value
            if refreshTaskGeneration == generation {
                refreshTask = nil
                refreshTaskGeneration = nil
            }
            return updated
        } catch {
            if refreshTaskGeneration == generation {
                refreshTask = nil
                refreshTaskGeneration = nil
            }
            throw error
        }
    }

    private func performRefresh(
        using refreshToken: String,
        generation: UInt64
    ) async throws -> GhifStoredCredentials {
        let body = try encode(GhifRefreshRequest(refreshToken: refreshToken))
        let response = try await send(
            path: "v1/auth/refresh",
            method: .post,
            body: body
        )
        do {
            try requireStatus(response, expected: 200)
        } catch GhifMobileAPIError.unauthorized {
            guard credentialGeneration == generation else {
                guard let latest = try credentialStore.load() else {
                    throw GhifMobileAPIError.notAuthenticated
                }
                return latest
            }
            try credentialStore.clear()
            credentialGeneration &+= 1
            throw GhifMobileAPIError.unauthorized
        }
        let tokenSet = try decode(GhifTokenSet.self, from: response.body)
        guard tokenSet.expiresAt > now() else { throw GhifMobileAPIError.invalidResponse }
        guard credentialGeneration == generation else {
            guard let latest = try credentialStore.load() else {
                throw GhifMobileAPIError.notAuthenticated
            }
            return latest
        }
        let updated = GhifStoredCredentials(tokenSet: tokenSet)
        try credentialStore.save(updated)
        return updated
    }

    private func send(
        path: String,
        method: GhifHTTPMethod,
        body: Data? = nil,
        accessToken: String? = nil,
        headers additionalHeaders: [String: String] = [:],
        beforeSend: (@Sendable () -> Bool)? = nil
    ) async throws -> GhifHTTPResponse {
        let url = baseURL.appending(path: path)
        var headers = ["Accept": "application/json", "Cache-Control": "no-store"]
        if body != nil { headers["Content-Type"] = "application/json" }
        if let accessToken { headers["Authorization"] = "Bearer \(accessToken)" }
        headers.merge(additionalHeaders) { _, new in new }
        try Task.checkCancellation()
        if let beforeSend, !beforeSend() {
            throw CancellationError()
        }
        return try await transport.send(
            GhifHTTPRequest(method: method, url: url, headers: headers, body: body)
        )
    }

    private func requireStatus(_ response: GhifHTTPResponse, expected: Int) throws {
        try requireStatus(response, expected: Set([expected]))
    }

    private func requireStatus(_ response: GhifHTTPResponse, expected: Set<Int>) throws {
        guard !expected.contains(response.statusCode) else { return }
        if response.statusCode == 401 { throw GhifMobileAPIError.unauthorized }
        if response.statusCode == 429 {
            let retryAfter = response.header("retry-after").flatMap(TimeInterval.init) ?? 60
            throw GhifMobileAPIError.rateLimited(retryAfter: max(1, retryAfter))
        }
        let candidate = try? decode(GhifAPIErrorEnvelope.self, from: response.body).error
        let serverCode = candidate.flatMap {
            $0.range(of: #"^[a-z0-9_]{1,64}$"#, options: .regularExpression) == nil ? nil : $0
        }
        throw GhifMobileAPIError.httpFailure(status: response.statusCode, serverCode: serverCode)
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw GhifMobileAPIError.invalidResponse
        }
    }
}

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
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else {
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
        do {
            let response = try await authenticatedRequest(
                path: "v1/auth/logout",
                method: .post
            )
            guard credentialGeneration == logoutGeneration else {
                throw GhifMobileAPIError.sessionChanged
            }
            try requireStatus(response, expected: 204)
            try credentialStore.clear()
            credentialGeneration &+= 1
            refreshTask = nil
            refreshTaskGeneration = nil
        } catch {
            if credentialGeneration == logoutGeneration {
                try credentialStore.clear()
                credentialGeneration &+= 1
                refreshTask = nil
                refreshTaskGeneration = nil
            }
            throw error
        }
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

    public func revokeDevice(_ deviceID: UUID) async throws {
        let path = "v1/devices/\(deviceID.uuidString.lowercased())"
        let response = try await authenticatedRequest(path: path, method: .delete)
        try requireStatus(response, expected: 204)
    }

    /// Sends one bounded telemetry batch through the authenticated, optional API path.
    /// The caller remains responsible for explicit opt-in and queue acknowledgement.
    public func sendTelemetryBatch(_ batch: GhifTelemetryBatch) async throws -> GhifTelemetryBatchReceipt {
        let response = try await authenticatedRequest(
            path: "v1/telemetry/events",
            method: .post,
            body: try encode(batch)
        )
        try requireStatus(response, expected: 200)
        let receipt = try decode(GhifTelemetryBatchReceipt.self, from: response.body)
        try receipt.validate(acknowledges: batch)
        return receipt
    }

    private func authenticatedRequest(
        path: String,
        method: GhifHTTPMethod,
        body: Data? = nil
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
            accessToken: initial.accessToken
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
                accessToken: refreshed.accessToken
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
        accessToken: String? = nil
    ) async throws -> GhifHTTPResponse {
        let url = baseURL.appending(path: path)
        var headers = ["Accept": "application/json", "Cache-Control": "no-store"]
        if body != nil { headers["Content-Type"] = "application/json" }
        if let accessToken { headers["Authorization"] = "Bearer \(accessToken)" }
        return try await transport.send(
            GhifHTTPRequest(method: method, url: url, headers: headers, body: body)
        )
    }

    private func requireStatus(_ response: GhifHTTPResponse, expected: Int) throws {
        guard response.statusCode != expected else { return }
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

import CryptoKit
import Foundation
import XCTest
@testable import GhifMobileClient

private actor StubGhifTransport: GhifHTTPTransport {
    private var responses: [GhifHTTPResponse]
    private var requests: [GhifHTTPRequest] = []
    private var requestWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
    private let firstRequestDelay: UInt64

    init(responses: [GhifHTTPResponse], firstRequestDelay: UInt64 = 0) {
        self.responses = responses
        self.firstRequestDelay = firstRequestDelay
    }

    func send(_ request: GhifHTTPRequest) async throws -> GhifHTTPResponse {
        requests.append(request)
        guard !responses.isEmpty else { throw GhifHTTPTransportError.nonHTTPResponse }
        let response = responses.removeFirst()
        let ready = requestWaiters.filter { requests.count >= $0.0 }
        requestWaiters.removeAll { requests.count >= $0.0 }
        for waiter in ready { waiter.1.resume() }
        if requests.count == 1, firstRequestDelay > 0 {
            try await Task.sleep(nanoseconds: firstRequestDelay)
        }
        return response
    }

    func waitForRequestCount(_ count: Int) async {
        if requests.count >= count { return }
        await withCheckedContinuation { continuation in
            requestWaiters.append((count, continuation))
        }
    }

    func recordedRequests() -> [GhifHTTPRequest] { requests }
}

private final class MemoryGhifCredentialStore: GhifCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: GhifStoredCredentials?
    private let failClear: Bool

    init(_ value: GhifStoredCredentials? = nil, failClear: Bool = false) {
        self.value = value
        self.failClear = failClear
    }

    func load() throws -> GhifStoredCredentials? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func save(_ credentials: GhifStoredCredentials) throws {
        lock.lock()
        defer { lock.unlock() }
        value = credentials
    }

    func clear() throws {
        lock.lock()
        defer { lock.unlock() }
        if failClear {
            throw GhifCredentialStoreError.keychainFailure(-1)
        }
        value = nil
    }
}

private struct FixedInstallationIdentifierStore: GhifInstallationIdentifierStore {
    let identifier: String
    func loadOrCreate() throws -> String { identifier }
}

private struct TokenFixture: Encodable {
    let accessToken: String
    let refreshToken: String
    let tokenType = "Bearer"
    let expiresAt: Date

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case expiresAt = "expires_at"
    }
}


private struct TelemetryReceiptEventFixture: Encodable {
    let eventID: UUID
    let disposition: String
    enum CodingKeys: String, CodingKey { case eventID = "event_id"; case disposition }
}

private final class ConsentProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var checks = 0

    func allowsSend() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        checks += 1
        return checks < 3
    }

    var checkCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return checks
    }
}

private struct TelemetryReceiptFixture: Encodable {
    let acceptedCount: Int
    let duplicateCount: Int
    let events: [TelemetryReceiptEventFixture]
    enum CodingKeys: String, CodingKey {
        case acceptedCount = "accepted_count"
        case duplicateCount = "duplicate_count"
        case events
    }
}

final class GhifMobileAPIClientTests: XCTestCase {
    private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    private func json<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    private func response<T: Encodable>(_ status: Int, _ value: T, headers: [String: String] = [:]) throws -> GhifHTTPResponse {
        GhifHTTPResponse(statusCode: status, headers: headers, body: try json(value))
    }

    private func credentials(
        access: String = "access-token-old",
        refresh: String = String(repeating: "r", count: 40),
        expiry: Date? = nil
    ) throws -> GhifStoredCredentials {
        let fixture = TokenFixture(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: expiry ?? fixedNow.addingTimeInterval(3_600)
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tokenSet = try decoder.decode(GhifTokenSet.self, from: json(fixture))
        return GhifStoredCredentials(tokenSet: tokenSet)
    }


    private func fixtureObject(_ name: String) throws -> [String: Any] {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "mobile-client-api-v1", withExtension: "json")
        )
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        )
        let fixtures = try XCTUnwrap(root["fixtures"] as? [[String: Any]])
        return try XCTUnwrap(fixtures.first { ($0["name"] as? String) == name })
    }

    private func fixtureBody(_ name: String) throws -> [String: Any] {
        try XCTUnwrap(fixtureObject(name)["body"] as? [String: Any])
    }

    private func fixtureResponse(
        _ name: String,
        bodyOverride: [String: Any]? = nil,
        statusOverride: Int? = nil
    ) throws -> GhifHTTPResponse {
        let fixture = try fixtureObject(name)
        let status = statusOverride
            ?? (fixture["status"] as? Int)
            ?? (fixture["status"] as? String).flatMap(Int.init)
            ?? 200
        let headers = fixture["headers"] as? [String: String] ?? [:]
        let bodyData: Data
        if let body = bodyOverride ?? (fixture["body"] as? [String: Any]) {
            bodyData = try JSONSerialization.data(withJSONObject: body)
        } else if fixture["body"] is NSNull {
            bodyData = Data()
        } else {
            throw NSError(domain: "GhifMobileAPIClientTests.Fixture", code: 1)
        }
        return GhifHTTPResponse(statusCode: status, headers: headers, body: bodyData)
    }

    private func resourceData(_ name: String, fileExtension: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: fileExtension)
        )
        return try Data(contentsOf: url)
    }

    private func gitBlobSHA(_ data: Data) -> String {
        var payload = Data("blob \(data.count)\0".utf8)
        payload.append(data)
        return Insecure.SHA1.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    }

    private func sessionResponse() throws -> GhifHTTPResponse {
        try response(200, SessionFixture(
            sessionID: UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001")!,
            deviceID: nil,
            expiresAt: fixedNow.addingTimeInterval(86_400),
            active: true
        ))
    }

    private func client(
        transport: StubGhifTransport,
        store: MemoryGhifCredentialStore = MemoryGhifCredentialStore(),
        installationStore: (any GhifInstallationIdentifierStore)? = nil,
        baseURL: URL = URL(string: "https://api.ghif.example")!
    ) throws -> GhifMobileAPIClient {
        let instant = fixedNow
        return try GhifMobileAPIClient(
            baseURL: baseURL,
            transport: transport,
            credentialStore: store,
            installationIdentifierStore: installationStore,
            now: { instant }
        )
    }


    func testSessionProjectionRequiresNullableDeviceKeyAndRejectsUnknownFields() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let missingDevice = Data("""
        {
          "session_id": "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001",
          "expires_at": "2030-01-01T00:00:00Z",
          "active": true
        }
        """.utf8)
        XCTAssertThrowsError(try decoder.decode(GhifSessionProjection.self, from: missingDevice))

        let unknownField = Data("""
        {
          "session_id": "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001",
          "device_id": null,
          "expires_at": "2030-01-01T00:00:00Z",
          "active": true,
          "account_id": "must-not-be-accepted"
        }
        """.utf8)
        XCTAssertThrowsError(try decoder.decode(GhifSessionProjection.self, from: unknownField)) { error in
            XCTAssertEqual(error as? GhifMobileAPIModelError, .unknownResponseFields)
        }
    }

    func testTokenResponseRejectsUnknownFields() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = Data("""
        {
          "access_token": "access",
          "refresh_token": "abcdefghijklmnopqrstuvwxyz123456",
          "token_type": "Bearer",
          "expires_at": "2030-01-01T00:00:00Z",
          "user_id": "must-not-be-accepted"
        }
        """.utf8)
        XCTAssertThrowsError(try decoder.decode(GhifTokenSet.self, from: data)) { error in
            XCTAssertEqual(error as? GhifMobileAPIModelError, .unknownResponseFields)
        }
    }

    func testBaseURLAllowsOnlyDebugLoopbackHTTPAndRejectsEmbeddedCredentials() {
        #if DEBUG
        XCTAssertNoThrow(try GhifMobileAPIClient(
            baseURL: URL(string: "http://127.0.0.1:8080")!,
            transport: StubGhifTransport(responses: []),
            credentialStore: MemoryGhifCredentialStore()
        ))
        #else
        XCTAssertThrowsError(try GhifMobileAPIClient(
            baseURL: URL(string: "http://127.0.0.1:8080")!,
            transport: StubGhifTransport(responses: []),
            credentialStore: MemoryGhifCredentialStore()
        ))
        #endif
        XCTAssertThrowsError(try GhifMobileAPIClient(
            baseURL: URL(string: "http://api.ghif.example")!,
            transport: StubGhifTransport(responses: []),
            credentialStore: MemoryGhifCredentialStore()
        ))
        XCTAssertThrowsError(try GhifMobileAPIClient(
            baseURL: URL(string: "https://user:secret@api.ghif.example")!,
            transport: StubGhifTransport(responses: []),
            credentialStore: MemoryGhifCredentialStore()
        ))
    }

    func testRequestOTPUsesContractPathAndDoesNotPutPhoneInURLOrHeaders() async throws {
        let challengeID = UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001")!
        let expiry = fixedNow.addingTimeInterval(300)
        let transport = StubGhifTransport(responses: [
            try response(202, ChallengeFixture(challengeID: challengeID, expiresAt: expiry))
        ])
        let api = try client(transport: transport)

        let challenge = try await api.requestOTP(phone: "+12025550123", region: "us")
        XCTAssertEqual(challenge.challengeID, challengeID)

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].method, .post)
        XCTAssertEqual(requests[0].url.path, "/v1/auth/otp/challenges")
        XCTAssertNil(requests[0].url.query)
        XCTAssertNil(requests[0].headers["Authorization"])
        XCTAssertEqual(requests[0].headers["Cache-Control"], "no-store")
        let body = try XCTUnwrap(requests[0].body)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(object["phone"], "+12025550123")
        XCTAssertEqual(object["region"], "US")
    }

    func testVerifyOTPStoresTokensAndUsesRandomInstallationIdentifier() async throws {
        let installID = "d3d9b40a-9b57-4d3d-bd83-7f6d2e8a4c10"
        let store = MemoryGhifCredentialStore()
        let tokenExpiry = fixedNow.addingTimeInterval(900)
        let transport = StubGhifTransport(responses: [
            try response(200, TokenFixture(
                accessToken: "new-access-token",
                refreshToken: String(repeating: "x", count: 48),
                expiresAt: tokenExpiry
            ))
        ])
        let api = try client(
            transport: transport,
            store: store,
            installationStore: FixedInstallationIdentifierStore(identifier: installID)
        )

        try await api.verifyOTP(
            challengeID: UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001")!,
            code: "123456",
            displayName: "Test iPhone"
        )

        let saved = try XCTUnwrap(store.load())
        XCTAssertEqual(saved.accessToken, "new-access-token")
        XCTAssertEqual(saved.refreshToken, String(repeating: "x", count: 48))
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.count, 1)
        XCTAssertNil(requests[0].headers["Authorization"])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(requests[0].body)) as? [String: Any])
        XCTAssertEqual(object["code"] as? String, "123456")
        XCTAssertEqual(object["client_device_id"] as? String, installID)
        XCTAssertEqual(object["platform"] as? String, "ios")
        XCTAssertNil(object["phone"])
    }

    func testExpiredAccessTokenIsRotatedBeforeSessionRequest() async throws {
        let store = MemoryGhifCredentialStore(try credentials(expiry: fixedNow.addingTimeInterval(-1)))
        let transport = StubGhifTransport(responses: [
            try response(200, TokenFixture(
                accessToken: "rotated-access",
                refreshToken: String(repeating: "n", count: 48),
                expiresAt: fixedNow.addingTimeInterval(900)
            )),
            try sessionResponse()
        ])
        let api = try client(transport: transport, store: store)

        let session = try await api.inspectCurrentSession()
        XCTAssertTrue(session.active)
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].url.path, "/v1/auth/refresh")
        XCTAssertEqual(requests[1].url.path, "/v1/auth/session")
        XCTAssertEqual(requests[1].headers["Authorization"], "Bearer rotated-access")
        let refreshBody = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(requests[0].body)) as? [String: String])
        XCTAssertEqual(refreshBody["refresh_token"], String(repeating: "r", count: 40))
        XCTAssertEqual(try store.load()?.refreshToken, String(repeating: "n", count: 48))
    }

    func testConcurrentExpiredRequestsShareOneTimeRefreshRotation() async throws {
        let store = MemoryGhifCredentialStore(try credentials(expiry: fixedNow.addingTimeInterval(-1)))
        let transport = StubGhifTransport(
            responses: [
                try response(200, TokenFixture(
                    accessToken: "single-rotated-access",
                    refreshToken: String(repeating: "z", count: 48),
                    expiresAt: fixedNow.addingTimeInterval(900)
                )),
                try sessionResponse(),
                try sessionResponse()
            ],
            firstRequestDelay: 100_000_000
        )
        let api = try client(transport: transport, store: store)

        async let first = api.inspectCurrentSession()
        async let second = api.inspectCurrentSession()
        let results = try await (first, second)
        XCTAssertTrue(results.0.active)
        XCTAssertTrue(results.1.active)

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.filter { $0.url.path == "/v1/auth/refresh" }.count, 1)
        XCTAssertEqual(requests.filter { $0.url.path == "/v1/auth/session" }.count, 2)
    }


    func testAccountSwitchCannotReceiveOrOverwriteInFlightRefreshResult() async throws {
        let store = MemoryGhifCredentialStore(try credentials(expiry: fixedNow.addingTimeInterval(-1)))
        let transport = StubGhifTransport(
            responses: [
                try response(200, TokenFixture(
                    accessToken: "old-account-rotated",
                    refreshToken: String(repeating: "o", count: 48),
                    expiresAt: fixedNow.addingTimeInterval(900)
                )),
                try response(200, TokenFixture(
                    accessToken: "new-account-access",
                    refreshToken: String(repeating: "n", count: 48),
                    expiresAt: fixedNow.addingTimeInterval(900)
                ))
            ],
            firstRequestDelay: 300_000_000
        )
        let api = try client(
            transport: transport,
            store: store,
            installationStore: FixedInstallationIdentifierStore(
                identifier: "d3d9b40a-9b57-4d3d-bd83-7f6d2e8a4c10"
            )
        )

        let oldSessionRequest = Task { try await api.inspectCurrentSession() }
        await transport.waitForRequestCount(1)
        try await api.verifyOTP(
            challengeID: UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001")!,
            code: "123456"
        )

        do {
            _ = try await oldSessionRequest.value
            XCTFail("An in-flight request from the previous account must not continue.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .sessionChanged)
        }
        XCTAssertEqual(try store.load()?.accessToken, "new-account-access")
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), ["/v1/auth/refresh", "/v1/auth/otp/verify"])
    }

    func testUnauthorizedRequestRefreshesOnceAndRetriesWithNewBearer() async throws {
        let store = MemoryGhifCredentialStore(try credentials())
        let transport = StubGhifTransport(responses: [
            GhifHTTPResponse(statusCode: 401),
            try response(200, TokenFixture(
                accessToken: "replacement-access",
                refreshToken: String(repeating: "q", count: 48),
                expiresAt: fixedNow.addingTimeInterval(900)
            )),
            try sessionResponse()
        ])
        let api = try client(transport: transport, store: store)

        _ = try await api.inspectCurrentSession()
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), [
            "/v1/auth/session",
            "/v1/auth/refresh",
            "/v1/auth/session"
        ])
        XCTAssertEqual(requests[0].headers["Authorization"], "Bearer access-token-old")
        XCTAssertEqual(requests[2].headers["Authorization"], "Bearer replacement-access")
    }

    func testDeviceRegistrationAndRevocationUseOwnerScopedContractRoutes() async throws {
        let deviceID = UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1002")!
        let installID = "d3d9b40a-9b57-4d3d-bd83-7f6d2e8a4c10"
        let store = MemoryGhifCredentialStore(try credentials())
        let device = DeviceFixture(
            id: deviceID,
            clientDeviceID: installID,
            displayName: "Test iPhone",
            platform: "ios",
            createdAt: fixedNow,
            lastSeenAt: fixedNow,
            revokedAt: nil
        )
        let transport = StubGhifTransport(responses: [
            try response(200, device),
            GhifHTTPResponse(statusCode: 204)
        ])
        let api = try client(
            transport: transport,
            store: store,
            installationStore: FixedInstallationIdentifierStore(identifier: installID)
        )

        let registered = try await api.registerCurrentInstallation(displayName: "Test iPhone")
        XCTAssertEqual(registered.id, deviceID)
        try await api.revokeDevice(deviceID)

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), [
            "/v1/devices",
            "/v1/devices/7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1002"
        ])
        XCTAssertTrue(requests.allSatisfy { $0.headers["Authorization"] == "Bearer access-token-old" })
    }

    func testLogoutClearsLocalCredentials() async throws {
        let store = MemoryGhifCredentialStore(try credentials())
        let transport = StubGhifTransport(responses: [
            GhifHTTPResponse(statusCode: 404),
            GhifHTTPResponse(statusCode: 404),
            GhifHTTPResponse(statusCode: 204)
        ])
        let api = try client(transport: transport, store: store)

        try await api.logoutCurrentSession()
        XCTAssertNil(try store.load())
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), [
            "/v1/push-tokens/apns",
            "/v1/push-tokens/fcm",
            "/v1/auth/logout"
        ])
    }


    func testRefreshTokenReuseRejectionClearsLocalCredentials() async throws {
        let store = MemoryGhifCredentialStore(try credentials())
        let transport = StubGhifTransport(responses: [
            GhifHTTPResponse(statusCode: 401),
            GhifHTTPResponse(statusCode: 401)
        ])
        let api = try client(transport: transport, store: store)

        do {
            _ = try await api.inspectCurrentSession()
            XCTFail("Expected the rejected refresh token to end the local session.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .unauthorized)
        }
        XCTAssertNil(try store.load())
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), ["/v1/auth/session", "/v1/auth/refresh"])
    }

    func testSessionInspectionWithoutCredentialsDoesNotSendNetworkRequest() async throws {
        let transport = StubGhifTransport(responses: [])
        let api = try client(transport: transport)
        do {
            _ = try await api.inspectCurrentSession()
            XCTFail("Expected unauthenticated request rejection.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .notAuthenticated)
        }
        let requests = await transport.recordedRequests()
        XCTAssertTrue(requests.isEmpty)
    }

    func testPushTokenClientPinsMergedGhifContractRevision() throws {
        let pin = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: resourceData("mobile-client-api-v1-contract-pin", fileExtension: "json")
            ) as? [String: Any]
        )
        let routes = try XCTUnwrap(pin["push_token_routes"] as? [String: String])
        let openAPI = try resourceData("MOBILE_CLIENT_API_V1", fileExtension: "yaml")
        let upstreamFixtures = try resourceData("mobile-client-api-v1-upstream", fileExtension: "json")
        let localFixtures = try resourceData("mobile-client-api-v1", fileExtension: "json")

        XCTAssertEqual(pin["contract_version"] as? String, "1.0.0")
        XCTAssertEqual(pin["source_repository"] as? String, "mojtaba-arvin/ghif")
        XCTAssertEqual(pin["source_commit"] as? String, "921f02006ec1e5730683227733542734528f793c")
        XCTAssertEqual(pin["openapi_path"] as? String, "docs/contracts/MOBILE_CLIENT_API_V1.yaml")
        XCTAssertEqual(pin["fixtures_path"] as? String, "tests/fixtures/mobile-client-api-v1.json")
        XCTAssertEqual(pin["openapi_blob_sha"] as? String, "8e79673a41c0aeb4f1907cca4ea6064500c99634")
        XCTAssertEqual(pin["fixtures_blob_sha"] as? String, "4befbb07db55862aafdb5c90c9d0b7dbc1b8b2a2")
        XCTAssertEqual(pin["local_fixture_path"] as? String, "mobile-client-api-v1.json")
        XCTAssertTrue((pin["local_fixture_projection"] as? String)?.contains("iOS-specific") == true)
        XCTAssertEqual(pin["local_fixture_blob_sha"] as? String, "054f9505ff11ba3eb6171751567b4e18d1472db0")
        XCTAssertEqual(gitBlobSHA(openAPI), pin["openapi_blob_sha"] as? String)
        XCTAssertEqual(gitBlobSHA(upstreamFixtures), pin["fixtures_blob_sha"] as? String)
        XCTAssertEqual(gitBlobSHA(localFixtures), pin["local_fixture_blob_sha"] as? String)
        XCTAssertEqual(routes["register_or_rotate"], "POST /v1/push-tokens")
        XCTAssertEqual(routes["list"], "GET /v1/push-tokens")
        XCTAssertEqual(routes["revoke"], "DELETE /v1/push-tokens/{provider}")
        XCTAssertEqual(pin["raw_token_returned"] as? Bool, false)
        XCTAssertEqual(pin["enabled_by_default"] as? Bool, false)

        let openAPIText = try XCTUnwrap(String(data: openAPI, encoding: .utf8))
        XCTAssertTrue(openAPIText.contains("/v1/push-tokens:"))
        XCTAssertTrue(openAPIText.contains("/v1/push-tokens/{provider}:"))

        let upstreamRoot = try XCTUnwrap(
            JSONSerialization.jsonObject(with: upstreamFixtures) as? [String: Any]
        )
        let localRoot = try XCTUnwrap(
            JSONSerialization.jsonObject(with: localFixtures) as? [String: Any]
        )
        let upstreamEntries = try XCTUnwrap(upstreamRoot["fixtures"] as? [[String: Any]])
        let localEntries = try XCTUnwrap(localRoot["fixtures"] as? [[String: Any]])
        XCTAssertEqual(localEntries.count, upstreamEntries.count)
        for (local, upstream) in zip(localEntries, upstreamEntries) {
            XCTAssertEqual(local["name"] as? String, upstream["name"] as? String)
            XCTAssertEqual(local["path"] as? String, upstream["path"] as? String)
            XCTAssertEqual(local["method"] as? String, upstream["method"] as? String)
            XCTAssertEqual(local["direction"] as? String, upstream["direction"] as? String)
            XCTAssertEqual(local["status"] as? String, upstream["status"] as? String)
        }
        let localPushRequest = try XCTUnwrap(localEntries.first { $0["name"] as? String == "push-token-register-request" })
        let upstreamPushRequest = try XCTUnwrap(upstreamEntries.first { $0["name"] as? String == "push-token-register-request" })
        let localPushResponse = try XCTUnwrap(localEntries.first { $0["name"] as? String == "push-token-register-response" })
        let localPushList = try XCTUnwrap(localEntries.first { $0["name"] as? String == "push-token-list-response" })
        XCTAssertEqual((localPushRequest["body"] as? [String: Any])?["platform"] as? String, "ios")
        XCTAssertEqual((upstreamPushRequest["body"] as? [String: Any])?["platform"] as? String, "android")
        XCTAssertEqual((localPushResponse["body"] as? [String: Any])?["platform"] as? String, "ios")
        let localRegistrations = ((localPushList["body"] as? [String: Any])?["registrations"] as? [[String: Any]]) ?? []
        XCTAssertFalse(localRegistrations.isEmpty)
        XCTAssertTrue(localRegistrations.allSatisfy { $0["platform"] as? String == "ios" })
    }

    func testPushTokenLifecycleUsesAuthenticatedDeviceScopedRoutesAndDoesNotReturnToken() async throws {
        let token = "fixture-only-not-a-real-provider-token"
        let store = MemoryGhifCredentialStore(try credentials())
        let transport = StubGhifTransport(responses: [
            try fixtureResponse("push-token-register-response"),
            try fixtureResponse("push-token-list-response"),
            try fixtureResponse("push-token-revoke-response")
        ])
        let api = try client(transport: transport, store: store)

        let created = try await api.registerPushToken(provider: .fcm, token: token)
        let registrations = try await api.listPushTokenRegistrations()
        try await api.revokePushToken(provider: .fcm)

        XCTAssertEqual(created.provider, .fcm)
        XCTAssertEqual(created.platform, "ios")
        XCTAssertEqual(created.state, "registered")
        XCTAssertEqual(registrations.count, 1)
        XCTAssertEqual(registrations[0].registrationID, created.registrationID)
        XCTAssertFalse(String(describing: created).contains(token))

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), [
            "/v1/push-tokens",
            "/v1/push-tokens",
            "/v1/push-tokens/fcm"
        ])
        XCTAssertEqual(requests.map(\.method), [.post, .get, .delete])
        XCTAssertEqual(requests[0].headers["Authorization"], "Bearer access-token-old")
        let requestBody = try XCTUnwrap(requests[0].body)
        let requestObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: requestBody) as? [String: String]
        )
        XCTAssertEqual(requestObject["provider"], "fcm")
        XCTAssertEqual(requestObject["platform"], "ios")
        XCTAssertEqual(requestObject["token"], token)
        XCTAssertTrue(requests.dropFirst().allSatisfy {
            $0.headers["Authorization"] == "Bearer access-token-old"
        })
    }

    func testPushTokenListRejectsUnknownFieldsAtEveryResponseLevel() async throws {
        var topLevelBody = try fixtureBody("push-token-list-response")
        topLevelBody["unexpected_token"] = "must-not-be-accepted"

        var nestedBody = try fixtureBody("push-token-list-response")
        var registrations = try XCTUnwrap(nestedBody["registrations"] as? [[String: Any]])
        registrations[0]["token"] = "must-not-be-accepted"
        nestedBody["registrations"] = registrations

        for body in [topLevelBody, nestedBody] {
            let transport = StubGhifTransport(responses: [
                try fixtureResponse("push-token-list-response", bodyOverride: body)
            ])
            let api = try client(
                transport: transport,
                store: MemoryGhifCredentialStore(try credentials())
            )
            do {
                _ = try await api.listPushTokenRegistrations()
                XCTFail("Unknown push-token response fields must be rejected.")
            } catch {
                XCTAssertEqual(error as? GhifMobileAPIError, .invalidResponse)
            }
        }
    }

    func testPushTokenRevocationSurfacesDeviceBindingConflict() async throws {
        let transport = StubGhifTransport(responses: [GhifHTTPResponse(statusCode: 409)])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))

        do {
            try await api.revokePushToken(provider: .apns)
            XCTFail("A device-binding conflict must not be treated as an already-revoked token.")
        } catch let error as GhifMobileAPIError {
            guard case .httpFailure(status: 409, serverCode: nil) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), ["/v1/push-tokens/apns"])
    }

    func testPushTokenRegistrationRejectsInvalidTokenBeforeNetwork() async throws {
        let transport = StubGhifTransport(responses: [])
        let api = try client(transport: transport)
        do {
            _ = try await api.registerPushToken(provider: .apns, token: "contains spaces")
            XCTFail("Expected invalid push token rejection.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIModelError, .invalidPushToken)
        }
        let requests = await transport.recordedRequests()
        XCTAssertTrue(requests.isEmpty)
    }

    func testDeviceListUsesAuthenticatedOwnerScopedRoute() async throws {
        let device = DeviceFixture(
            id: UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1002")!,
            clientDeviceID: "d3d9b40a-9b57-4d3d-bd83-7f6d2e8a4c10",
            displayName: "Test iPhone",
            platform: "ios",
            createdAt: fixedNow,
            lastSeenAt: fixedNow,
            revokedAt: nil
        )
        let store = MemoryGhifCredentialStore(try credentials())
        let transport = StubGhifTransport(responses: [try response(200, DeviceListFixture(devices: [device]))])
        let api = try client(transport: transport, store: store)

        let devices = try await api.listDevices()
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices[0].displayName, "Test iPhone")
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.first?.url.path, "/v1/devices")
        XCTAssertEqual(requests.first?.headers["Authorization"], "Bearer access-token-old")
    }

    func testRateLimitHonorsRetryAfterWithoutExposingResponseBody() async throws {
        let transport = StubGhifTransport(responses: [
            GhifHTTPResponse(
                statusCode: 429,
                headers: ["Retry-After": "120"],
                body: Data(#"{"error":"rate_limited","access_token":"must-not-leak"}"#.utf8)
            )
        ])
        let api = try client(transport: transport)

        do {
            _ = try await api.requestOTP(phone: "+12025550123")
            XCTFail("Expected rate limiting.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .rateLimited(retryAfter: 120))
            XCTAssertFalse(String(describing: error).contains("must-not-leak"))
        }
    }


    func testLogoutClearsLocalCredentialsWhenServerCannotConfirmRevocation() async throws {
        let store = MemoryGhifCredentialStore(try credentials())
        let transport = StubGhifTransport(responses: [
            GhifHTTPResponse(statusCode: 503, body: Data(#"{"error":"delivery_unavailable"}"#.utf8)),
            GhifHTTPResponse(statusCode: 404),
            GhifHTTPResponse(statusCode: 204)
        ])
        let api = try client(transport: transport, store: store)

        do {
            try await api.logoutCurrentSession()
            XCTFail("Expected remote revocation failure.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .httpFailure(status: 503, serverCode: "delivery_unavailable"))
        }
        XCTAssertNil(try store.load())
    }

    func testLogoutCompletesLocalSignOutWhenRefreshInvalidatesExpiredCredentials() async throws {
        let store = MemoryGhifCredentialStore(try credentials(expiry: fixedNow))
        let transport = StubGhifTransport(responses: [
            GhifHTTPResponse(statusCode: 401)
        ])
        let api = try client(transport: transport, store: store)

        do {
            try await api.logoutCurrentSession()
            XCTFail("An expired session rejected by refresh must report the authentication failure.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .unauthorized)
        }

        XCTAssertNil(try store.load())
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), ["/v1/auth/refresh"])
    }

    func testLogoutReportsCredentialClearFailureAndPreservesStoredCredentials() async throws {
        let stored = try credentials()
        let store = MemoryGhifCredentialStore(stored, failClear: true)
        let transport = StubGhifTransport(responses: [
            GhifHTTPResponse(statusCode: 404),
            GhifHTTPResponse(statusCode: 404),
            GhifHTTPResponse(statusCode: 204)
        ])
        let api = try client(transport: transport, store: store)

        do {
            try await api.logoutCurrentSession()
            XCTFail("A local credential-store failure must leave sign-out incomplete.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .credentialStoreFailure)
        }

        XCTAssertNotNil(try store.load())
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), [
            "/v1/push-tokens/apns",
            "/v1/push-tokens/fcm",
            "/v1/auth/logout"
        ])
    }

    func testLogoutDoesNotRevokeANewSessionWhenTheSessionChangesDuringPushRevocation() async throws {
        let oldStore = MemoryGhifCredentialStore(try credentials())
        let newRefreshToken = String(repeating: "n", count: 40)
        let newTokenSet = TokenFixture(
            accessToken: "access-token-new",
            refreshToken: newRefreshToken,
            expiresAt: fixedNow.addingTimeInterval(3_600)
        )
        let transport = StubGhifTransport(
            responses: [
                GhifHTTPResponse(statusCode: 204),
                try response(200, newTokenSet)
            ],
            firstRequestDelay: 100_000_000
        )
        let api = try client(transport: transport, store: oldStore)

        let logoutTask = Task { try await api.logoutCurrentSession() }
        await transport.waitForRequestCount(1)
        try await api.verifyOTP(challengeID: UUID(), code: "123456")

        do {
            try await logoutTask.value
            XCTFail("Logout must stop when the authenticated session changes.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .sessionChanged)
        }

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.map(\.url.path), [
            "/v1/push-tokens/apns",
            "/v1/auth/otp/verify"
        ])
        XCTAssertEqual(try oldStore.load()?.refreshToken, newRefreshToken)
    }

    func testInvalidPhoneCharactersAreRejectedBeforeNetwork() async throws {
        let transport = StubGhifTransport(responses: [])
        let api = try client(transport: transport)
        do {
            _ = try await api.requestOTP(phone: "+1-202-555-ABCD")
            XCTFail("Phone input must not contain letters.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIModelError, .invalidPhone)
        }
        let requests = await transport.recordedRequests()
        XCTAssertTrue(requests.isEmpty)
    }

    func testInvalidOTPAndRegionAreRejectedBeforeNetwork() async throws {
        let transport = StubGhifTransport(responses: [])
        let api = try client(transport: transport)
        do {
            try await api.verifyOTP(challengeID: UUID(), code: "12ab")
            XCTFail("Expected invalid OTP.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIModelError, .invalidOTP)
        }
        do {
            _ = try await api.requestOTP(phone: "+12025550123", region: "USA")
            XCTFail("Expected invalid region.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIModelError, .invalidRegion)
        }
        let requests = await transport.recordedRequests()
        XCTAssertTrue(requests.isEmpty)
    }

    func testRecordingUploadCreateUsesIdempotencyKeyAndStableRoute() async throws {
        let transport = StubGhifTransport(
            responses: [try fixtureResponse("recording-upload-create-response")]
        )
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))
        let sha256 = String(repeating: "a", count: 64)

        let session = try await api.createRecordingUpload(
            expectedSize: 44,
            expectedSha256: sha256,
            durationMs: 1_200,
            idempotencyKey: "ios-upload-fixture-001"
        )

        XCTAssertEqual(session.contentType, "audio/wav")
        XCTAssertEqual(session.expectedSize, 44)
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].method, .post)
        XCTAssertEqual(requests[0].url.path, "/v1/recordings/uploads")
        XCTAssertEqual(requests[0].headers["Idempotency-Key"], "ios-upload-fixture-001")
        XCTAssertEqual(requests[0].headers["Authorization"], "Bearer access-token-old")
    }

    func testRecordingUploadCreateRejectsUnboundedPartSizeBeforeArithmetic() async throws {
        var body = try fixtureBody("recording-upload-create-response")
        body["part_size"] = Int.max
        body["expected_parts"] = 1
        let transport = StubGhifTransport(responses: [
            try fixtureResponse("recording-upload-create-response", bodyOverride: body)
        ])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))

        do {
            _ = try await api.createRecordingUpload(
                expectedSize: 44,
                expectedSha256: String(repeating: "a", count: 64),
                durationMs: 1_200,
                idempotencyKey: "ios-upload-oversized-part"
            )
            XCTFail("An unbounded part size must be rejected before arithmetic or upload.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .invalidResponse)
        }

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.count, 1)
    }

    func testRecordingUploadCreateRejectsExcessivePartCount() async throws {
        let expectedSize = Int64(536_870_912)
        var body = try fixtureBody("recording-upload-create-response")
        body["expected_size"] = Int(expectedSize)
        body["part_size"] = 524_287
        body["expected_parts"] = 1_025
        let transport = StubGhifTransport(responses: [
            try fixtureResponse("recording-upload-create-response", bodyOverride: body)
        ])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))

        do {
            _ = try await api.createRecordingUpload(
                expectedSize: expectedSize,
                expectedSha256: String(repeating: "a", count: 64),
                durationMs: 1_200,
                idempotencyKey: "ios-upload-excessive-parts"
            )
            XCTFail("An excessive part count must be rejected before any part requests.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIError, .invalidResponse)
        }

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.count, 1)
    }

    func testRecordingPartUploadUsesBinaryBodyAndChecksumHeader() async throws {
        let transport = StubGhifTransport(
            responses: [try fixtureResponse("recording-upload-part-response")]
        )
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))
        let sessionID = UUID(uuidString: "00000000-0000-4000-8000-000000000010")!
        let bytes = Data(repeating: 0x42, count: 44)
        let checksum = String(repeating: "a", count: 64)

        let receipt = try await api.uploadRecordingPart(
            sessionID: sessionID,
            partNumber: 1,
            data: bytes,
            sha256: checksum
        )

        XCTAssertEqual(receipt.partNumber, 1)
        XCTAssertEqual(receipt.size, Int64(bytes.count))
        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests[0].method, .put)
        XCTAssertEqual(requests[0].url.path, "/v1/recordings/uploads/00000000-0000-4000-8000-000000000010/parts/1")
        XCTAssertEqual(requests[0].headers["Content-Type"], "application/octet-stream")
        XCTAssertEqual(requests[0].headers["X-Part-SHA256"], checksum)
        XCTAssertEqual(requests[0].body, bytes)
    }

    func testProcessingResultParsesCompletedTranscriptAndPendingState() async throws {
        let recordingID = UUID(uuidString: "00000000-0000-4000-8000-000000000011")!
        var completedBody = try fixtureBody("recording-processing-result-completed-response")
        completedBody["recording_id"] = recordingID.uuidString.lowercased()
        var pendingBody = try fixtureBody("recording-processing-result-pending-response")
        pendingBody["recording_id"] = recordingID.uuidString.lowercased()
        let transport = StubGhifTransport(responses: [
            try fixtureResponse("recording-processing-result-completed-response", bodyOverride: completedBody),
            try fixtureResponse("recording-processing-result-pending-response", bodyOverride: pendingBody)
        ])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))
        let completed = try await api.getRecordingProcessingResult(recordingID: recordingID)
        XCTAssertEqual(completed.state, "completed")
        XCTAssertEqual(completed.result?.language, "en")
        XCTAssertFalse(completed.result?.text.isEmpty ?? true)

        let pending = try await api.getRecordingProcessingResult(recordingID: recordingID)
        XCTAssertEqual(pending.state, "pending")
        XCTAssertNil(pending.result)
    }


    func testUploadSessionRejectsOutOfRangeStoredPartNumber() async throws {
        var snapshotBody = try fixtureBody("recording-upload-session-response")
        snapshotBody["parts"] = [[
            "part_number": 2,
            "size": 44,
            "sha256": String(repeating: "a", count: 64),
            "status": "stored"
        ]]
        let transport = StubGhifTransport(responses: [
            try fixtureResponse("recording-upload-session-response", bodyOverride: snapshotBody)
        ])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))
        let sessionID = UUID(uuidString: "00000000-0000-4000-8000-000000000021")!

        do {
            _ = try await api.getRecordingUpload(sessionID: sessionID)
            XCTFail("Stored part numbers outside the declared upload range must be rejected.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIModelError, .invalidUploadMetadata)
        }
    }

    func testUploadRetryAfterInterruptedFinalizeResumesFromStoredServerParts() async throws {
        var wav = Data(repeating: 0x42, count: 44)
        wav.replaceSubrange(0..<4, with: Data("RIFF".utf8))
        wav.replaceSubrange(8..<12, with: Data("WAVE".utf8))
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".wav")
        try wav.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let fileHash = try GhifMobileAPIClient.sha256(of: fileURL)

        var createBody = try fixtureBody("recording-upload-create-response")
        createBody["expected_sha256"] = fileHash

        var snapshotBody = try fixtureBody("recording-upload-session-response")
        var session = try XCTUnwrap(snapshotBody["session"] as? [String: Any])
        session["expected_sha256"] = fileHash
        snapshotBody["session"] = session
        var storedSnapshot = snapshotBody
        storedSnapshot["parts"] = [[
            "part_number": 1,
            "size": 44,
            "sha256": fileHash,
            "status": "stored"
        ]]
        var emptySnapshot = snapshotBody
        emptySnapshot["parts"] = []

        var partBody = try fixtureBody("recording-upload-part-response")
        partBody["sha256"] = fileHash
        var finalizedBody = try fixtureBody("recording-upload-finalize-response")
        finalizedBody["sha256"] = fileHash

        let responses = [
            try fixtureResponse("recording-upload-create-response", bodyOverride: createBody),
            try fixtureResponse("recording-upload-session-response", bodyOverride: emptySnapshot),
            try fixtureResponse("recording-upload-part-response", bodyOverride: partBody),
            try fixtureResponse("recording-upload-finalize-response", bodyOverride: ["error": "temporary_unavailable"], statusOverride: 503),
            try fixtureResponse("recording-upload-create-response", bodyOverride: createBody),
            try fixtureResponse("recording-upload-session-response", bodyOverride: storedSnapshot),
            try fixtureResponse("recording-upload-finalize-response", bodyOverride: finalizedBody)
        ]
        let transport = StubGhifTransport(responses: responses)
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))
        let key = "ios-resume-fixture-001"

        do {
            _ = try await api.uploadRecording(at: fileURL, durationMs: 1_000, idempotencyKey: key)
            XCTFail("The simulated finalize interruption should be surfaced.")
        } catch GhifMobileAPIError.httpFailure(let status, _) {
            XCTAssertEqual(status, 503)
        }

        let resumed = try await api.uploadRecording(at: fileURL, durationMs: 1_000, idempotencyKey: key)
        XCTAssertEqual(resumed.id.uuidString.lowercased(), createBody["recording_id"] as? String)

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.filter { $0.method == .put }.count, 1)
        XCTAssertEqual(requests.filter { $0.headers["Idempotency-Key"] == key }.count, 2)
        XCTAssertEqual(requests.count, 7)
    }

    func testSendTelemetryBatchUsesAuthenticatedContractAndValidatesReceipt() async throws {
        let eventID = UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001")!
        let event = try GhifTelemetryEvent(
            eventID: eventID,
            sequence: 1,
            eventType: .appOpened,
            occurredAt: fixedNow,
            appVersion: "1.2.3",
            properties: ["launch_source": "launcher"]
        )
        let batch = try GhifTelemetryBatch(events: [event])
        let receipt = TelemetryReceiptFixture(
            acceptedCount: 1,
            duplicateCount: 0,
            events: [TelemetryReceiptEventFixture(eventID: eventID, disposition: "accepted")]
        )
        let transport = StubGhifTransport(responses: [try response(200, receipt)])
        let store = MemoryGhifCredentialStore(try credentials())
        let api = try client(transport: transport, store: store)

        let result = try await api.sendTelemetryBatch(batch, shouldSend: { true })
        XCTAssertEqual(result.acceptedCount, 1)
        XCTAssertEqual(result.duplicateCount, 0)

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].method, .post)
        XCTAssertEqual(requests[0].url.path, "/v1/telemetry/events")
        XCTAssertEqual(requests[0].headers["Authorization"], "Bearer access-token-old")
        let body = try XCTUnwrap(requests[0].body)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(object["schema_version"] as? Int, 1)
        XCTAssertNil(object["user_id"])
        XCTAssertNil(object["device_id"])
        XCTAssertNil(object["account_id"])
    }

    func testSendTelemetryBatchDoesNotReturnReceiptAfterConsentRevocation() async throws {
        let eventID = UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001")!
        let event = try GhifTelemetryEvent(
            eventID: eventID,
            sequence: 1,
            eventType: .appOpened,
            occurredAt: fixedNow,
            appVersion: "1.2.3",
            properties: ["launch_source": "launcher"]
        )
        let batch = try GhifTelemetryBatch(events: [event])
        let receipt = TelemetryReceiptFixture(
            acceptedCount: 1,
            duplicateCount: 0,
            events: [TelemetryReceiptEventFixture(eventID: eventID, disposition: "accepted")]
        )
        let transport = StubGhifTransport(responses: [try response(200, receipt)])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))
        let consent = ConsentProbe()

        do {
            _ = try await api.sendTelemetryBatch(batch, shouldSend: { consent.allowsSend() })
            XCTFail("A response received after consent revocation must not return an acknowledgement receipt.")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        let requests = await transport.recordedRequests()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(consent.checkCount, 3)
    }

    func testSendTelemetryBatchRejectsReceiptForDifferentEvent() async throws {
        let eventID = UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001")!
        let otherID = UUID(uuidString: "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1002")!
        let event = try GhifTelemetryEvent(
            eventID: eventID,
            sequence: 1,
            eventType: .appOpened,
            occurredAt: fixedNow,
            appVersion: "1.2.3",
            properties: ["launch_source": "launcher"]
        )
        let batch = try GhifTelemetryBatch(events: [event])
        let receipt = TelemetryReceiptFixture(
            acceptedCount: 1,
            duplicateCount: 0,
            events: [TelemetryReceiptEventFixture(eventID: otherID, disposition: "accepted")]
        )
        let transport = StubGhifTransport(responses: [try response(200, receipt)])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))

        do {
            _ = try await api.sendTelemetryBatch(batch, shouldSend: { true })
            XCTFail("A receipt must acknowledge exactly the submitted event IDs.")
        } catch {
            XCTAssertEqual(error as? GhifMobileAPIModelError, .invalidTelemetryReceipt)
        }
    }


    func testTelemetrySyncAcknowledgesOnlyAfterExactServerReceipt() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GhifTelemetrySyncTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let queue = try GhifTelemetryQueue(
            storageURL: directory.appendingPathComponent("queue.json"),
            enabled: true
        )
        try await queue.bindAccount("account-a")
        let event = try await queue.enqueue(
            eventType: .appOpened,
            appVersion: "1.2.3",
            properties: ["launch_source": "launcher"]
        )
        let queuedEvent = try XCTUnwrap(event)
        let receipt = TelemetryReceiptFixture(
            acceptedCount: 1,
            duplicateCount: 0,
            events: [TelemetryReceiptEventFixture(eventID: queuedEvent.eventID, disposition: "accepted")]
        )
        let transport = StubGhifTransport(responses: [try response(200, receipt)])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))
        let coordinator = GhifTelemetrySyncCoordinator(
            queue: queue,
            apiClient: api,
            accountBinding: "account-a"
        )

        let outcome = try await coordinator.flushOneBatch(shouldSend: { true })
        XCTAssertEqual(outcome, .acknowledged(accepted: 1, duplicates: 0))
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 0)
    }

    func testTelemetrySyncRetainsEventsAndSchedulesRetryAfterRateLimit() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GhifTelemetryRateLimitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let queue = try GhifTelemetryQueue(
            storageURL: directory.appendingPathComponent("queue.json"),
            enabled: true
        )
        try await queue.bindAccount("account-a")
        _ = try await queue.enqueue(
            eventType: .appOpened,
            appVersion: "1.2.3",
            properties: ["launch_source": "launcher"]
        )
        let transport = StubGhifTransport(responses: [
            GhifHTTPResponse(statusCode: 429, headers: ["Retry-After": "30"])
        ])
        let api = try client(transport: transport, store: MemoryGhifCredentialStore(try credentials()))
        let coordinator = GhifTelemetrySyncCoordinator(
            queue: queue,
            apiClient: api,
            accountBinding: "account-a"
        )

        do {
            _ = try await coordinator.flushOneBatch(shouldSend: { true })
            XCTFail("Rate-limited events must remain queued.")
        } catch {
            guard let apiError = error as? GhifMobileAPIError,
                  case .rateLimited(let retryAfter) = apiError else {
                return XCTFail("Expected rate-limit error, got \(error)")
            }
            XCTAssertEqual(retryAfter, 30)
        }
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 1)
        XCTAssertNotNil(snapshot.nextAttemptAt)
    }

}

private struct ChallengeFixture: Encodable {
    let challengeID: UUID
    let expiresAt: Date
    enum CodingKeys: String, CodingKey {
        case challengeID = "challenge_id"
        case expiresAt = "expires_at"
    }
}

private struct SessionFixture: Encodable {
    let sessionID: UUID
    let deviceID: UUID?
    let expiresAt: Date
    let active: Bool
    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case deviceID = "device_id"
        case expiresAt = "expires_at"
        case active
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sessionID, forKey: .sessionID)
        if let deviceID {
            try container.encode(deviceID, forKey: .deviceID)
        } else {
            try container.encodeNil(forKey: .deviceID)
        }
        try container.encode(expiresAt, forKey: .expiresAt)
        try container.encode(active, forKey: .active)
    }
}

private struct DeviceFixture: Encodable {
    let id: UUID
    let clientDeviceID: String
    let displayName: String
    let platform: String
    let createdAt: Date
    let lastSeenAt: Date
    let revokedAt: Date?
    enum CodingKeys: String, CodingKey {
        case id
        case clientDeviceID = "client_device_id"
        case displayName = "display_name"
        case platform
        case createdAt = "created_at"
        case lastSeenAt = "last_seen_at"
        case revokedAt = "revoked_at"
    }
}

private struct DeviceListFixture: Encodable {
    let devices: [DeviceFixture]

}

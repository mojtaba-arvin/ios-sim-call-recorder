import Foundation
import XCTest
@testable import GhifMobileClient

private final class ConsentPermitSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var remainingAllowedChecks: Int

    init(allowing allowedChecks: Int) {
        remainingAllowedChecks = allowedChecks
    }

    func next() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard remainingAllowedChecks > 0 else { return false }
        remainingAllowedChecks -= 1
        return true
    }
}

final class GhifTelemetryQueueTests: XCTestCase {
    private func temporaryStore() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GhifTelemetryQueueTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("queue.json")
    }

    private func enqueueAppOpen(
        _ queue: GhifTelemetryQueue,
        at date: Date = Date(),
        source: String = "launcher"
    ) async throws -> GhifTelemetryEvent? {
        try await queue.enqueue(
            eventType: .appOpened,
            appVersion: "1.2.3",
            properties: ["launch_source": source],
            occurredAt: date
        )
    }

    func testDisabledByDefaultDoesNotBindOrPersistEvents() async throws {
        let url = try temporaryStore()
        let queue = try GhifTelemetryQueue(storageURL: url)
        try await queue.bindAccount("account-a")
        let event = try await enqueueAppOpen(queue)
        XCTAssertNil(event)
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testAccountSwitchRequiresExplicitDiscardAndNeverReattributesEvents() async throws {
        let queue = try GhifTelemetryQueue(storageURL: try temporaryStore(), enabled: true)
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue)

        do {
            try await queue.bindAccount("account-b")
            XCTFail("An account switch must not silently reattribute queued events.")
        } catch {
            XCTAssertEqual(error as? GhifTelemetryQueueError, .accountMismatch)
        }

        do {
            _ = try await queue.nextBatch(for: "account-b")
            XCTFail("A different account must not read the previous account's queue.")
        } catch {
            XCTAssertEqual(error as? GhifTelemetryQueueError, .accountMismatch)
        }

        try await queue.bindAccount("account-b", onMismatch: .discardPreviousAccountEvents)
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 0)
        XCTAssertEqual(snapshot.droppedEventCount, 1)
    }

    func testBatchAcknowledgementAndPayloadOmitAccountIdentifiers() async throws {
        let queue = try GhifTelemetryQueue(storageURL: try temporaryStore(), enabled: true)
        try await queue.bindAccount("opaque-account-a")
        let firstOptional = try await enqueueAppOpen(queue)
        let first = try XCTUnwrap(firstOptional)
        let secondOptional = try await queue.enqueue(
            eventType: .pushPermissionChanged,
            appVersion: "1.2.3",
            properties: ["permission_state": "granted"]
        )
        let second = try XCTUnwrap(secondOptional)

        let batchOptional = try await queue.nextBatch(for: "opaque-account-a")
        let batch = try XCTUnwrap(batchOptional)
        XCTAssertEqual(batch.events.map(\.eventID), [first.eventID, second.eventID])

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = String(decoding: try encoder.encode(batch), as: UTF8.self)
        XCTAssertFalse(payload.contains("opaque-account-a"))
        XCTAssertFalse(payload.contains("user_id"))
        XCTAssertFalse(payload.contains("device_id"))
        XCTAssertFalse(payload.contains("phone_number"))

        try await queue.acknowledge(eventIDs: [first.eventID], for: "opaque-account-a")
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 1)
    }

    func testQueueDropsOldestEventsWhenCountLimitIsReached() async throws {
        let limits = GhifTelemetryQueueLimits(maximumEvents: 2)
        let queue = try GhifTelemetryQueue(
            storageURL: try temporaryStore(),
            enabled: true,
            limits: limits
        )
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue)
        _ = try await enqueueAppOpen(queue, source: "notification")
        _ = try await enqueueAppOpen(queue, source: "deep_link")

        let batchOptional = try await queue.nextBatch(for: "account-a")
        let batch = try XCTUnwrap(batchOptional)
        XCTAssertEqual(batch.events.map(\.sequence), [2, 3])
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.droppedEventCount, 1)
    }

    func testExpiredEventsArePurged() async throws {
        let now = Date()
        let limits = GhifTelemetryQueueLimits(maximumAge: 60)
        let queue = try GhifTelemetryQueue(
            storageURL: try temporaryStore(),
            enabled: true,
            limits: limits
        )
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue, at: now.addingTimeInterval(-30))
        let batch = try await queue.nextBatch(for: "account-a", now: now.addingTimeInterval(31))
        XCTAssertNil(batch)
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 0)
        XCTAssertEqual(snapshot.droppedEventCount, 1)
    }

    func testRetryBackoffIsBoundedAndHonorsRetryAfter() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let queue = try GhifTelemetryQueue(
            storageURL: try temporaryStore(),
            enabled: true,
            limits: GhifTelemetryQueueLimits(maximumRetryDelay: 900)
        )
        try await queue.bindAccount("account-a")
        try await queue.scheduleRetry(retryAfter: 3_600, now: now)
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.retryAttempt, 1)
        XCTAssertEqual(snapshot.nextAttemptAt?.timeIntervalSince(now), 900)
        let batch = try await queue.nextBatch(for: "account-a", now: now)
        XCTAssertNil(batch)
    }

    func testSequenceSurvivesProcessRecreation() async throws {
        let url = try temporaryStore()
        let firstQueue = try GhifTelemetryQueue(storageURL: url, enabled: true)
        try await firstQueue.bindAccount("account-a")
        let firstOptional = try await enqueueAppOpen(firstQueue)
        let first = try XCTUnwrap(firstOptional)

        let reopenedQueue = try GhifTelemetryQueue(storageURL: url, enabled: true)
        try await reopenedQueue.bindAccount("account-a")
        let secondOptional = try await enqueueAppOpen(reopenedQueue)
        let second = try XCTUnwrap(secondOptional)
        XCTAssertEqual(first.sequence, 1)
        XCTAssertEqual(second.sequence, 2)
    }


    func testNewBatchesEncodeThePinnedStableV1SchemaVersion() async throws {
        let queue = try GhifTelemetryQueue(storageURL: try temporaryStore(), enabled: true)
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue)

        let batchOptional = try await queue.nextBatch(for: "account-a")
        let batch = try XCTUnwrap(batchOptional)
        XCTAssertEqual(batch.schemaVersion, 1)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(batch)
        let object = try JSONSerialization.jsonObject(with: encoded)
        let payload = try XCTUnwrap(object as? [String: Any])
        XCTAssertEqual(payload["schema_version"] as? Int, 1)
    }

    func testDecodesPublishedGhifTelemetryV1FixtureShape() throws {
        let fixture = """
        {
          "schema_version": 1,
          "events": [{
            "event_id": "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1001",
            "sequence": 1,
            "event_type": "app_opened",
            "occurred_at": "2026-12-12T12:00:00Z",
            "app_version": "1.2.3",
            "platform": "ios",
            "properties": {"launch_source": "launcher"}
          }]
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let batch = try decoder.decode(GhifTelemetryBatch.self, from: Data(fixture.utf8))
        XCTAssertEqual(batch.schemaVersion, 1)
        XCTAssertEqual(batch.events.first?.eventType, .appOpened)
        XCTAssertEqual(batch.events.first?.properties["launch_source"], "launcher")
    }

    func testDecoderRejectsServerOwnedIdentityAndForbiddenProperties() throws {
        let fixture = """
        {
          "schema_version": 1,
          "events": [{
            "event_id": "7d64e8b0-2b44-4c8f-a5e1-4f4a0f2c1040",
            "sequence": 40,
            "event_type": "app_opened",
            "occurred_at": "2026-12-12T12:40:00Z",
            "app_version": "1.2.3",
            "platform": "ios",
            "user_id": "00000000-0000-4000-8000-000000000001",
            "device_id": "00000000-0000-4000-8000-000000000002",
            "properties": {"launch_source": "launcher"}
          }]
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertThrowsError(try decoder.decode(GhifTelemetryBatch.self, from: Data(fixture.utf8)))
    }

    func testBatchEnforcesServerMaximumPayloadSize() async throws {
        let queue = try GhifTelemetryQueue(
            storageURL: try temporaryStore(),
            enabled: true,
            limits: GhifTelemetryQueueLimits(maximumBatchBytes: 1)
        )
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue)
        do {
            _ = try await queue.nextBatch(for: "account-a")
            XCTFail("An event that cannot fit the request limit must not be sent.")
        } catch {
            XCTAssertEqual(error as? GhifTelemetryQueueError, .eventTooLarge)
        }
    }


    func testConfiguredQueueLimitsCannotExceedPublishedContractBounds() {
        let limits = GhifTelemetryQueueLimits(
            maximumEvents: 1_000,
            maximumBytes: 2_000_000,
            maximumAge: 14 * 24 * 60 * 60,
            maximumBatchEvents: 100,
            maximumBatchBytes: 100_000,
            maximumRetryDelay: 3_600
        )
        XCTAssertEqual(limits.maximumEvents, 500)
        XCTAssertEqual(limits.maximumBytes, 1_048_576)
        XCTAssertEqual(limits.maximumAge, 7 * 24 * 60 * 60)
        XCTAssertEqual(limits.maximumBatchEvents, 50)
        XCTAssertEqual(limits.maximumBatchBytes, 65_536)
        XCTAssertEqual(limits.maximumRetryDelay, 15 * 60)
    }

    func testEventRejectsUnknownOrForbiddenProperties() throws {
        XCTAssertThrowsError(try GhifTelemetryEvent(
            sequence: 1,
            eventType: .appOpened,
            appVersion: "1.2.3",
            properties: [
                "launch_source": "launcher",
                "phone_number": "+12025550123"
            ]
        )) { error in
            XCTAssertEqual(error as? GhifTelemetryEventError, .invalidProperties)
        }
    }

    func testRecordingEventsRequireRandomOperationCorrelationID() throws {
        XCTAssertThrowsError(try GhifTelemetryEvent(
            sequence: 1,
            eventType: .recordingStarted,
            appVersion: "1.2.3",
            properties: ["capture_mode": "manual"]
        )) { error in
            XCTAssertEqual(error as? GhifTelemetryEventError, .missingOperationID)
        }

        XCTAssertNoThrow(try GhifTelemetryEvent(
            sequence: 1,
            eventType: .recordingStarted,
            appVersion: "1.2.3",
            properties: ["capture_mode": "manual"],
            operationID: UUID()
        ))
    }


    func testConsentFenceAfterBatchSelectionDoesNotSendOrAcknowledgeTelemetry() async throws {
        let queue = try GhifTelemetryQueue(storageURL: try temporaryStore(), enabled: true)
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue)

        let tokenJSON = """
        {
          "access_token": "access-token-test",
          "refresh_token": "rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr",
          "token_type": "Bearer",
          "expires_at": "2035-01-01T00:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tokenSet = try decoder.decode(GhifTokenSet.self, from: Data(tokenJSON.utf8))
        let transport = CountingTelemetryTransport()
        let api = try GhifMobileAPIClient(
            baseURL: URL(string: "https://api.example.test")!,
            transport: transport,
            credentialStore: FixedTelemetryCredentialStore(
                credentials: GhifStoredCredentials(tokenSet: tokenSet)
            )
        )
        let coordinator = GhifTelemetrySyncCoordinator(
            queue: queue,
            apiClient: api,
            accountBinding: "account-a"
        )

        do {
            _ = try await coordinator.flushOneBatch(shouldSend: { false })
            XCTFail("A revoked consent permit must prevent a batch send.")
        } catch is CancellationError {
            // Expected: the consent fence is checked after batch selection.
        }

        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 0)
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 1)
    }

    func testConsentRevocationAfterTransportResponseDoesNotAcknowledgeTelemetry() async throws {
        let queue = try GhifTelemetryQueue(storageURL: try temporaryStore(), enabled: true)
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue)

        let tokenJSON = """
        {
          "access_token": "access-token-test",
          "refresh_token": "rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr",
          "token_type": "Bearer",
          "expires_at": "2035-01-01T00:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tokenSet = try decoder.decode(GhifTokenSet.self, from: Data(tokenJSON.utf8))
        let transport = CountingTelemetryTransport()
        let api = try GhifMobileAPIClient(
            baseURL: URL(string: "https://api.example.test")!,
            transport: transport,
            credentialStore: FixedTelemetryCredentialStore(
                credentials: GhifStoredCredentials(tokenSet: tokenSet)
            )
        )
        let coordinator = GhifTelemetrySyncCoordinator(
            queue: queue,
            apiClient: api,
            accountBinding: "account-a"
        )
        // The coordinator, API client and transport boundary each observe the
        // permit before send; the fourth check simulates revocation after the
        // transport response but before the local queue acknowledgement.
        let permits = ConsentPermitSequence(allowing: 3)

        do {
            _ = try await coordinator.flushOneBatch(shouldSend: { permits.next() })
            XCTFail("A revoked consent permit must prevent acknowledgement.")
        } catch is CancellationError {
            // Expected: the request was already in flight, but the batch stays unacknowledged.
        }

        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 1)
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 1)
    }

    func testAPIClientChecksConsentAgainAtTheTelemetryTransportBoundary() async throws {
        let event = try GhifTelemetryEvent(
            sequence: 1,
            eventType: .appOpened,
            appVersion: "1.2.3",
            properties: ["launch_source": "launcher"]
        )
        let batch = try GhifTelemetryBatch(events: [event])
        let transport = CountingTelemetryTransport()
        let tokenJSON = """
        {
          "access_token": "access-token-test",
          "refresh_token": "rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr",
          "token_type": "Bearer",
          "expires_at": "2035-01-01T00:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tokenSet = try decoder.decode(GhifTokenSet.self, from: Data(tokenJSON.utf8))
        let api = try GhifMobileAPIClient(
            baseURL: URL(string: "https://api.example.test")!,
            transport: transport,
            credentialStore: FixedTelemetryCredentialStore(
                credentials: GhifStoredCredentials(tokenSet: tokenSet)
            )
        )

        do {
            _ = try await api.sendTelemetryBatch(batch, shouldSend: { false })
            XCTFail("A revoked consent permit must prevent the telemetry HTTP request.")
        } catch is CancellationError {
            // Expected: no telemetry request may start after the consent fence closes.
        }

        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 0)
    }

    func testAPIClientRechecksConsentAfterActorHopBeforeTransportSend() async throws {
        let event = try GhifTelemetryEvent(
            sequence: 1,
            eventType: .appOpened,
            appVersion: "1.2.3",
            properties: ["launch_source": "launcher"]
        )
        let batch = try GhifTelemetryBatch(events: [event])
        let transport = CountingTelemetryTransport()
        let tokenJSON = """
        {
          "access_token": "access-token-test",
          "refresh_token": "rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr",
          "token_type": "Bearer",
          "expires_at": "2035-01-01T00:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tokenSet = try decoder.decode(GhifTokenSet.self, from: Data(tokenJSON.utf8))
        let api = try GhifMobileAPIClient(
            baseURL: URL(string: "https://api.example.test")!,
            transport: transport,
            credentialStore: FixedTelemetryCredentialStore(
                credentials: GhifStoredCredentials(tokenSet: tokenSet)
            )
        )
        let permits = ConsentPermitSequence([true, false])

        do {
            _ = try await api.sendTelemetryBatch(batch, shouldSend: { permits.next() })
            XCTFail("The API actor must recheck consent immediately before transport send.")
        } catch is CancellationError {
            // Expected: the initial permit is invalidated before transport starts.
        }

        let requestCount = await transport.requestCount()
        XCTAssertEqual(permits.callCount, 2)
        XCTAssertEqual(requestCount, 0)
    }

    func testPreCancelledFlushDoesNotSendOrAcknowledgeTelemetry() async throws {
        let queue = try GhifTelemetryQueue(storageURL: try temporaryStore(), enabled: true)
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue)

        let tokenJSON = """
        {
          "access_token": "access-token-test",
          "refresh_token": "rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr",
          "token_type": "Bearer",
          "expires_at": "2035-01-01T00:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tokenSet = try decoder.decode(
            GhifTokenSet.self,
            from: Data(tokenJSON.utf8)
        )
        let credentials = GhifStoredCredentials(tokenSet: tokenSet)
        let transport = CountingTelemetryTransport()
        let api = try GhifMobileAPIClient(
            baseURL: URL(string: "https://api.example.test")!,
            transport: transport,
            credentialStore: FixedTelemetryCredentialStore(credentials: credentials)
        )
        let coordinator = GhifTelemetrySyncCoordinator(
            queue: queue,
            apiClient: api,
            accountBinding: "account-a"
        )

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await coordinator.flushOneBatch(shouldSend: { true })
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled telemetry flush must not start a network request.")
        } catch is CancellationError {
            // Expected: cancellation is checked before and after queue selection.
        }

        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 0)
        let snapshot = await queue.snapshot()
        XCTAssertEqual(snapshot.pendingEventCount, 1)
    }
}

private final class ConsentPermitSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Bool]
    private var calls = 0

    init(_ values: [Bool]) {
        self.values = values
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func next() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        calls += 1
        guard !values.isEmpty else { return false }
        return values.removeFirst()
    }
}

private struct FixedTelemetryCredentialStore: GhifCredentialStore {
    let credentials: GhifStoredCredentials
    func load() throws -> GhifStoredCredentials? { credentials }
    func save(_ credentials: GhifStoredCredentials) throws {}
    func clear() throws {}
}

private actor CountingTelemetryTransport: GhifHTTPTransport {
    private var requests = 0

    func send(_ request: GhifHTTPRequest) async throws -> GhifHTTPResponse {
        requests += 1
        return GhifHTTPResponse(statusCode: 500)
    }

    func requestCount() -> Int { requests }
}

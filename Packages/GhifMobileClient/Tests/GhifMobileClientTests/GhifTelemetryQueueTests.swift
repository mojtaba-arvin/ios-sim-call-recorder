import Foundation
import XCTest
@testable import GhifMobileClient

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
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let limits = GhifTelemetryQueueLimits(maximumAge: 60)
        let queue = try GhifTelemetryQueue(
            storageURL: try temporaryStore(),
            enabled: true,
            limits: limits
        )
        try await queue.bindAccount("account-a")
        _ = try await enqueueAppOpen(queue, at: now.addingTimeInterval(-61))
        let batch = try await queue.nextBatch(for: "account-a", now: now)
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
}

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
        XCTAssertNil(try await enqueueAppOpen(queue))
        XCTAssertEqual(await queue.snapshot().pendingEventCount, 0)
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
        XCTAssertEqual(await queue.snapshot().pendingEventCount, 0)
        XCTAssertEqual(await queue.snapshot().droppedEventCount, 1)
    }

    func testBatchAcknowledgementAndPayloadOmitAccountIdentifiers() async throws {
        let queue = try GhifTelemetryQueue(storageURL: try temporaryStore(), enabled: true)
        try await queue.bindAccount("opaque-account-a")
        let first = try XCTUnwrap(try await enqueueAppOpen(queue))
        let second = try XCTUnwrap(try await queue.enqueue(
            eventType: .pushPermissionChanged,
            appVersion: "1.2.3",
            properties: ["permission_state": "granted"]
        ))

        let batch = try XCTUnwrap(try await queue.nextBatch(for: "opaque-account-a"))
        XCTAssertEqual(batch.events.map(\.eventID), [first.eventID, second.eventID])

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = String(decoding: try encoder.encode(batch), as: UTF8.self)
        XCTAssertFalse(payload.contains("opaque-account-a"))
        XCTAssertFalse(payload.contains("user_id"))
        XCTAssertFalse(payload.contains("device_id"))
        XCTAssertFalse(payload.contains("phone_number"))

        try await queue.acknowledge(eventIDs: [first.eventID], for: "opaque-account-a")
        XCTAssertEqual(await queue.snapshot().pendingEventCount, 1)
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

        let batch = try XCTUnwrap(try await queue.nextBatch(for: "account-a"))
        XCTAssertEqual(batch.events.map(\.sequence), [2, 3])
        XCTAssertEqual(await queue.snapshot().droppedEventCount, 1)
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
        XCTAssertNil(try await queue.nextBatch(for: "account-a", now: now))
        XCTAssertEqual(await queue.snapshot().pendingEventCount, 0)
        XCTAssertEqual(await queue.snapshot().droppedEventCount, 1)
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
        XCTAssertNil(try await queue.nextBatch(for: "account-a", now: now))
    }

    func testSequenceSurvivesProcessRecreation() async throws {
        let url = try temporaryStore()
        let firstQueue = try GhifTelemetryQueue(storageURL: url, enabled: true)
        try await firstQueue.bindAccount("account-a")
        let first = try XCTUnwrap(try await enqueueAppOpen(firstQueue))

        let reopenedQueue = try GhifTelemetryQueue(storageURL: url, enabled: true)
        try await reopenedQueue.bindAccount("account-a")
        let second = try XCTUnwrap(try await enqueueAppOpen(reopenedQueue))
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

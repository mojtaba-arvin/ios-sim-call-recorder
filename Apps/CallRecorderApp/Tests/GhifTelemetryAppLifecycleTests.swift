import XCTest
@testable import CallRecorder
@testable import GhifMobileClient

final class GhifTelemetryAppLifecycleTests: XCTestCase {
    func testStandaloneBuildNeverStartsTelemetry() {
        XCTAssertFalse(GhifTelemetryAppLifecyclePolicy.shouldFlush(
            isGhifBuild: false,
            optedIn: true,
            sceneIsActive: true,
            hasAuthenticatedSession: true
        ))
    }

    func testTelemetryRequiresExplicitOptIn() {
        XCTAssertFalse(GhifTelemetryAppLifecyclePolicy.shouldFlush(
            isGhifBuild: true,
            optedIn: false,
            sceneIsActive: true,
            hasAuthenticatedSession: true
        ))
    }

    func testTelemetryOnlyFlushesWhileSceneIsActive() {
        XCTAssertFalse(GhifTelemetryAppLifecyclePolicy.shouldFlush(
            isGhifBuild: true,
            optedIn: true,
            sceneIsActive: false,
            hasAuthenticatedSession: true
        ))
    }

    func testTelemetryRequiresAuthenticatedSession() {
        XCTAssertFalse(GhifTelemetryAppLifecyclePolicy.shouldFlush(
            isGhifBuild: true,
            optedIn: true,
            sceneIsActive: true,
            hasAuthenticatedSession: false
        ))
    }

    func testGhifForegroundWithExplicitOptInAndSessionCanFlush() {
        XCTAssertTrue(GhifTelemetryAppLifecyclePolicy.shouldFlush(
            isGhifBuild: true,
            optedIn: true,
            sceneIsActive: true,
            hasAuthenticatedSession: true
        ))
    }

    func testConsentGateRestoresPreviouslyPersistedExplicitOptIn() {
        let gate = GhifTelemetryConsentGate(enabled: true)
        let generation = gate.currentGeneration()
        XCTAssertTrue(gate.isCurrentAndEnabled(generation))
    }

    func testConsentGateDefaultsToDisabled() {
        let gate = GhifTelemetryConsentGate()
        let generation = gate.currentGeneration()
        XCTAssertFalse(gate.isCurrentAndEnabled(generation))
    }

    @MainActor
    func testConsentGateInvalidatesAStalePreSendPermit() {
        let gate = GhifTelemetryConsentGate()
        let oldOptIn = gate.beginTransition(disabling: {})
        XCTAssertTrue(gate.completeEnable(oldOptIn, enabling: {}))

        let shouldSend: @Sendable () -> Bool = {
            gate.isCurrentAndEnabled(oldOptIn)
        }
        XCTAssertTrue(shouldSend())

        let newerOptOut = gate.beginTransition(disabling: {})
        XCTAssertFalse(shouldSend())
        XCTAssertFalse(gate.completeEnable(oldOptIn, enabling: {}))
        XCTAssertTrue(gate.isCurrent(newerOptOut))
        XCTAssertFalse(gate.isCurrentAndEnabled(newerOptOut))
    }

    @MainActor
    func testNewerOptOutInvalidatesAnOlderPendingOptIn() async throws {
        let defaults = UserDefaults.standard
        let key = GhifTelemetryAppServices.optInKey
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        let olderOptIn = GhifTelemetryAppServices.beginConsentTransition(true)
        let newerOptOut = GhifTelemetryAppServices.beginConsentTransition(false)

        XCTAssertFalse(GhifTelemetryAppServices.isCurrentConsentTransition(olderOptIn))
        XCTAssertTrue(GhifTelemetryAppServices.isCurrentConsentTransition(newerOptOut))
        let staleOptInApplied = try await GhifTelemetryAppServices.completeConsentTransition(
            true,
            generation: olderOptIn
        )
        XCTAssertFalse(staleOptInApplied)
        XCTAssertFalse(defaults.bool(forKey: key))
    }

    @MainActor
    func testPendingEventsArePurgedBeforeRenewedConsent() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("GhifTelemetryConsentBoundary-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let storageURL = root.appendingPathComponent("queue.json")
        let queue = try GhifTelemetryQueue(storageURL: storageURL, enabled: true)
        try await queue.bindAccount("account-a")
        _ = try await queue.enqueue(
            eventType: .appOpened,
            appVersion: "1.2.3",
            properties: ["launch_source": "launcher"]
        )
        let before = await queue.snapshot()
        XCTAssertEqual(before.pendingEventCount, 1)

        try await GhifTelemetryAppServices.purgePendingEventsBeforeOptIn(queue: queue)

        let after = await queue.snapshot()
        XCTAssertEqual(after.pendingEventCount, 0)
        do {
            _ = try await queue.nextBatch(for: "account-a")
            XCTFail("The previous account binding must be removed at the consent boundary.")
        } catch GhifTelemetryQueueError.accountNotBound {
            // Expected: no pre-consent event can be flushed after re-enabling.
        }
    }
    #if os(iOS)
    func testTelemetryQueueStorageIsProtectedAndExcludedFromBackup() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("GhifTelemetryProtection-\(UUID().uuidString)", isDirectory: true)
        let storageURL = root.appendingPathComponent("GhifTelemetry", isDirectory: true)
            .appendingPathComponent("queue.json")
        let queue = try GhifTelemetryQueue(storageURL: storageURL, enabled: true)
        try await queue.bindAccount("account-a")
        _ = try await queue.enqueue(
            eventType: .appOpened,
            appVersion: "1.2.3",
            properties: ["launch_source": "other"]
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: storageURL.path))
        let fileValues = try storageURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(fileValues.isExcludedFromBackup, true)

        let directory = storageURL.deletingLastPathComponent()
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.path))
        let directoryValues = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(directoryValues.isExcludedFromBackup, true)

        #if !targetEnvironment(simulator)
        // The Simulator filesystem does not expose iOS Data Protection metadata.
        // Keep the strict protection-key assertions for physical iOS devices.
        let fileAttributes = try FileManager.default.attributesOfItem(atPath: storageURL.path)
        XCTAssertEqual(fileAttributes[.protectionKey] as? FileProtectionType, .complete)
        let directoryAttributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        XCTAssertEqual(directoryAttributes[.protectionKey] as? FileProtectionType, .complete)
        #endif
    }
    #endif

}

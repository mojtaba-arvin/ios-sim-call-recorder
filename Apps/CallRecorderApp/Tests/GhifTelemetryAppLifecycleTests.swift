import XCTest
@testable import CallRecorder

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
}

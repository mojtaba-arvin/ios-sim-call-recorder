import Foundation
import XCTest
@testable import CallRecorder

final class GhifPendingUploadQueueBindingTests: XCTestCase {
    private func isolatedDefaults() -> UserDefaults {
        let suite = "GhifPendingUploadQueueBindingTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testPendingQueueCannotBeLoadedByDifferentAuthenticatedSession() {
        let defaults = isolatedDefaults()
        let previous = UUID()
        let next = UUID()
        GhifPendingUploadQueueBinding.bind(sessionID: previous, defaults: defaults)
        XCTAssertTrue(GhifPendingUploadQueueBinding.matches(sessionID: previous, defaults: defaults))
        XCTAssertFalse(GhifPendingUploadQueueBinding.matches(sessionID: next, defaults: defaults))
    }

    func testCleanupFailureStillClearsSessionBindingBeforeFileRemoval() {
        let defaults = isolatedDefaults()
        let previous = UUID()
        let next = UUID()
        GhifPendingUploadQueueBinding.bind(sessionID: previous, defaults: defaults)
        var bindingWasClearedBeforeRemoval = false

        GhifPendingUploadQueueBinding.clear(defaults: defaults) {
            bindingWasClearedBeforeRemoval = defaults.string(
                forKey: GhifPendingUploadQueueBinding.sessionKey
            ) == nil
            throw CocoaError(.fileWriteUnknown)
        }

        XCTAssertTrue(bindingWasClearedBeforeRemoval)
        XCTAssertNil(defaults.string(forKey: GhifPendingUploadQueueBinding.sessionKey))
        XCTAssertFalse(GhifPendingUploadQueueBinding.matches(sessionID: next, defaults: defaults))
    }

    func testIdempotencyKeyNamesAreSessionScoped() {
        let first = UUID()
        let second = UUID()
        XCTAssertNotEqual(
            GhifPendingUploadQueueBinding.idempotencyKeyName(sourceHash: "same-hash", sessionID: first),
            GhifPendingUploadQueueBinding.idempotencyKeyName(sourceHash: "same-hash", sessionID: second)
        )
    }
}

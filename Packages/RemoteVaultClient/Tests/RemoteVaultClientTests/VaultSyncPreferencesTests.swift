import XCTest
@testable import RemoteVaultClient

final class VaultSyncPreferencesTests: XCTestCase {
    func testMissingPreferenceDefaultsToDisabled() {
        let suite = "VaultSyncPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = VaultSyncPreferences(defaults: defaults)
        XCTAssertFalse(preferences.isEnabled)
    }

    func testOptInCanBeEnabledAndDisabled() {
        let suite = "VaultSyncPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = VaultSyncPreferences(defaults: defaults)
        preferences.setEnabled(true)
        XCTAssertTrue(preferences.isEnabled)
        preferences.setEnabled(false)
        XCTAssertFalse(preferences.isEnabled)
    }
}

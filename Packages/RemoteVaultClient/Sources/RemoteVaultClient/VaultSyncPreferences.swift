import Foundation

/// Explicit, persistent opt-in. Missing preference is always treated as disabled.
public final class VaultSyncPreferences: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "remoteVault.syncEnabled") {
        self.defaults = defaults
        self.key = key
    }

    public var isEnabled: Bool {
        defaults.bool(forKey: key)
    }

    public func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: key)
    }
}

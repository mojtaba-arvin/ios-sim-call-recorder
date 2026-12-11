import Foundation
import RemoteVaultClient

/// Product-specific names are read from generated Info.plist settings. The
/// provider-neutral Remote Vault package remains unaware of Ghif or app brands.
enum RemoteVaultAppServices {
    static let backgroundSessionIdentifier = configuredValue(
        key: "REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER",
        standaloneFallback: "com.mojtabaarvin.callrecorder.remote-vault.uploads"
    )

    static let backgroundUploader = BackgroundURLSessionUploader(
        identifier: backgroundSessionIdentifier
    )

    static let credentialStore = KeychainVaultCredentialStore(
        service: configuredValue(
            key: "REMOTE_VAULT_KEYCHAIN_SERVICE",
            standaloneFallback: "com.mojtabaarvin.callrecorder.remote-vault"
        )
    )

    private static func configuredValue(key: String, standaloneFallback: String) -> String {
        guard AppBrandConfiguration.isGhif else { return standaloneFallback }

        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            fatalError("Ghif build is missing required Info.plist setting: \(key)")
        }
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, !normalized.contains("$(") else {
            fatalError("Ghif build has an unresolved Info.plist setting: \(key)")
        }
        return normalized
    }
}

import Foundation

#if canImport(Security)
import Security
#endif

public protocol GhifInstallationIdentifierStore: Sendable {
    /// Returns the existing random installation UUID or creates it once.
    func loadOrCreate() throws -> String
}

/// Uses a random app-installation UUID. It never reads IMEI, serial numbers,
/// advertising identifiers, phone numbers, or other hardware identity.
public final class KeychainGhifInstallationIdentifierStore: GhifInstallationIdentifierStore, @unchecked Sendable {
    private let service: String
    private let account = "ghif.mobile.installation-id.v1"

    public init(service: String = "com.ghif.mobile.installation") throws {
        guard !service.isEmpty, service.count <= 255 else {
            throw GhifCredentialStoreError.invalidService
        }
        self.service = service
    }

    #if canImport(Security)
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
    }

    public func loadOrCreate() throws -> String {
        var request = query
        request[kSecReturnData as String] = kCFBooleanTrue
        request[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecSuccess {
            guard let data = result as? Data,
                  let value = String(data: data, encoding: .utf8),
                  UUID(uuidString: value) != nil else {
                throw GhifCredentialStoreError.corruptCredentials
            }
            return value
        }
        guard status == errSecItemNotFound else {
            throw GhifCredentialStoreError.keychainFailure(status)
        }

        let identifier = UUID().uuidString.lowercased()
        var insertion = query
        insertion[kSecValueData as String] = Data(identifier.utf8)
        insertion[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let insertStatus = SecItemAdd(insertion as CFDictionary, nil)
        if insertStatus == errSecDuplicateItem {
            // Another app process may have won the first-install race.
            return try loadOrCreate()
        }
        guard insertStatus == errSecSuccess else {
            throw GhifCredentialStoreError.keychainFailure(insertStatus)
        }
        return identifier
    }
    #else
    public func loadOrCreate() throws -> String {
        throw GhifCredentialStoreError.keychainUnavailable
    }
    #endif
}

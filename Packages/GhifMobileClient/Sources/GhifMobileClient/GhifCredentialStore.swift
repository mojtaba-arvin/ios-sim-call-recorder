import Foundation

#if canImport(Security)
import Security
import CoreFoundation
#endif

/// Internal credential representation. It is never exposed in telemetry or logs.
struct GhifStoredCredentials: Codable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date

    init(tokenSet: GhifTokenSet) {
        accessToken = tokenSet.accessToken
        refreshToken = tokenSet.refreshToken
        expiresAt = tokenSet.expiresAt
    }

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
    }
}

protocol GhifCredentialStore: Sendable {
    func load() throws -> GhifStoredCredentials?
    func save(_ credentials: GhifStoredCredentials) throws
    func clear() throws
}

enum GhifCredentialStoreError: Error, Equatable {
    case keychainUnavailable
    case invalidService
    case keychainFailure(Int32)
    case corruptCredentials
}

/// Stores session tokens as a non-synchronizable, device-only Keychain item.
final class KeychainGhifCredentialStore: GhifCredentialStore, @unchecked Sendable {
    private let service: String
    private let account = "ghif.mobile.session.v1"

    init(service: String = "com.ghif.mobile.session") throws {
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

    func load() throws -> GhifStoredCredentials? {
        var request = query
        request[kSecReturnData as String] = kCFBooleanTrue
        request[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw GhifCredentialStoreError.keychainFailure(status)
        }

        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(GhifStoredCredentials.self, from: data)
        } catch {
            throw GhifCredentialStoreError.corruptCredentials
        }
    }

    func save(_ credentials: GhifStoredCredentials) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(credentials)

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw GhifCredentialStoreError.keychainFailure(updateStatus)
        }

        var insertion = query
        insertion[kSecValueData as String] = data
        insertion[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let insertStatus = SecItemAdd(insertion as CFDictionary, nil)
        if insertStatus == errSecDuplicateItem {
            let retryStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            guard retryStatus == errSecSuccess else {
                throw GhifCredentialStoreError.keychainFailure(retryStatus)
            }
            return
        }
        guard insertStatus == errSecSuccess else {
            throw GhifCredentialStoreError.keychainFailure(insertStatus)
        }
    }

    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw GhifCredentialStoreError.keychainFailure(status)
        }
    }
    #else
    func load() throws -> GhifStoredCredentials? {
        throw GhifCredentialStoreError.keychainUnavailable
    }

    func save(_ credentials: GhifStoredCredentials) throws {
        throw GhifCredentialStoreError.keychainUnavailable
    }

    func clear() throws {
        throw GhifCredentialStoreError.keychainUnavailable
    }
    #endif
}

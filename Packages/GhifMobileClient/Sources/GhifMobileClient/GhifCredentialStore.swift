import Foundation

#if canImport(Security)
import Security
#endif

/// Internal credential representation. It is never exposed in telemetry or logs.
public struct GhifStoredCredentials: Codable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: Date

    public init(tokenSet: GhifTokenSet) {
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

public protocol GhifCredentialStore: Sendable {
    func load() throws -> GhifStoredCredentials?
    func save(_ credentials: GhifStoredCredentials) throws
    func clear() throws
}

public enum GhifCredentialStoreError: Error, Equatable {
    case keychainUnavailable
    case invalidService
    case keychainFailure(Int32)
    case corruptCredentials
}

/// Stores session tokens as a non-synchronizable, device-only Keychain item.
public final class KeychainGhifCredentialStore: GhifCredentialStore, @unchecked Sendable {
    private let service: String
    private let account = "ghif.mobile.session.v1"

    public init(service: String = "com.ghif.mobile.session") throws {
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

    public func load() throws -> GhifStoredCredentials? {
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

    public func save(_ credentials: GhifStoredCredentials) throws {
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
        guard insertStatus == errSecSuccess else {
            throw GhifCredentialStoreError.keychainFailure(insertStatus)
        }
    }

    public func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw GhifCredentialStoreError.keychainFailure(status)
        }
    }
    #else
    public func load() throws -> GhifStoredCredentials? {
        throw GhifCredentialStoreError.keychainUnavailable
    }

    public func save(_ credentials: GhifStoredCredentials) throws {
        throw GhifCredentialStoreError.keychainUnavailable
    }

    public func clear() throws {
        throw GhifCredentialStoreError.keychainUnavailable
    }
    #endif
}

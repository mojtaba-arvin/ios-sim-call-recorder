import Foundation

enum GhifClientPlatform: String, Codable, Sendable {
    case unspecified = ""
    case android
    case ios
    case web
    case desktop
    case other
}

struct GhifOtpChallengeRequest: Encodable, Sendable {
    let phone: String
    let region: String?

    init(phone: String, region: String? = nil) throws {
        let trimmedPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowedPhoneCharacters = CharacterSet(charactersIn: "+0123456789 ()-.")
        let plusCount = trimmedPhone.filter { $0 == "+" }.count
        guard (3...32).contains(trimmedPhone.count),
              trimmedPhone.unicodeScalars.allSatisfy({ allowedPhoneCharacters.contains($0) }),
              plusCount <= 1,
              !trimmedPhone.contains("+") || trimmedPhone.first == "+" else {
            throw GhifMobileAPIModelError.invalidPhone
        }
        if let region {
            let normalized = region.uppercased()
            guard normalized.unicodeScalars.count == 2,
                  normalized.unicodeScalars.allSatisfy({ (65...90).contains(Int($0.value)) }) else {
                throw GhifMobileAPIModelError.invalidRegion
            }
        }
        self.phone = trimmedPhone
        self.region = region?.uppercased()
    }

    private enum CodingKeys: String, CodingKey {
        case phone
        case region
    }
}

public struct GhifOtpChallenge: Decodable, Sendable {
    let challengeID: UUID
    let expiresAt: Date

    private enum CodingKeys: String, CodingKey {
        case challengeID = "challenge_id"
        case expiresAt = "expires_at"
    }
}

struct GhifOtpVerifyRequest: Encodable, Sendable {
    public let challengeID: UUID
    let code: String
    let clientDeviceID: String?
    let displayName: String?
    let platform: GhifClientPlatform?

    init(
        challengeID: UUID,
        code: String,
        clientDeviceID: String? = nil,
        displayName: String? = nil,
        platform: GhifClientPlatform? = nil
    ) throws {
        guard code.range(of: #"^[0-9]{6}$"#, options: .regularExpression) != nil else {
            throw GhifMobileAPIModelError.invalidOTP
        }
        if let clientDeviceID, !(1...128).contains(clientDeviceID.count) {
            throw GhifMobileAPIModelError.invalidDeviceIdentifier
        }
        if let displayName, displayName.count > 128 {
            throw GhifMobileAPIModelError.invalidDisplayName
        }
        self.challengeID = challengeID
        self.code = code
        self.clientDeviceID = clientDeviceID
        self.displayName = displayName
        self.platform = platform
    }

    private enum CodingKeys: String, CodingKey {
        case challengeID = "challenge_id"
        case code
        case clientDeviceID = "client_device_id"
        case displayName = "display_name"
        case platform
    }
}

/// Sensitive response type. Do not log, stringify, or send this value to analytics.
struct GhifTokenSet: Decodable, Sendable {
    let accessToken: String
    let refreshToken: String
    let tokenType: String
    public let expiresAt: Date

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case expiresAt = "expires_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try container.decode(String.self, forKey: .accessToken)
        refreshToken = try container.decode(String.self, forKey: .refreshToken)
        tokenType = try container.decode(String.self, forKey: .tokenType)
        expiresAt = try container.decode(Date.self, forKey: .expiresAt)

        guard !accessToken.isEmpty,
              refreshToken.utf8.count >= 32,
              tokenType == "Bearer" else {
            throw GhifMobileAPIModelError.invalidTokenResponse
        }
    }
}

public struct GhifSessionProjection: Decodable, Sendable {
    public let sessionID: UUID
    public let deviceID: UUID?
    public let expiresAt: Date
    public let active: Bool

    private enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case deviceID = "device_id"
        case expiresAt = "expires_at"
        case active
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decode(UUID.self, forKey: .sessionID)
        deviceID = try container.decodeIfPresent(UUID.self, forKey: .deviceID)
        expiresAt = try container.decode(Date.self, forKey: .expiresAt)
        active = try container.decode(Bool.self, forKey: .active)
        guard active else { throw GhifMobileAPIModelError.inactiveSessionResponse }
    }
}

struct GhifDeviceRequest: Encodable, Sendable {
    let clientDeviceID: String
    let displayName: String?
    let platform: GhifClientPlatform?

    init(
        clientDeviceID: String,
        displayName: String? = nil,
        platform: GhifClientPlatform? = nil
    ) throws {
        guard (1...128).contains(clientDeviceID.count) else {
            throw GhifMobileAPIModelError.invalidDeviceIdentifier
        }
        if let displayName, displayName.count > 128 {
            throw GhifMobileAPIModelError.invalidDisplayName
        }
        self.clientDeviceID = clientDeviceID
        self.displayName = displayName
        self.platform = platform
    }

    private enum CodingKeys: String, CodingKey {
        case clientDeviceID = "client_device_id"
        case displayName = "display_name"
        case platform
    }
}

public struct GhifDevice: Decodable, Sendable {
    public let id: UUID
    public let clientDeviceID: String
    public let displayName: String
    public let platform: String
    public let createdAt: Date
    public let lastSeenAt: Date
    public let revokedAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id
        case clientDeviceID = "client_device_id"
        case displayName = "display_name"
        case platform
        case createdAt = "created_at"
        case lastSeenAt = "last_seen_at"
        case revokedAt = "revoked_at"
    }
}

struct GhifDeviceList: Decodable, Sendable {
    public let devices: [GhifDevice]
}

public enum GhifMobileAPIModelError: Error, Equatable {
    case invalidPhone
    case invalidRegion
    case invalidOTP
    case invalidDeviceIdentifier
    case invalidDisplayName
    case invalidTokenResponse
    case inactiveSessionResponse
}

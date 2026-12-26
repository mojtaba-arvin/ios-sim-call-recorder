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
    public let challengeID: UUID
    public let expiresAt: Date

    public init(challengeID: UUID, expiresAt: Date) {
        self.challengeID = challengeID
        self.expiresAt = expiresAt
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case challengeID = "challenge_id"
        case expiresAt = "expires_at"
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.unknownResponseFields
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        challengeID = try container.decode(UUID.self, forKey: .challengeID)
        expiresAt = try container.decode(Date.self, forKey: .expiresAt)
    }
}

struct GhifOtpVerifyRequest: Encodable, Sendable {
    let challengeID: UUID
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
    let expiresAt: Date

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case expiresAt = "expires_at"
    }

    init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.unknownResponseFields
        }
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

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case sessionID = "session_id"
        case deviceID = "device_id"
        case expiresAt = "expires_at"
        case active
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.unknownResponseFields
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decode(UUID.self, forKey: .sessionID)
        // The contract requires this key even when no device is bound.
        deviceID = try container.decode(Optional<UUID>.self, forKey: .deviceID)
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
    let devices: [GhifDevice]
}


struct GhifRecordingUploadRequest: Encodable, Sendable {
    let contentType: String
    let expectedSize: Int64
    let expectedSha256: String
    let durationMs: Int64

    private enum CodingKeys: String, CodingKey {
        case contentType = "content_type"
        case expectedSize = "expected_size"
        case expectedSha256 = "expected_sha256"
        case durationMs = "duration_ms"
    }
}

/// Client-side bounds keep a malformed upload session from allocating an
/// unbounded part buffer or issuing millions of part requests.
enum GhifUploadLimits {
    static let minimumPartSizeBytes = 16
    static let maximumPartSizeBytes = 16 * 1024 * 1024
    static let maximumPartCount = 1_024
}

public struct GhifUploadSession: Decodable, Sendable {
    public let id: UUID
    public let recordingID: UUID
    public let status: String
    public let contentType: String
    public let expectedSize: Int64
    public let expectedSha256: String
    public let partSize: Int
    public let expectedParts: Int
    public let expiresAt: Date
    public let createdAt: Date

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case recordingID = "recording_id"
        case status
        case contentType = "content_type"
        case expectedSize = "expected_size"
        case expectedSha256 = "expected_sha256"
        case partSize = "part_size"
        case expectedParts = "expected_parts"
        case expiresAt = "expires_at"
        case createdAt = "created_at"
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        recordingID = try container.decode(UUID.self, forKey: .recordingID)
        status = try container.decode(String.self, forKey: .status)
        contentType = try container.decode(String.self, forKey: .contentType)
        expectedSize = try container.decode(Int64.self, forKey: .expectedSize)
        expectedSha256 = try container.decode(String.self, forKey: .expectedSha256)
        partSize = try container.decode(Int.self, forKey: .partSize)
        expectedParts = try container.decode(Int.self, forKey: .expectedParts)
        expiresAt = try container.decode(Date.self, forKey: .expiresAt)
        createdAt = try container.decode(Date.self, forKey: .createdAt)

        guard status == "created" || status == "open" || status == "uploading" ||
              status == "finalizing" || status == "completed" || status == "cancelled" ||
              status == "expired" || status == "failed",
              contentType == "audio/wav",
              (Int64(16)...Int64(536_870_912)).contains(expectedSize),
              (GhifUploadLimits.minimumPartSizeBytes...GhifUploadLimits.maximumPartSizeBytes).contains(partSize),
              (1...GhifUploadLimits.maximumPartCount).contains(expectedParts),
              expectedSha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              expiresAt > createdAt else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }

        // Bound partSize before converting to Int64 or adding it to expectedSize.
        let expectedPartCount = Int(
            (expectedSize + Int64(partSize) - 1) / Int64(partSize)
        )
        guard expectedParts == expectedPartCount else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
    }
}

public struct GhifUploadPartReceipt: Decodable, Sendable {
    public let partNumber: Int
    public let size: Int64
    public let sha256: String
    public let status: String

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case partNumber = "part_number"
        case size
        case sha256
        case status
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        partNumber = try container.decode(Int.self, forKey: .partNumber)
        size = try container.decode(Int64.self, forKey: .size)
        sha256 = try container.decode(String.self, forKey: .sha256)
        status = try container.decode(String.self, forKey: .status)
        guard partNumber > 0, size > 0, status == "stored",
              sha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
    }
}

struct GhifUploadSessionSnapshot: Decodable, Sendable {
    let session: GhifUploadSession
    let parts: [GhifUploadPartReceipt]
}

public struct GhifRecording: Decodable, Sendable {
    public let id: UUID
    public let status: String
    public let contentType: String
    public let size: Int64
    public let sha256: String?
    public let durationMs: Int64?
    public let createdAt: Date
    public let uploadedAt: Date?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case status
        case contentType = "content_type"
        case size
        case sha256
        case durationMs = "duration_ms"
        case createdAt = "created_at"
        case uploadedAt = "uploaded_at"
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        status = try container.decode(String.self, forKey: .status)
        contentType = try container.decode(String.self, forKey: .contentType)
        size = try container.decode(Int64.self, forKey: .size)
        sha256 = try container.decodeIfPresent(String.self, forKey: .sha256)
        durationMs = try container.decodeIfPresent(Int64.self, forKey: .durationMs)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        uploadedAt = try container.decodeIfPresent(Date.self, forKey: .uploadedAt)
        guard size >= 16, contentType == "audio/wav",
              sha256 == nil || sha256?.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              durationMs == nil || durationMs! > 0 else {
            throw GhifMobileAPIModelError.invalidUploadMetadata
        }
    }
}

public struct GhifRecordingProcessingStatus: Decodable, Sendable {
    public let recordingID: UUID
    public let state: String
    public let updatedAt: Date?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case recordingID = "recording_id"
        case state
        case updatedAt = "updated_at"
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        recordingID = try container.decode(UUID.self, forKey: .recordingID)
        state = try container.decode(String.self, forKey: .state)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        guard ["not_enqueued", "pending", "completed", "failed", "cancelled"].contains(state) else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
    }
}

public struct GhifTranscriptSpeaker: Decodable, Sendable {
    public let label: String
    public let confidence: Double?
}

public struct GhifTranscriptWord: Decodable, Sendable {
    public let startMs: Int64
    public let endMs: Int64
    public let text: String
    public let confidence: Double?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case startMs = "start_ms"
        case endMs = "end_ms"
        case text
        case confidence
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        startMs = try container.decode(Int64.self, forKey: .startMs)
        endMs = try container.decode(Int64.self, forKey: .endMs)
        text = try container.decode(String.self, forKey: .text)
        confidence = try container.decodeIfPresent(Double.self, forKey: .confidence)
        guard startMs >= 0, endMs > startMs, !text.isEmpty,
              confidence == nil || (0...1).contains(confidence!) else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
    }
}

public struct GhifTranscriptSegment: Decodable, Sendable {
    public let startMs: Int64
    public let endMs: Int64
    public let text: String
    public let confidence: Double?
    public let speakerLabel: String?
    public let words: [GhifTranscriptWord]

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case startMs = "start_ms"
        case endMs = "end_ms"
        case text
        case confidence
        case speakerLabel = "speaker_label"
        case words
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        startMs = try container.decode(Int64.self, forKey: .startMs)
        endMs = try container.decode(Int64.self, forKey: .endMs)
        text = try container.decode(String.self, forKey: .text)
        confidence = try container.decodeIfPresent(Double.self, forKey: .confidence)
        speakerLabel = try container.decodeIfPresent(String.self, forKey: .speakerLabel)
        words = try container.decode([GhifTranscriptWord].self, forKey: .words)
        guard startMs >= 0, endMs > startMs, !text.isEmpty,
              confidence == nil || (0...1).contains(confidence!) else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
    }
}

public struct GhifTranscriptResult: Decodable, Sendable {
    public let language: String
    public let text: String
    public let speakers: [GhifTranscriptSpeaker]
    public let segments: [GhifTranscriptSegment]
    public let totalSegments: Int

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case language
        case text
        case speakers
        case segments
        case totalSegments = "total_segments"
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = try container.decode(String.self, forKey: .language)
        text = try container.decode(String.self, forKey: .text)
        speakers = try container.decode([GhifTranscriptSpeaker].self, forKey: .speakers)
        segments = try container.decode([GhifTranscriptSegment].self, forKey: .segments)
        totalSegments = try container.decode(Int.self, forKey: .totalSegments)
        guard !language.isEmpty, totalSegments == segments.count else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
    }
}

public struct GhifRecordingProcessingResult: Decodable, Sendable {
    public let recordingID: UUID
    public let state: String
    public let errorCode: String?
    public let sha256: String?
    public let result: GhifTranscriptResult?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case recordingID = "recording_id"
        case state
        case errorCode = "error_code"
        case sha256
        case result
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        recordingID = try container.decode(UUID.self, forKey: .recordingID)
        state = try container.decode(String.self, forKey: .state)
        errorCode = try container.decodeIfPresent(String.self, forKey: .errorCode)
        sha256 = try container.decodeIfPresent(String.self, forKey: .sha256)
        result = try container.decodeIfPresent(GhifTranscriptResult.self, forKey: .result)
        guard ["not_enqueued", "pending", "completed", "failed", "cancelled"].contains(state),
              sha256 == nil || sha256?.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              state != "completed" || result != nil else {
            throw GhifMobileAPIModelError.invalidTranscriptResponse
        }
    }
}

public enum GhifMobileAPIModelError: Error, Equatable {
    case invalidPhone
    case invalidRegion
    case invalidOTP
    case invalidDeviceIdentifier
    case invalidDisplayName
    case invalidTokenResponse
    case inactiveSessionResponse
    case unknownResponseFields
    case invalidTelemetryReceipt
    case invalidUploadMetadata
    case uploadSessionExpired
    case invalidTranscriptResponse
    case invalidPushToken
}


private struct GhifAPIDynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}


/// Server acknowledgement for one accepted or exactly replayed telemetry batch.
public struct GhifTelemetryBatchReceipt: Decodable, Sendable {
    public struct EventDisposition: Decodable, Sendable {
        public let eventID: UUID
        public let disposition: String

        private enum CodingKeys: String, CodingKey, CaseIterable {
            case eventID = "event_id"
            case disposition
        }

        public init(from decoder: Decoder) throws {
            let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
            let allowed = Set(CodingKeys.allCases.map(\.rawValue))
            guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
                throw GhifMobileAPIModelError.invalidTelemetryReceipt
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            eventID = try container.decode(UUID.self, forKey: .eventID)
            disposition = try container.decode(String.self, forKey: .disposition)
            guard disposition == "accepted" || disposition == "duplicate" else {
                throw GhifMobileAPIModelError.invalidTelemetryReceipt
            }
        }
    }

    public let acceptedCount: Int
    public let duplicateCount: Int
    public let events: [EventDisposition]

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case acceptedCount = "accepted_count"
        case duplicateCount = "duplicate_count"
        case events
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.invalidTelemetryReceipt
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        acceptedCount = try container.decode(Int.self, forKey: .acceptedCount)
        duplicateCount = try container.decode(Int.self, forKey: .duplicateCount)
        events = try container.decode([EventDisposition].self, forKey: .events)
        let identifiers = events.map(\.eventID)
        let accepted = events.filter { $0.disposition == "accepted" }.count
        let duplicates = events.filter { $0.disposition == "duplicate" }.count
        guard acceptedCount >= 0,
              duplicateCount >= 0,
              acceptedCount == accepted,
              duplicateCount == duplicates,
              identifiers.count == Set(identifiers).count else {
            throw GhifMobileAPIModelError.invalidTelemetryReceipt
        }
    }

    func validate(acknowledges batch: GhifTelemetryBatch) throws {
        let expected = Set(batch.events.map(\.eventID))
        let received = Set(events.map(\.eventID))
        guard events.count == batch.events.count, received == expected else {
            throw GhifMobileAPIModelError.invalidTelemetryReceipt
        }
    }
}


public enum GhifPushTokenProvider: String, Codable, Sendable {
    case apns
    case fcm
}

struct GhifPushTokenRegistrationRequest: Encodable, Sendable {
    let provider: GhifPushTokenProvider
    let platform: GhifClientPlatform
    let token: String

    init(provider: GhifPushTokenProvider, token: String) throws {
        let scalars = token.unicodeScalars
        guard (16...4096).contains(token.utf8.count),
              scalars.allSatisfy({ (0x21...0x7e).contains(Int($0.value)) }) else {
            throw GhifMobileAPIModelError.invalidPushToken
        }
        self.provider = provider
        self.platform = .ios
        self.token = token
    }
}

public struct GhifPushTokenRegistration: Decodable, Sendable {
    public let registrationID: UUID
    public let provider: GhifPushTokenProvider
    public let platform: String
    public let state: String
    public let createdAt: Date
    public let updatedAt: Date

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case registrationID = "registration_id"
        case provider
        case platform
        case state
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.unknownResponseFields
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        registrationID = try container.decode(UUID.self, forKey: .registrationID)
        provider = try container.decode(GhifPushTokenProvider.self, forKey: .provider)
        platform = try container.decode(String.self, forKey: .platform)
        state = try container.decode(String.self, forKey: .state)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        guard platform == "ios", (state == "registered" || state == "revoked"), updatedAt >= createdAt else {
            throw GhifMobileAPIModelError.invalidPushToken
        }
    }
}

struct GhifPushTokenRegistrationList: Decodable {
    let registrations: [GhifPushTokenRegistration]

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case registrations
    }

    init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: GhifAPIDynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        guard dynamic.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else {
            throw GhifMobileAPIModelError.unknownResponseFields
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        registrations = try container.decode([GhifPushTokenRegistration].self, forKey: .registrations)
    }
}

import Foundation

public struct VaultDevice: Codable, Sendable {
    public let deviceID: String
    public let clientDeviceID: String
    public let platform: String
    public let displayName: String?

    enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case clientDeviceID = "client_device_id"
        case platform
        case displayName = "display_name"
    }

    public init(deviceID: String, clientDeviceID: String, platform: String = "ios", displayName: String? = nil) {
        self.deviceID = deviceID
        self.clientDeviceID = clientDeviceID
        self.platform = platform
        self.displayName = displayName
    }
}

public struct VaultRecording: Codable, Sendable {
    public let recordingID: String
    public let state: String
    public let expectedSizeBytes: Int64?
    public let sizeBytes: Int64?
    public let sha256: String?

    enum CodingKeys: String, CodingKey {
        case recordingID = "recording_id"
        case state
        case expectedSizeBytes = "expected_size_bytes"
        case sizeBytes = "size_bytes"
        case sha256
    }
}

public struct VaultUploadSession: Codable, Sendable {
    public let uploadID: String
    public let recordingID: String
    public let state: String
    public let partSizeBytes: Int
    public let partCount: Int
    public let expiresAt: Date
    public let receivedParts: [VaultPartReceipt]

    enum CodingKeys: String, CodingKey {
        case uploadID = "upload_id"
        case recordingID = "recording_id"
        case state
        case partSizeBytes = "part_size_bytes"
        case partCount = "part_count"
        case expiresAt = "expires_at"
        case receivedParts = "received_parts"
    }
}

public struct VaultPartReceipt: Codable, Sendable, Equatable {
    public let partNumber: Int
    public let sizeBytes: Int64
    public let sha256: String

    enum CodingKeys: String, CodingKey {
        case partNumber = "part_number"
        case sizeBytes = "size_bytes"
        case sha256
    }
}

public struct VaultUploadJob: Codable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable {
        case queued, uploading, finalizing, completed, paused, failed
    }

    public let id: UUID
    public let localFileURL: URL
    public let localRecordingID: UUID?
    public let byteCount: Int64
    public let sha256: String
    public let createdAt: Date
    public let recordedAt: Date?
    public let durationMilliseconds: Int64?
    public let contentType: String?
    public var recordingID: String?
    public var uploadID: String?
    public var completedParts: Set<Int>
    public var state: State
    public var lastErrorCode: String?

    public init(
        id: UUID = UUID(),
        localFileURL: URL,
        localRecordingID: UUID? = nil,
        byteCount: Int64,
        sha256: String,
        createdAt: Date = Date(),
        recordedAt: Date? = nil,
        durationMilliseconds: Int64? = nil,
        contentType: String? = nil
    ) {
        self.id = id
        self.localFileURL = localFileURL
        self.localRecordingID = localRecordingID
        self.byteCount = byteCount
        self.sha256 = sha256
        self.createdAt = createdAt
        self.recordedAt = recordedAt
        self.durationMilliseconds = durationMilliseconds
        self.contentType = contentType
        self.completedParts = []
        self.state = .queued
    }
}

public enum RemoteVaultError: Error, Equatable {
    case optInRequired
    case missingCredential
    case invalidResponse
    case httpStatus(Int)
    case transferInProgress
    case jobCancelled
    case invalidLocalFile
    case integrityMismatch
    case unsupportedDraftContract
}

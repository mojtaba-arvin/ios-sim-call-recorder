import Foundation

/// Contract pin: GHif Mobile Telemetry v1.0.0 from GHif source commit
/// 80f78050beb83106b81dbf93b3643e326742db3c (contract blob
/// 6dd91e023518b7799c9d2bc12e7f94a73290188e; event schema blob
/// 5477be0fd50f87e1498964d9ffa493d2994fbd2a). A stable schema does not
/// enable delivery; the app still requires explicit user opt-in. The source pin is
/// mirrored in the package README; deployment qualification remains a separate gate.
public enum GhifTelemetryPlatform: String, Codable, Sendable {
    case ios
    case android
}

public enum GhifTelemetryEventType: String, Codable, Sendable {
    case appOpened = "app_opened"
    case recordingStarted = "recording_started"
    case recordingSaved = "recording_saved"
    case recordingFailed = "recording_failed"
    case pushPermissionChanged = "push_permission_changed"
}

public enum GhifTelemetryEventError: Error, Equatable {
    case invalidSequence
    case invalidEventTime
    case invalidAppVersion
    case invalidProperties
    case missingOperationID
    case unexpectedOperationID
    case unsupportedSchemaVersion
    case invalidBatchSize
    case unknownField(String)
}

/// A deliberately small event envelope. The payload cannot carry account/device
/// identifiers, phone numbers, media references, credentials, or arbitrary fields.
public struct GhifTelemetryEvent: Codable, Equatable, Sendable {
    public let eventID: UUID
    public let sequence: Int64
    public let eventType: GhifTelemetryEventType
    public let occurredAt: Date
    public let appVersion: String
    public let platform: GhifTelemetryPlatform
    public let properties: [String: String]
    public let operationID: UUID?

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case eventID = "event_id"
        case sequence
        case eventType = "event_type"
        case occurredAt = "occurred_at"
        case appVersion = "app_version"
        case platform
        case properties
        case operationID = "operation_id"
    }

    public init(
        eventID: UUID = UUID(),
        sequence: Int64,
        eventType: GhifTelemetryEventType,
        occurredAt: Date = Date(),
        appVersion: String,
        platform: GhifTelemetryPlatform = .ios,
        properties: [String: String],
        operationID: UUID? = nil
    ) throws {
        self.eventID = eventID
        self.sequence = sequence
        self.eventType = eventType
        self.occurredAt = occurredAt
        self.appVersion = appVersion
        self.platform = platform
        self.properties = properties
        self.operationID = operationID
        try validate()
    }

    public func validate() throws {
        guard sequence > 0, sequence <= 9_007_199_254_740_991 else {
            throw GhifTelemetryEventError.invalidSequence
        }
        guard appVersion.range(
            of: #"^[0-9]+\.[0-9]+\.[0-9]+([+-][A-Za-z0-9.-]+)?$"#,
            options: .regularExpression
        ) != nil else {
            throw GhifTelemetryEventError.invalidAppVersion
        }

        let allowed: Set<String>
        let requiredOperationID: Bool
        let acceptedValues: [String: Set<String>]
        switch eventType {
        case .appOpened:
            allowed = ["launch_source"]
            requiredOperationID = false
            acceptedValues = ["launch_source": ["launcher", "notification", "deep_link", "other"]]
        case .recordingStarted:
            allowed = ["capture_mode"]
            requiredOperationID = true
            acceptedValues = ["capture_mode": ["manual", "scheduled", "other"]]
        case .recordingSaved:
            allowed = ["duration_bucket"]
            requiredOperationID = true
            acceptedValues = ["duration_bucket": ["lt_1m", "1_5m", "5_15m", "15_30m", "30_60m", "gt_60m"]]
        case .recordingFailed:
            allowed = ["failure_class"]
            requiredOperationID = true
            acceptedValues = ["failure_class": ["permission_denied", "storage_unavailable", "capture_unavailable", "user_cancelled", "unknown"]]
        case .pushPermissionChanged:
            allowed = ["permission_state"]
            requiredOperationID = false
            acceptedValues = ["permission_state": ["granted", "denied", "provisional", "not_determined"]]
        }

        guard Set(properties.keys) == allowed,
              properties.allSatisfy({ key, value in acceptedValues[key]?.contains(value) == true }) else {
            throw GhifTelemetryEventError.invalidProperties
        }
        if requiredOperationID && operationID == nil {
            throw GhifTelemetryEventError.missingOperationID
        }
        if !requiredOperationID && operationID != nil {
            throw GhifTelemetryEventError.unexpectedOperationID
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        let allowed = Set(CodingKeys.allCases.map(\.rawValue))
        for key in container.allKeys where !allowed.contains(key.stringValue) {
            throw GhifTelemetryEventError.unknownField(key.stringValue)
        }

        eventID = try container.decode(UUID.self, forKey: DynamicCodingKey("event_id"))
        sequence = try container.decode(Int64.self, forKey: DynamicCodingKey("sequence"))
        eventType = try container.decode(GhifTelemetryEventType.self, forKey: DynamicCodingKey("event_type"))
        occurredAt = try container.decode(Date.self, forKey: DynamicCodingKey("occurred_at"))
        appVersion = try container.decode(String.self, forKey: DynamicCodingKey("app_version"))
        platform = try container.decode(GhifTelemetryPlatform.self, forKey: DynamicCodingKey("platform"))
        properties = try container.decode([String: String].self, forKey: DynamicCodingKey("properties"))
        operationID = try container.decodeIfPresent(UUID.self, forKey: DynamicCodingKey("operation_id"))
        try validate()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(eventID, forKey: DynamicCodingKey("event_id"))
        try container.encode(sequence, forKey: DynamicCodingKey("sequence"))
        try container.encode(eventType, forKey: DynamicCodingKey("event_type"))
        try container.encode(occurredAt, forKey: DynamicCodingKey("occurred_at"))
        try container.encode(appVersion, forKey: DynamicCodingKey("app_version"))
        try container.encode(platform, forKey: DynamicCodingKey("platform"))
        try container.encode(properties, forKey: DynamicCodingKey("properties"))
        try container.encodeIfPresent(operationID, forKey: DynamicCodingKey("operation_id"))
    }
}

public struct GhifTelemetryBatch: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let events: [GhifTelemetryEvent]

    public init(events: [GhifTelemetryEvent]) throws {
        guard (1...50).contains(events.count) else {
            throw GhifTelemetryEventError.invalidBatchSize
        }
        schemaVersion = 1
        self.events = events
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case events
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        let allowed: Set<String> = ["schema_version", "events"]
        for key in container.allKeys where !allowed.contains(key.stringValue) {
            throw GhifTelemetryEventError.unknownField(key.stringValue)
        }
        let version = try container.decode(Int.self, forKey: DynamicCodingKey("schema_version"))
        guard version == 1 else { throw GhifTelemetryEventError.unsupportedSchemaVersion }
        let decodedEvents = try container.decode([GhifTelemetryEvent].self, forKey: DynamicCodingKey("events"))
        guard (1...50).contains(decodedEvents.count) else {
            throw GhifTelemetryEventError.invalidBatchSize
        }
        schemaVersion = version
        events = decodedEvents
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(schemaVersion, forKey: DynamicCodingKey("schema_version"))
        try container.encode(events, forKey: DynamicCodingKey("events"))
    }
}

private struct DynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init(_ string: String) {
        stringValue = string
        intValue = nil
    }

    init?(stringValue: String) {
        self.init(stringValue)
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

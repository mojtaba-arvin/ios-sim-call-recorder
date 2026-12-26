import Foundation

public enum GhifTelemetryAccountSwitchPolicy: Sendable {
    /// Refuse to rebind while events remain for another authenticated account.
    case requireFlushOrDiscard
    /// Explicitly discard the previous account's events before binding the new account.
    case discardPreviousAccountEvents
}

public enum GhifTelemetryQueueError: Error, Equatable {
    case accountNotBound
    case accountMismatch
    case sequenceExhausted
    case eventTooLarge
    case corruptStore
    case storageProtectionFailed
}

/// Limits mirror the published Ghif mobile telemetry contract draft. These values
/// are conservative client safeguards, not server-side enforcement.
public struct GhifTelemetryQueueLimits: Sendable {
    public let maximumEvents: Int
    public let maximumBytes: Int
    public let maximumAge: TimeInterval
    public let maximumBatchEvents: Int
    public let maximumBatchBytes: Int
    public let maximumRetryDelay: TimeInterval

    public init(
        maximumEvents: Int = 500,
        maximumBytes: Int = 1_048_576,
        maximumAge: TimeInterval = 7 * 24 * 60 * 60,
        maximumBatchEvents: Int = 50,
        maximumBatchBytes: Int = 65_536,
        maximumRetryDelay: TimeInterval = 15 * 60
    ) {
        self.maximumEvents = min(500, max(1, maximumEvents))
        self.maximumBytes = min(1_048_576, max(1, maximumBytes))
        self.maximumAge = min(7 * 24 * 60 * 60, max(1, maximumAge))
        self.maximumBatchEvents = min(50, max(1, maximumBatchEvents))
        self.maximumBatchBytes = min(65_536, max(1, maximumBatchBytes))
        self.maximumRetryDelay = min(15 * 60, max(1, maximumRetryDelay))
    }
}

public struct GhifTelemetryQueueSnapshot: Sendable, Equatable {
    public let pendingEventCount: Int
    public let droppedEventCount: Int
    public let nextAttemptAt: Date?
    public let retryAttempt: Int
}

private struct GhifTelemetryQueueState: Codable {
    var schemaVersion = 1
    var accountBinding: String?
    var nextSequence: Int64 = 1
    var events: [GhifTelemetryEvent] = []
    var droppedEventCount = 0
    var retryAttempt = 0
    var nextAttemptAt: Date?
}

/// A disk-backed, bounded queue. It is intentionally independent of recording
/// storage and has no callback into recording or import workflows.
public actor GhifTelemetryQueue {
    private let storageURL: URL
    private let enabled: Bool
    private let limits: GhifTelemetryQueueLimits
    private var state: GhifTelemetryQueueState

    public init(
        storageURL: URL,
        enabled: Bool = false,
        limits: GhifTelemetryQueueLimits = GhifTelemetryQueueLimits()
    ) throws {
        self.storageURL = storageURL
        self.enabled = enabled
        self.limits = limits

        if !enabled {
            state = GhifTelemetryQueueState()
            if FileManager.default.fileExists(atPath: storageURL.path) {
                try FileManager.default.removeItem(at: storageURL)
            }
        } else {
            let parent = storageURL.deletingLastPathComponent()
            do {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                try Self.applyStorageProtection(to: parent)
                if FileManager.default.fileExists(atPath: storageURL.path) {
                    try Self.applyStorageProtection(to: storageURL)
                }
            } catch {
                throw GhifTelemetryQueueError.storageProtectionFailed
            }
            if FileManager.default.fileExists(atPath: storageURL.path) {
                do {
                    let data = try Data(contentsOf: storageURL)
                    let decoder = JSONDecoder()
                    decoder.dateDecodingStrategy = .iso8601
                    let decoded = try decoder.decode(GhifTelemetryQueueState.self, from: data)
                    guard decoded.schemaVersion == 1 else { throw GhifTelemetryQueueError.corruptStore }
                    state = decoded
                } catch {
                    throw GhifTelemetryQueueError.corruptStore
                }
            } else {
                state = GhifTelemetryQueueState()
            }
        }
    }

    /// The binding is an opaque authenticated-account scope supplied by the
    /// identity adapter. It is stored only in the local queue envelope and is
    /// never serialized into telemetry event requests.
    public func bindAccount(
        _ accountBinding: String,
        onMismatch policy: GhifTelemetryAccountSwitchPolicy = .requireFlushOrDiscard
    ) throws {
        guard enabled else { return }
        guard !accountBinding.isEmpty,
              accountBinding == accountBinding.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw GhifTelemetryQueueError.accountMismatch
        }

        if let current = state.accountBinding, current != accountBinding {
            switch policy {
            case .requireFlushOrDiscard:
                throw GhifTelemetryQueueError.accountMismatch
            case .discardPreviousAccountEvents:
                state.droppedEventCount += state.events.count
                state.events.removeAll()
                resetRetryState()
            }
        }
        state.accountBinding = accountBinding
        try persist()
    }

    /// Clears account-scoped events before logout. This is intentionally explicit;
    /// the queue never silently reassigns events to a subsequent login.
    public func unbindAccount(discardPendingEvents: Bool) throws {
        guard enabled else { return }
        if !state.events.isEmpty && !discardPendingEvents {
            throw GhifTelemetryQueueError.accountMismatch
        }
        if discardPendingEvents {
            state.droppedEventCount += state.events.count
            state.events.removeAll()
        }
        state.accountBinding = nil
        resetRetryState()
        try persist()
    }

    @discardableResult
    public func enqueue(
        eventType: GhifTelemetryEventType,
        appVersion: String,
        properties: [String: String],
        operationID: UUID? = nil,
        occurredAt: Date = Date(),
        platform: GhifTelemetryPlatform = .ios
    ) throws -> GhifTelemetryEvent? {
        guard enabled else { return nil }
        guard state.accountBinding != nil else { throw GhifTelemetryQueueError.accountNotBound }
        guard state.nextSequence <= 9_007_199_254_740_991 else {
            throw GhifTelemetryQueueError.sequenceExhausted
        }

        let now = Date()
        guard occurredAt >= now.addingTimeInterval(-limits.maximumAge),
              occurredAt <= now.addingTimeInterval(5 * 60) else {
            throw GhifTelemetryEventError.invalidEventTime
        }
        let event = try GhifTelemetryEvent(
            sequence: state.nextSequence,
            eventType: eventType,
            occurredAt: occurredAt,
            appVersion: appVersion,
            platform: platform,
            properties: properties,
            operationID: operationID
        )
        let eventBytes = try encode(event).count
        guard eventBytes <= limits.maximumBytes else { throw GhifTelemetryQueueError.eventTooLarge }

        state.nextSequence += 1
        state.events.append(event)
        purgeExpired(now: now)
        try trimToLimits()
        try persist()
        return event
    }

    /// Returns at most 50 events and at most 64 KiB, and only for the same
    /// account binding that originally queued them.
    public func nextBatch(for accountBinding: String, now: Date = Date()) throws -> GhifTelemetryBatch? {
        guard enabled else { return nil }
        try requireAccount(accountBinding)
        purgeExpired(now: now)
        try persist()
        if let nextAttemptAt = state.nextAttemptAt, nextAttemptAt > now {
            try persist()
            return nil
        }
        guard !state.events.isEmpty else {
            try persist()
            return nil
        }

        var selected: [GhifTelemetryEvent] = []
        for event in state.events.prefix(limits.maximumBatchEvents) {
            let candidate = try GhifTelemetryBatch(events: selected + [event])
            if try encode(candidate).count > limits.maximumBatchBytes {
                if selected.isEmpty { throw GhifTelemetryQueueError.eventTooLarge }
                break
            }
            selected.append(event)
        }
        return try GhifTelemetryBatch(events: selected)
    }

    public func acknowledge(
        eventIDs: Set<UUID>,
        for accountBinding: String
    ) throws {
        guard enabled else { return }
        try requireAccount(accountBinding)
        state.events.removeAll { eventIDs.contains($0.eventID) }
        resetRetryState()
        try persist()
    }

    /// Bounded exponential backoff with jitter. A server Retry-After value is
    /// honored but still capped by the published 15-minute client maximum.
    public func scheduleRetry(
        retryAfter: TimeInterval? = nil,
        now: Date = Date()
    ) throws {
        guard enabled else { return }
        state.retryAttempt = min(state.retryAttempt + 1, 16)
        let exponential = min(
            limits.maximumRetryDelay,
            5 * pow(2, Double(state.retryAttempt - 1))
        )
        let jitter = Double.random(in: 0...(exponential * 0.2))
        let requested = max(exponential + jitter, retryAfter ?? 0)
        let delay = min(limits.maximumRetryDelay, max(1, requested))
        state.nextAttemptAt = now.addingTimeInterval(delay)
        try persist()
    }

    public func snapshot() -> GhifTelemetryQueueSnapshot {
        GhifTelemetryQueueSnapshot(
            pendingEventCount: state.events.count,
            droppedEventCount: state.droppedEventCount,
            nextAttemptAt: state.nextAttemptAt,
            retryAttempt: state.retryAttempt
        )
    }

    private func requireAccount(_ accountBinding: String) throws {
        guard let current = state.accountBinding else { throw GhifTelemetryQueueError.accountNotBound }
        guard current == accountBinding else { throw GhifTelemetryQueueError.accountMismatch }
    }

    private func purgeExpired(now: Date) {
        let cutoff = now.addingTimeInterval(-limits.maximumAge)
        let retained = state.events.filter { $0.occurredAt >= cutoff }
        state.droppedEventCount += state.events.count - retained.count
        state.events = retained
    }

    private func trimToLimits() throws {
        while !state.events.isEmpty {
            let exceedsCount = state.events.count > limits.maximumEvents
            let exceedsBytes = try encodedEventBytes() > limits.maximumBytes
            guard exceedsCount || exceedsBytes else { break }
            state.events.removeFirst()
            state.droppedEventCount += 1
        }
    }

    private func encodedEventBytes() throws -> Int {
        try state.events.reduce(0) { partial, event in
            partial + (try encode(event)).count
        }
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    private func resetRetryState() {
        state.retryAttempt = 0
        state.nextAttemptAt = nil
    }

    private static func applyStorageProtection(to url: URL) throws {
        #if os(iOS)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: url.path
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableURL = url
        try mutableURL.setResourceValues(values)
        #endif
    }

    private func persist() throws {
        let parent = storageURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try Self.applyStorageProtection(to: parent)
        } catch {
            throw GhifTelemetryQueueError.storageProtectionFailed
        }
        let data = try encode(state)
        #if os(iOS)
        try data.write(to: storageURL, options: [.atomic, .completeFileProtection])
        do {
            try Self.applyStorageProtection(to: storageURL)
        } catch {
            try? FileManager.default.removeItem(at: storageURL)
            throw GhifTelemetryQueueError.storageProtectionFailed
        }
        #else
        try data.write(to: storageURL, options: .atomic)
        #endif
    }
}

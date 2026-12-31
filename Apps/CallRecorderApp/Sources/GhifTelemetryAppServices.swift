import Foundation
import GhifMobileClient

enum GhifTelemetryAppServiceError: Error {
    case storageUnavailable
    case consentTransitionSuperseded
}

/// Synchronous, thread-safe consent fence shared with the API actor. A newer
/// transition invalidates every older flush generation before any later send.
final class GhifTelemetryConsentGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var enabled: Bool

    init(enabled: Bool = false) {
        self.enabled = enabled
    }

    @MainActor
    func beginTransition(disabling: () -> Void) -> UInt64 {
        lock.lock()
        generation &+= 1
        enabled = false
        let current = generation
        lock.unlock()
        disabling()
        return current
    }

    func currentGeneration() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }

    func isCurrent(_ candidate: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == candidate
    }

    func isCurrentAndEnabled(_ candidate: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == candidate && enabled
    }

    @MainActor
    func completeEnable(_ candidate: UInt64, enabling: () -> Void) -> Bool {
        lock.lock()
        guard generation == candidate else {
            lock.unlock()
            return false
        }
        enabled = true
        lock.unlock()
        enabling()
        return true
    }
}

/// App-layer opt-in and foreground delivery. This service is never called by
/// recording, import, playback, export, or delete operations. With consent, it
/// emits at most one allowlisted app-open event per process launch.
@MainActor
enum GhifTelemetryAppServices {
    static let optInKey = "ghif.telemetry.enabled"

    private static var didEnqueueLaunchEvent = false
    private static var telemetryQueue: GhifTelemetryQueue?
    private static var activeFlushTask: Task<Void, Never>?
    // Restore only the previously persisted explicit opt-in. A completed opt-out
    // persists false before queue cleanup, so a crash cannot reopen the send fence.
    private static let consentGate = GhifTelemetryConsentGate(
        enabled: UserDefaults.standard.bool(forKey: optInKey)
    )
    private static var flushGeneration: UInt64 = 0

    static let apiClient: GhifMobileAPIClient? = {
        guard AppBrandConfiguration.isGhif,
              let raw = Bundle.main.object(forInfoDictionaryKey: "GHIF_API_BASE_URL") as? String,
              let url = URL(string: raw) else {
            return nil
        }
        return try? GhifMobileAPIClient(baseURL: url)
    }()

    private static var queueURL: URL? {
        guard let supportDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        return supportDirectory
            .appendingPathComponent("GhifTelemetry", isDirectory: true)
            .appendingPathComponent("queue.json")
    }

    /// Starts a consent transition synchronously so a newer user intent can
    /// invalidate any older async transition before it resumes from disk I/O.
    @discardableResult
    static func beginConsentTransition(_: Bool) -> UInt64 {
        let generation = consentGate.beginTransition {
            // Close the synchronous send fence first, then persist false before
            // returning to the UI; MainActor serialization prevents another consent
            // transition from interleaving with this preference update.
            UserDefaults.standard.set(false, forKey: optInKey)
        }
        flushGeneration &+= 1
        didEnqueueLaunchEvent = false
        activeFlushTask?.cancel()
        return generation
    }

    static func isCurrentConsentTransition(_ generation: UInt64) -> Bool {
        consentGate.isCurrent(generation)
    }

    /// Completes only the latest requested consent transition. A stale opt-in
    /// must never re-enable telemetry after a later opt-out or sign-out.
    @discardableResult
    static func completeConsentTransition(
        _ enabled: Bool,
        generation: UInt64
    ) async throws -> Bool {
        guard consentGate.isCurrent(generation) else { return false }
        guard AppBrandConfiguration.isGhif else {
            throw GhifMobileAPIError.invalidBaseURL
        }

        if let activeFlushTask {
            await activeFlushTask.value
            guard consentGate.isCurrent(generation) else { return false }
            self.activeFlushTask = nil
        }

        let queue: GhifTelemetryQueue
        if let telemetryQueue {
            queue = telemetryQueue
        } else {
            guard let queueURL else {
                // Without either the live queue actor or its durable path, we
                // cannot prove that opt-out purged every pending event.
                throw GhifTelemetryAppServiceError.storageUnavailable
            }
            queue = try GhifTelemetryQueue(storageURL: queueURL, enabled: true)
            // Publish the shared actor before the first await so a newer
            // consent transition serializes against the same on-disk queue.
            telemetryQueue = queue
        }

        if enabled {
            // A previous opt-out may have set the preference to false but failed
            // while deleting the queue. Never let those pre-consent events cross
            // a later consent boundary.
            try await purgePendingEventsBeforeOptIn(queue: queue)
        } else {
            // Serialize opt-out with the same queue actor used by any in-flight
            // flush, then discard only telemetry records.
            try await queue.unbindAccount(discardPendingEvents: true)
        }

        guard consentGate.isCurrent(generation) else { return false }
        telemetryQueue = nil
        if enabled {
            // Persist opt-in and enable the send permit atomically relative to
            // any newer opt-out transition.
            guard consentGate.completeEnable(generation, enabling: {
                UserDefaults.standard.set(true, forKey: optInKey)
            }) else {
                return false
            }
            guard consentGate.isCurrentAndEnabled(generation) else { return false }
        }
        return true
    }

    static func setOptIn(_ enabled: Bool) async throws {
        let generation = beginConsentTransition(enabled)
        guard try await completeConsentTransition(enabled, generation: generation) else {
            throw GhifTelemetryAppServiceError.consentTransitionSuperseded
        }
    }

    /// Enforces a fresh consent boundary before telemetry can be enabled again.
    /// Exposed internally so the app-target test suite can verify stale-event purge.
    static func purgePendingEventsBeforeOptIn(queue: GhifTelemetryQueue) async throws {
        try await queue.unbindAccount(discardPendingEvents: true)
    }

    static func flushIfOptedIn(sceneIsActive: Bool) async {
        guard AppBrandConfiguration.isGhif,
              UserDefaults.standard.bool(forKey: optInKey),
              sceneIsActive,
              apiClient != nil,
              queueURL != nil else {
            return
        }
        if let activeFlushTask {
            await activeFlushTask.value
            return
        }
        let consentGeneration = consentGate.currentGeneration()
        guard consentGate.isCurrentAndEnabled(consentGeneration) else { return }
        flushGeneration &+= 1
        let generation = flushGeneration
        let task = Task {
            await performFlush(
                sceneIsActive: sceneIsActive,
                consentGeneration: consentGeneration
            )
        }
        activeFlushTask = task
        await task.value
        // An older flush must not clear the handle for a newer flush created
        // after a consent transition cancelled this one.
        if flushGeneration == generation {
            activeFlushTask = nil
        }
    }

    private static func performFlush(sceneIsActive: Bool, consentGeneration: UInt64) async {
        guard consentGate.isCurrentAndEnabled(consentGeneration),
              let apiClient, let queueURL else { return }
        do {
            let session = try await apiClient.inspectCurrentSession()
            guard consentGate.isCurrentAndEnabled(consentGeneration),
                  GhifTelemetryAppLifecyclePolicy.shouldFlush(
                    isGhifBuild: AppBrandConfiguration.isGhif,
                    optedIn: UserDefaults.standard.bool(forKey: optInKey),
                    sceneIsActive: sceneIsActive,
                    hasAuthenticatedSession: true
                  ) else {
                return
            }
            let queue: GhifTelemetryQueue
            if let telemetryQueue {
                queue = telemetryQueue
            } else {
                queue = try GhifTelemetryQueue(storageURL: queueURL, enabled: true)
                telemetryQueue = queue
            }
            let accountBinding = session.sessionID.uuidString.lowercased()
            try await queue.bindAccount(
                accountBinding,
                onMismatch: .discardPreviousAccountEvents
            )
            guard consentGate.isCurrentAndEnabled(consentGeneration) else { return }

            if !didEnqueueLaunchEvent {
                let appVersion = Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString"
                ) as? String ?? "0.1.0"
                _ = try await queue.enqueue(
                    eventType: .appOpened,
                    appVersion: appVersion,
                    properties: ["launch_source": "launcher"]
                )
                guard consentGate.isCurrentAndEnabled(consentGeneration) else { return }
                didEnqueueLaunchEvent = true
            }

            let coordinator = GhifTelemetrySyncCoordinator(
                queue: queue,
                apiClient: apiClient,
                accountBinding: accountBinding
            )
            let consentPermit = consentGate
            _ = try await coordinator.flushOneBatch(
                shouldSend: { consentPermit.isCurrentAndEnabled(consentGeneration) }
            )
        } catch {
            // Telemetry is best-effort. Errors never affect the offline app.
        }
    }
}

enum GhifTelemetryAppLifecyclePolicy {
    static func shouldFlush(
        isGhifBuild: Bool,
        optedIn: Bool,
        sceneIsActive: Bool,
        hasAuthenticatedSession: Bool
    ) -> Bool {
        isGhifBuild && optedIn && sceneIsActive && hasAuthenticatedSession
    }
}

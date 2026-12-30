import Foundation
import GhifMobileClient

enum GhifTelemetryAppServiceError: Error {
    case storageUnavailable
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
    private static var consentGeneration: UInt64 = 0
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
    static func beginConsentTransition(_ enabled: Bool) -> UInt64 {
        consentGeneration &+= 1
        flushGeneration &+= 1
        // Keep delivery disabled until the transition has completed its queue
        // purge. This also prevents a foreground flush from racing the purge.
        UserDefaults.standard.set(false, forKey: optInKey)
        didEnqueueLaunchEvent = false
        activeFlushTask?.cancel()
        return consentGeneration
    }

    static func isCurrentConsentTransition(_ generation: UInt64) -> Bool {
        consentGeneration == generation
    }

    /// Completes only the latest requested consent transition. A stale opt-in
    /// must never re-enable telemetry after a later opt-out or sign-out.
    @discardableResult
    static func completeConsentTransition(
        _ enabled: Bool,
        generation: UInt64
    ) async throws -> Bool {
        guard generation == consentGeneration else { return false }
        guard AppBrandConfiguration.isGhif else {
            throw GhifMobileAPIError.invalidBaseURL
        }

        if let activeFlushTask {
            await activeFlushTask.value
            guard generation == consentGeneration else { return false }
            self.activeFlushTask = nil
        }

        guard let queueURL else {
            telemetryQueue = nil
            if enabled {
                throw GhifTelemetryAppServiceError.storageUnavailable
            }
            return true
        }

        let queue: GhifTelemetryQueue
        if let telemetryQueue {
            queue = telemetryQueue
        } else {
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

        guard generation == consentGeneration else { return false }
        telemetryQueue = nil
        if enabled {
            UserDefaults.standard.set(true, forKey: optInKey)
        }
        return true
    }

    static func setOptIn(_ enabled: Bool) async throws {
        let generation = beginConsentTransition(enabled)
        _ = try await completeConsentTransition(enabled, generation: generation)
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
        flushGeneration &+= 1
        let generation = flushGeneration
        let task = Task { await performFlush(sceneIsActive: sceneIsActive) }
        activeFlushTask = task
        await task.value
        // An older flush must not clear the handle for a newer flush created
        // after a consent transition cancelled this one.
        if flushGeneration == generation {
            activeFlushTask = nil
        }
    }

    private static func performFlush(sceneIsActive: Bool) async {
        guard let apiClient, let queueURL else { return }
        do {
            let session = try await apiClient.inspectCurrentSession()
            guard GhifTelemetryAppLifecyclePolicy.shouldFlush(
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

            if !didEnqueueLaunchEvent {
                let appVersion = Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString"
                ) as? String ?? "0.1.0"
                _ = try await queue.enqueue(
                    eventType: .appOpened,
                    appVersion: appVersion,
                    properties: ["launch_source": "launcher"]
                )
                didEnqueueLaunchEvent = true
            }

            let coordinator = GhifTelemetrySyncCoordinator(
                queue: queue,
                apiClient: apiClient,
                accountBinding: accountBinding
            )
            _ = try await coordinator.flushOneBatch()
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

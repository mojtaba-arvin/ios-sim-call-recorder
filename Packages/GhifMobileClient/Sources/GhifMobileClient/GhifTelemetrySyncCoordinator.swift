import Foundation

public enum GhifTelemetrySyncOutcome: Equatable, Sendable {
    case noPendingEvents
    case acknowledged(accepted: Int, duplicates: Int)
}

/// Explicit one-batch sync coordinator. It is never started by the recording
/// pipeline; an app integration must opt in and invoke it from its own lifecycle.
public actor GhifTelemetrySyncCoordinator {
    private let queue: GhifTelemetryQueue
    private let apiClient: GhifMobileAPIClient
    private let accountBinding: String

    public init(
        queue: GhifTelemetryQueue,
        apiClient: GhifMobileAPIClient,
        accountBinding: String
    ) {
        self.queue = queue
        self.apiClient = apiClient
        self.accountBinding = accountBinding
    }

    /// Sends at most one bounded batch using a mandatory synchronous consent predicate.
    /// Events are removed only after the server acknowledges every exact event ID
    /// as accepted or duplicate.
    public func flushOneBatch(
        shouldSend: @escaping @Sendable () -> Bool
    ) async throws -> GhifTelemetrySyncOutcome {
        try Task.checkCancellation()
        guard let batch = try await queue.nextBatch(for: accountBinding) else {
            return .noPendingEvents
        }
        // Opt-out cancels the app-owned flush task. Recheck cancellation and
        // the synchronous consent fence after the queue actor hop, before send.
        try Task.checkCancellation()
        guard shouldSend() else { throw CancellationError() }

        do {
            let receipt = try await apiClient.sendTelemetryBatch(
                batch,
                shouldSend: shouldSend
            )
            // A revocation may race an already-started request. Never acknowledge
            // the batch after the consent generation has changed; opt-out cleanup
            // will discard it once this task has exited.
            try Task.checkCancellation()
            guard shouldSend() else { throw CancellationError() }
            let eventIDs = Set(batch.events.map(\.eventID))
            try await queue.acknowledge(eventIDs: eventIDs, for: accountBinding)
            return .acknowledged(
                accepted: receipt.acceptedCount,
                duplicates: receipt.duplicateCount
            )
        } catch {
            if Task.isCancelled || error is CancellationError {
                throw error
            }
            if let modelError = error as? GhifMobileAPIModelError,
               modelError == .invalidTelemetryReceipt {
                throw error
            }
            if let apiError = error as? GhifMobileAPIError {
                switch apiError {
                case .rateLimited(let retryAfter):
                    try await queue.scheduleRetry(retryAfter: retryAfter)
                case .httpFailure(let status, _) where status >= 500:
                    try await queue.scheduleRetry()
                default:
                    // Authentication and client errors remain queued for an
                    // explicit recovery action; do not hot-loop on permanent 4xx.
                    break
                }
            } else {
                // Transport failures are transient by default. Cancellation is
                // handled above and never schedules a retry.
                try await queue.scheduleRetry()
            }
            throw error
        }
    }
}

import Foundation

enum GhifPendingUploadQueueBinding {
    static let sessionKey = "ghif.recording.pending_upload.session_id"
    static let idempotencyKeyPrefix = "ghif.recording.upload.idempotency."

    static func normalized(_ sessionID: UUID) -> String {
        sessionID.uuidString.lowercased()
    }

    static func matches(sessionID: UUID, defaults: UserDefaults) -> Bool {
        defaults.string(forKey: sessionKey) == normalized(sessionID)
    }

    static func bind(sessionID: UUID, defaults: UserDefaults) {
        defaults.set(normalized(sessionID), forKey: sessionKey)
    }

    static func idempotencyKeyName(sourceHash: String, sessionID: UUID) -> String {
        idempotencyKeyPrefix + normalized(sessionID) + "." + sourceHash
    }

    @discardableResult
    static func clear(defaults: UserDefaults, removeFiles: () throws -> Void) -> Bool {
        // Remove the authorization binding before deletion. If deletion fails, a
        // later account still cannot discover or resume the old WAV; callers must
        // surface the incomplete cleanup rather than claim that the file is gone.
        defaults.removeObject(forKey: sessionKey)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(idempotencyKeyPrefix) {
            defaults.removeObject(forKey: key)
        }
        do {
            try removeFiles()
            return true
        } catch {
            return false
        }
    }
}

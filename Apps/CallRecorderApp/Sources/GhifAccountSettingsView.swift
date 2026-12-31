import AVFoundation
import GhifMobileClient
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct GhifAccountSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(GhifTelemetryAppServices.optInKey) private var telemetryOptIn = false
    @State private var phoneNumber = ""
    @State private var verificationCode = ""
    @State private var challenge: GhifOtpChallenge?
    @State private var sessionID: UUID?
    @State private var isWorking = false
    @State private var status = ""
    @State private var isError = false
    @State private var isImportingRecording = false
    @State private var pendingUploadURL: URL?
    @State private var recordingID: UUID?
    @State private var processingStatus: GhifRecordingProcessingStatus?
    @State private var processingResult: GhifRecordingProcessingResult?

    private var apiClient: GhifMobileAPIClient? {
        GhifTelemetryAppServices.apiClient
    }

    var body: some View {
        Form {
            Section("Ghif account") {
                if sessionID != nil {
                    Label("Signed in", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                    Button("Sign out", role: .destructive) {
                        Task { await signOut() }
                    }
                    .disabled(isWorking)
                } else {
                    TextField("Phone number", text: $phoneNumber)
                        .keyboardType(.phonePad)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("ghif.phoneNumber")

                    Button("Send verification code") {
                        Task { await requestCode() }
                    }
                    .disabled(isWorking || phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("ghif.requestOTP")

                    if challenge != nil {
                        SecureField("Six-digit code", text: $verificationCode)
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("ghif.otpCode")
                        Button("Verify and sign in") {
                            Task { await verifyCode() }
                        }
                        .disabled(isWorking || verificationCode.count != 6)
                        .accessibilityIdentifier("ghif.verifyOTP")
                    }
                }
            }


            if sessionID != nil {
                Section("Recordings in Ghif") {
                    Text("Upload a WAV recording through the versioned Ghif API. The app never connects to VoxPipe directly.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Only one retry copy can be pending at a time. Resume or finish it before choosing another WAV.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Choose WAV recording") {
                        isImportingRecording = true
                    }
                    .disabled(isWorking || pendingUploadURL != nil)
                    .accessibilityIdentifier("ghif.chooseRecording")
                    if pendingUploadURL != nil {
                        Button("Resume pending upload") {
                            Task { await uploadRecording(from: pendingUploadURL, copyToQueue: false) }
                        }
                        .disabled(isWorking)
                        .accessibilityIdentifier("ghif.resumeRecordingUpload")
                    }
                    if let recordingID {
                        Text("Recording ID: " + recordingID.uuidString.lowercased())
                            .font(.caption)
                            .textSelection(.enabled)
                        Text("Processing: " + (processingResult?.state ?? processingStatus?.state ?? "not checked"))
                            .font(.footnote)
                        Button("Refresh transcript") {
                            Task { await refreshRecordingResult(waitForCompletion: false) }
                        }
                        .disabled(isWorking)
                        .accessibilityIdentifier("ghif.refreshTranscript")
                        if let transcript = processingResult?.result {
                            Text("Transcript (" + transcript.language + ")")
                                .font(.headline)
                            Text(transcript.text)
                                .font(.body)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("ghif.transcriptResult")
                        } else if processingResult?.state == "failed" {
                            Text("Processing failed: " + (processingResult?.errorCode ?? "unknown"))
                                .foregroundStyle(.red)
                        }
                    }
                }
            }

            if sessionID != nil || telemetryOptIn {
                Section("Optional product telemetry") {
                    Toggle(
                        "Share privacy-minimized app events",
                        isOn: Binding(
                            get: { telemetryOptIn },
                            set: { enabled in
                                let generation = GhifTelemetryAppServices.beginConsentTransition(enabled)
                                Task { await updateTelemetryOptIn(enabled, generation: generation) }
                            }
                        )
                    )
                    .disabled(isWorking)
                    .accessibilityIdentifier("ghif.telemetryOptIn")

                    Text("Off by default. When enabled, the app may send a bounded app-open event while the Ghif app is active. No recordings, call content, phone numbers, contacts, media references or credentials are sent. Turning this off discards pending telemetry; it does not affect local recordings.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if !status.isEmpty {
                Section {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(isError ? .red : .secondary)
                        .accessibilityIdentifier("ghif.accountStatus")
                }
            }
        }
        .navigationTitle("Ghif Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ghif-live-product-e2e") {
                phoneNumber = ProcessInfo.processInfo.environment["GHIF_LOCAL_PHONE"] ?? phoneNumber
            }
            #endif
            await refreshSession()
        }
        .fileImporter(
            isPresented: $isImportingRecording,
            allowedContentTypes: [.wav],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await uploadRecording(from: url, copyToQueue: true) }
            case .failure:
                showError("The selected WAV recording could not be opened.")
            }
        }
    }


    @MainActor
    private func uploadRecording(from sourceURL: URL?, copyToQueue: Bool) async {
        guard let apiClient, let uploadSessionID = sessionID, let sourceURL else { return }
        isWorking = true
        defer { isWorking = false }
        let hasSecurityScope = copyToQueue && sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityScope { sourceURL.stopAccessingSecurityScopedResource() }
        }

        do {
            if copyToQueue && !GhifPendingUploadQueueBinding.matches(sessionID: uploadSessionID, defaults: .standard) {
                guard clearPendingUploadQueue() else {
                    showError("A previous pending upload copy could not be deleted. Its session binding and idempotency keys were cleared; no new upload was queued. The protected, backup-excluded file may remain on disk and cleanup will retry on the next sign-in.")
                    return
                }
            }
            let directory = try pendingUploadDirectory()
            let sourceHash = try GhifMobileAPIClient.sha256(of: sourceURL)
            let queuedURL = directory.appendingPathComponent(sourceHash + ".wav")
            if copyToQueue && !FileManager.default.fileExists(atPath: queuedURL.path) {
                do {
                    try FileManager.default.copyItem(at: sourceURL, to: queuedURL)
                } catch {
                    // copyItem may leave a partial destination; never resume it as a valid upload.
                    try? FileManager.default.removeItem(at: queuedURL)
                    throw error
                }
            }
            let uploadURL = copyToQueue ? queuedURL : sourceURL
            try protectPendingUploadFile(uploadURL)
            let keyName = GhifPendingUploadQueueBinding.idempotencyKeyName(sourceHash: sourceHash, sessionID: uploadSessionID)
            if copyToQueue {
                GhifPendingUploadQueueBinding.bind(sessionID: uploadSessionID, defaults: .standard)
            }
            let idempotencyKey = UserDefaults.standard.string(forKey: keyName) ?? UUID().uuidString.lowercased()
            UserDefaults.standard.set(idempotencyKey, forKey: keyName)

            let player = try AVAudioPlayer(contentsOf: uploadURL)
            let durationMs = Int64(player.duration * 1_000)
            guard durationMs > 0 else {
                throw GhifMobileAPIModelError.invalidUploadMetadata
            }
            showStatus("Uploading a checksummed WAV recording to Ghif.")
            let recording: GhifRecording
            do {
                recording = try await apiClient.uploadRecording(
                    at: uploadURL,
                    durationMs: durationMs,
                    idempotencyKey: idempotencyKey
                )
            } catch GhifMobileAPIModelError.uploadSessionExpired {
                let replacementKey = UUID().uuidString.lowercased()
                UserDefaults.standard.set(replacementKey, forKey: keyName)
                recording = try await apiClient.uploadRecording(
                    at: uploadURL,
                    durationMs: durationMs,
                    idempotencyKey: replacementKey
                )
            }
            recordingID = recording.id
            UserDefaults.standard.set(recording.id.uuidString, forKey: lastRecordingIDKey)
            UserDefaults.standard.removeObject(forKey: keyName)
            let retryCopyRemoved = clearPendingUploadQueue()
            let cleanupWarning = retryCopyRemoved
                ? nil
                : "The local retry copy could not be deleted. Its session binding was cleared, so another account cannot resume it; the protected, backup-excluded file may remain on disk and cleanup will retry on the next sign-in."
            if let cleanupWarning {
                showError("Recording accepted by Ghif. " + cleanupWarning)
            } else {
                showStatus("Recording accepted by Ghif. Waiting for the transcript result.")
            }
            await refreshRecordingResult(waitForCompletion: true)
            if let cleanupWarning, !status.contains(cleanupWarning) {
                showError(status + " " + cleanupWarning)
            }
        } catch {
            let cleanupSucceeded = loadPendingUploadReference()
            if !cleanupSucceeded {
                showError("The upload did not finish. The retry file may remain unbound on disk; its session binding and idempotency keys were cleared, so another account cannot resume it. Cleanup will retry on the next sign-in.")
            } else if pendingUploadURL != nil {
                showError("The upload did not finish. The protected, backup-excluded retry copy and idempotency key remain bound to this account; resume to continue from stored parts.")
            } else {
                showError("The upload did not finish. No resumable retry copy is available; choose the WAV again to retry.")
            }
        }
    }

    @MainActor
    private func refreshRecordingResult(waitForCompletion: Bool) async {
        guard let apiClient, let recordingID else { return }
        let attempts = waitForCompletion ? 45 : 1
        for _ in 0..<attempts {
            do {
                processingStatus = try await apiClient.getRecordingProcessingStatus(recordingID: recordingID)
                processingResult = try await apiClient.getRecordingProcessingResult(recordingID: recordingID)
                if processingResult?.state == "completed" {
                    showStatus("Transcript result is available from the Ghif API.")
                    return
                }
                if processingResult?.state == "failed" || processingResult?.state == "cancelled" {
                    showError("Ghif processing ended with state " + (processingResult?.state ?? "unknown") + ".")
                    return
                }
                if !waitForCompletion { return }
                try await Task.sleep(nanoseconds: 2_000_000_000)
            } catch {
                showError("The Ghif processing result is not available yet. Retry the refresh.")
                return
            }
        }
        showStatus("Processing is still pending. Use Refresh transcript to check again.")
    }

    private func pendingUploadDirectory() throws -> URL {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw GhifMobileAPIError.invalidResponse
        }
        var directory = support.appendingPathComponent("GhifUploads", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: directory.path
        )
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try directory.setResourceValues(resourceValues)
        return directory
    }

    private func protectPendingUploadFile(_ url: URL) throws {
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: url.path
        )
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var mutableURL = url
        try mutableURL.setResourceValues(resourceValues)
    }

    @discardableResult
    private func loadPendingUploadReference() -> Bool {
        guard let sessionID,
              GhifPendingUploadQueueBinding.matches(sessionID: sessionID, defaults: .standard),
              let directory = try? pendingUploadDirectory(),
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
              ) else {
            let removed = clearPendingUploadQueue()
            if !removed {
                showError("A previous pending upload copy could not be deleted. Its session binding was removed, so another account cannot resume it; cleanup will retry on the next sign-in.")
            }
            pendingUploadURL = nil
            return removed
        }
        pendingUploadURL = files.first { $0.pathExtension.lowercased() == "wav" }
        return true
    }

    @discardableResult
    private func clearPendingUploadQueue() -> Bool {
        let removed = GhifPendingUploadQueueBinding.clear(defaults: .standard) {
            if let support = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first {
                let directory = support.appendingPathComponent("GhifUploads", isDirectory: true)
                if FileManager.default.fileExists(atPath: directory.path) {
                    try FileManager.default.removeItem(at: directory)
                }
            }
        }
        pendingUploadURL = nil
        return removed
    }

    @MainActor
    private func requestCode() async {
        guard let apiClient else {
            showError("This build has no valid Ghif API endpoint configured.")
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ghif-live-product-e2e") {
                guard let rawChallengeID = ProcessInfo.processInfo.environment["GHIF_LOCAL_CHALLENGE_ID"],
                      let challengeID = UUID(uuidString: rawChallengeID) else {
                    showError("The live product test challenge is unavailable.")
                    return
                }
                challenge = GhifOtpChallenge(
                    challengeID: challengeID,
                    expiresAt: Date().addingTimeInterval(300)
                )
                verificationCode = ""
                showStatus("A verification code was requested. Enter the code before the challenge expires.")
                return
            }
            #endif
            challenge = try await apiClient.requestOTP(phone: phoneNumber)
            verificationCode = ""
            showStatus("A verification code was requested. Enter the code before the challenge expires.")
        } catch {
            showError("Could not request a verification code. Check the number and try again.")
        }
    }

    @MainActor
    private func verifyCode() async {
        guard let apiClient, let challenge else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await apiClient.verifyOTP(
                challengeID: challenge.challengeID,
                code: verificationCode,
                displayName: "iOS"
            )
            let session = try await apiClient.inspectCurrentSession()
            sessionID = session.sessionID
            recordingID = nil
            processingStatus = nil
            processingResult = nil
            UserDefaults.standard.removeObject(forKey: lastRecordingIDKey)
            let previousUploadRemoved = clearPendingUploadQueue()
            self.challenge = nil
            verificationCode = ""
            phoneNumber = ""
            if previousUploadRemoved {
                showStatus("Signed in. Telemetry remains off until you explicitly enable it.")
            } else {
                showError("Signed in. A previous pending upload copy could not be deleted. Its old session binding was removed, so this account cannot resume it; cleanup will retry on the next sign-in.")
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ghif-live-product-e2e"),
               let fixtureURL = Bundle.main.url(forResource: "ghif-local-sample", withExtension: "wav", subdirectory: "LiveE2E") {
                await uploadRecording(from: fixtureURL, copyToQueue: true)
            }
            #endif
        } catch {
            showError("Sign-in could not be completed. The code may be invalid or expired.")
        }
    }

    @MainActor
    private func refreshSession() async {
        guard AppBrandConfiguration.isGhif, let apiClient else {
            sessionID = nil
            showError("Ghif account services are unavailable in this build.")
            return
        }
        do {
            let session = try await apiClient.inspectCurrentSession()
            sessionID = session.sessionID
            loadPendingUploadReference()
            if let storedID = UserDefaults.standard.string(forKey: lastRecordingIDKey),
               let id = UUID(uuidString: storedID) {
                recordingID = id
                await refreshRecordingResult(waitForCompletion: false)
            }
        } catch let error as GhifMobileAPIError {
            sessionID = nil
            switch error {
            case .notAuthenticated, .unauthorized:
                if telemetryOptIn {
                    telemetryOptIn = false
                    do {
                        try await GhifTelemetryAppServices.setOptIn(false)
                    } catch {
                        showError("The Ghif session expired. Telemetry is disabled; pending events could not be deleted and will be discarded before any future opt-in.")
                    }
                }
            default:
                // Preserve explicit opt-in and the account-scoped queue when
                // the session cannot be checked because the network is unavailable.
                showError("Could not verify the Ghif session. Pending telemetry is retained; local features remain available.")
            }
        } catch {
            sessionID = nil
            showError("Could not reach Ghif. Pending telemetry is retained; local features remain available.")
        }
    }

    @MainActor
    private func updateTelemetryOptIn(_ enabled: Bool, generation: UInt64) async {
        guard GhifTelemetryAppServices.isCurrentConsentTransition(generation) else { return }
        guard !enabled || sessionID != nil else {
            _ = try? await GhifTelemetryAppServices.completeConsentTransition(false, generation: generation)
            telemetryOptIn = false
            showError("Sign in before enabling telemetry.")
            return
        }
        isWorking = true
        defer {
            if GhifTelemetryAppServices.isCurrentConsentTransition(generation) {
                isWorking = false
            }
        }
        do {
            let applied = try await GhifTelemetryAppServices.completeConsentTransition(
                enabled,
                generation: generation
            )
            guard applied,
                  GhifTelemetryAppServices.isCurrentConsentTransition(generation) else {
                return
            }
            if enabled && sessionID == nil {
                // The session may expire while the consent queue is being purged.
                // A new opt-out generation prevents this stale enable from
                // surviving sign-out or session invalidation.
                try await GhifTelemetryAppServices.setOptIn(false)
                telemetryOptIn = false
                showError("The Ghif session expired before telemetry could be enabled.")
                return
            }
            telemetryOptIn = enabled
            if enabled {
                await GhifTelemetryAppServices.flushIfOptedIn(sceneIsActive: scenePhase == .active)
                showStatus("Telemetry enabled. Delivery is best-effort and remains separate from recording and import.")
            } else {
                showStatus("Telemetry disabled and pending telemetry discarded. Local recordings are unchanged.")
            }
        } catch {
            guard GhifTelemetryAppServices.isCurrentConsentTransition(generation) else { return }
            telemetryOptIn = false
            showError("The telemetry preference could not be saved safely.")
        }
    }

    @MainActor
    private func signOut() async {
        guard let apiClient else { return }
        isWorking = true
        defer { isWorking = false }
        telemetryOptIn = false
        var telemetryPurgeFailed = false
        do {
            try await GhifTelemetryAppServices.setOptIn(false)
        } catch {
            // The preference is already false, so no further telemetry is sent.
            // A later opt-in purges the queue again before enabling delivery.
            telemetryPurgeFailed = true
        }

        var message = telemetryPurgeFailed
            ? "Signed out. Telemetry remains disabled; pending events could not be deleted and will be discarded before any future opt-in."
            : "Signed out. Local recordings are unchanged."
        var isError = telemetryPurgeFailed
        do {
            try await apiClient.logoutCurrentSession()
        } catch GhifMobileAPIError.credentialStoreFailure {
            showError("Local credentials could not be cleared. Sign-out is incomplete; retry.")
            return
        } catch GhifMobileAPIError.sessionChanged {
            showError("The account session changed during sign-out. The current session remains active.")
            return
        } catch {
            message = "Local credentials were cleared, but server-side logout or push-token revocation could not be confirmed."
            if telemetryPurgeFailed {
                message += " Telemetry remains disabled; pending events could not be deleted and will be discarded before any future opt-in."
            }
            isError = true
        }

        sessionID = nil
        challenge = nil
        verificationCode = ""
        recordingID = nil
        processingStatus = nil
        processingResult = nil
        UserDefaults.standard.removeObject(forKey: lastRecordingIDKey)
        if !clearPendingUploadQueue() {
            message += " The pending upload copy could not be deleted. Its session binding and idempotency keys were cleared, so another account cannot resume it; the protected, backup-excluded file may remain on disk and cleanup will retry on the next sign-in."
            isError = true
        }
        if isError {
            showError(message)
        } else {
            showStatus(message)
        }
    }

    @MainActor
    private func showStatus(_ message: String) {
        status = message
        isError = false
    }

    @MainActor
    private func showError(_ message: String) {
        status = message
        isError = true
    }

    private let lastRecordingIDKey = "ghif.recording.last_id"
}

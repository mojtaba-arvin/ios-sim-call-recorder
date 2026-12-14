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
                    Button("Choose WAV recording") {
                        isImportingRecording = true
                    }
                    .disabled(isWorking)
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
                            set: { enabled in Task { await updateTelemetryOptIn(enabled) } }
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
        .task { await refreshSession() }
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
    private func requestCode() async {
        guard let apiClient else {
            showError("This build has no valid Ghif API endpoint configured.")
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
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
            self.challenge = nil
            verificationCode = ""
            phoneNumber = ""
            showStatus("Signed in. Telemetry remains off until you explicitly enable it.")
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
        } catch let error as GhifMobileAPIError {
            sessionID = nil
            switch error {
            case .notAuthenticated, .unauthorized:
                if telemetryOptIn {
                    telemetryOptIn = false
                    try? await GhifTelemetryAppServices.setOptIn(false)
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
    private func updateTelemetryOptIn(_ enabled: Bool) async {
        guard !enabled || sessionID != nil else {
            showError("Sign in before enabling telemetry.")
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await GhifTelemetryAppServices.setOptIn(enabled)
            telemetryOptIn = enabled
            if enabled {
                await GhifTelemetryAppServices.flushIfOptedIn(sceneIsActive: scenePhase == .active)
                showStatus("Telemetry enabled. Delivery is best-effort and remains separate from recording and import.")
            } else {
                showStatus("Telemetry disabled and pending telemetry discarded. Local recordings are unchanged.")
            }
        } catch {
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
        try? await GhifTelemetryAppServices.setOptIn(false)
        do {
            try await apiClient.logoutCurrentSession()
            showStatus("Signed out. Local recordings are unchanged.")
        } catch {
            showError("Local credentials were cleared, but server-side logout could not be confirmed.")
        }
        sessionID = nil
        challenge = nil
        verificationCode = ""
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
}

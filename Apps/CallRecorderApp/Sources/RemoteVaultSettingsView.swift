import RemoteVaultClient
import SwiftUI

struct RemoteVaultSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("remoteVault.syncEnabled") private var syncEnabled = false
    @AppStorage("remoteVault.baseURL") private var baseURLText = ""
    @State private var token = ""
    @State private var hasCredential = false
    @State private var isPausing = false
    @State private var status = ""
    @State private var isError = false
    private let credentialStore = RemoteVaultAppServices.credentialStore

    var body: some View {
        Form {
            Section("Remote Vault") {
                Toggle("Enable optional backup", isOn: Binding(get: { syncEnabled }, set: { setOptIn($0) }))
                    .accessibilityIdentifier("remoteVault.optIn")
                    .disabled(isPausing)
                TextField("https://vault.example.com", text: $baseURLText)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("remoteVault.endpoint")
                    .disabled(syncEnabled || isPausing)
                SecureField("Access token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("remoteVault.token")
                    .disabled(syncEnabled || isPausing)
                Button("Save credentials securely", action: saveCredentials)
                    .disabled(token.isEmpty || !isSecureEndpoint || syncEnabled || isPausing)
            }
            Section {
                Text("Sync is off by default. When enabled, newly imported recordings may be uploaded in the background. A temporary protected staging copy is excluded from device backups and removed after verified upload; the library original is untouched. Turning sync off cancels active part transfers and pauses the queue; it does not delete remote data.")
                Text("This adapter targets Remote Vault Contract 1.0.0-draft.7, including authenticated media restore. The contract is still a draft; use a test endpoint only and keep production sync disabled until stable-v1 security and live-service acceptance are complete.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(hasCredential ? "A credential is stored in this device's Keychain." : "No Keychain credential is configured.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if !status.isEmpty {
                    Text(status).font(.footnote).foregroundStyle(isError ? .red : .secondary)
                }
            }
        }
        .navigationTitle("Remote Vault")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .task { refreshCredentialState() }
    }

    private var isSecureEndpoint: Bool {
        guard let url = URL(string: baseURLText.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return url.scheme == "https" && url.host != nil && url.user == nil && url.password == nil && url.query == nil && url.fragment == nil
    }

    private func setOptIn(_ enabled: Bool) {
        guard !isPausing else { return }
        guard enabled else {
            syncEnabled = false
            isPausing = true
            Task {
                await RemoteVaultSyncController.shared.pause()
                isPausing = false
            }
            status = "Remote Vault sync paused. In-flight part transfers are being cancelled; existing remote copies are unchanged."
            isError = false
            return
        }
        guard isSecureEndpoint, hasCredential else {
            syncEnabled = false
            status = "Enter an HTTPS server URL and save an access token before enabling sync."
            isError = true
            return
        }
        syncEnabled = true
        status = "Optional sync enabled. Existing local recordings are preserved."
        isError = false
    }

    private func saveCredentials() {
        guard isSecureEndpoint else {
            status = "Use a valid HTTPS server URL."
            isError = true
            return
        }
        do {
            baseURLText = baseURLText.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalizedToken.isEmpty else {
                status = "Enter a non-empty access token."
                isError = true
                return
            }
            try credentialStore.saveToken(normalizedToken)
            token = ""
            hasCredential = true
            status = "Credential saved to Keychain."
            isError = false
        } catch {
            status = "Keychain could not save the credential."
            isError = true
        }
    }

    private func refreshCredentialState() {
        do { hasCredential = try credentialStore.readToken() != nil }
        catch {
            hasCredential = false
            status = "Keychain credential could not be read."
            isError = true
        }
    }
}

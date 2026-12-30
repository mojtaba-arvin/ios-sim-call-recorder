import AVFoundation
import RemoteVaultClient
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Keeps a user-initiated import eligible for Apple's finite background
/// execution window. If the OS expires the lease or terminates the process,
/// foreground maintenance reconciles any remaining staging artifact.
@MainActor
private final class BackgroundExecutionLease {
    private var identifier: UIBackgroundTaskIdentifier = .invalid

    init(name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}

/// Tracks one asynchronous playback-file lookup and rejects stale results
/// after a newer request, deletion, retention cleanup or view teardown.
struct PlaybackRequestGate {
    struct Token: Equatable {
        let requestID: UUID
        let recordingID: UUID
    }

    private(set) var current: Token?

    mutating func begin(recordingID: UUID) -> Token {
        let token = Token(requestID: UUID(), recordingID: recordingID)
        current = token
        return token
    }

    func accepts(_ token: Token, availableRecordingIDs: Set<UUID>) -> Bool {
        current == token && availableRecordingIDs.contains(token.recordingID)
    }

    func isCurrent(_ token: Token) -> Bool {
        current == token
    }

    mutating func finish(_ token: Token) {
        guard current == token else { return }
        current = nil
    }

    mutating func invalidate(recordingIDs: Set<UUID>) {
        guard let current, recordingIDs.contains(current.recordingID) else { return }
        self.current = nil
    }

    mutating func invalidateMissing(from availableRecordingIDs: Set<UUID>) {
        guard let current, !availableRecordingIDs.contains(current.recordingID) else { return }
        self.current = nil
    }

    mutating func invalidateAll() {
        current = nil
    }
}

struct RecordingLibraryQuery {
    static func filterAndSort(
        _ recordings: [ImportedRecording],
        query: String,
        sortOrder: String
    ) -> [ImportedRecording] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = recordings.filter { recording in
            guard !normalizedQuery.isEmpty else { return true }
            let searchable = [
                recording.importedAt.formatted(date: .abbreviated, time: .shortened),
                formattedDuration(recording.durationSeconds),
                formattedSize(recording.byteCount),
                recording.fileExtension
            ].joined(separator: " ")
            return searchable.localizedCaseInsensitiveContains(normalizedQuery)
        }

        switch sortOrder {
        case "oldest":
            return stableSorted(filtered) { $0.importedAt < $1.importedAt }
        case "longest":
            return stableSorted(filtered) { $0.durationSeconds > $1.durationSeconds }
        case "largest":
            return stableSorted(filtered) { $0.byteCount > $1.byteCount }
        default:
            return stableSorted(filtered) { $0.importedAt > $1.importedAt }
        }
    }

    private static func stableSorted(
        _ values: [ImportedRecording],
        by areInIncreasingOrder: (ImportedRecording, ImportedRecording) -> Bool
    ) -> [ImportedRecording] {
        values.sorted { lhs, rhs in
            if areInIncreasingOrder(lhs, rhs) { return true }
            if areInIncreasingOrder(rhs, lhs) { return false }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private static func formattedDuration(_ duration: Double) -> String {
        let totalSeconds = max(0, Int(duration))
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private static func formattedSize(_ byteCount: Int64) -> String {
        String(format: "%.1f MB", Double(byteCount) / 1_048_576)
    }
}

struct RecordingLibraryView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("recordingRetentionDays") private var retentionDays = 0
    @AppStorage("recordingSortOrder") private var recordingSortOrder = "newest"
    @State private var searchText = ""
    @State private var isImporterPresented = false
    @State private var isRemoteVaultSettingsPresented = false
    @State private var isGhifAccountSettingsPresented = false
    @State private var isRemoteVaultRestorePresented = false
    @AppStorage("remoteVault.syncEnabled") private var remoteVaultSyncEnabled = false
    @State private var isImporting = false
    @State private var recordings: [ImportedRecording] = []
    @State private var player: AVPlayer?
    @State private var playingRecordingID: UUID?
    @State private var isPlaying = false
    @State private var playbackCurrentTime = 0.0
    @State private var playbackDuration = 0.0
    @State private var isSeeking = false
    @State private var periodicTimeObserver: Any?
    @State private var playbackRequestGate = PlaybackRequestGate()
    @State private var shareRequestID = UUID()
    @State private var sharedRecordingID: UUID?
    @State private var sharedRecordingURL: URL?
    @State private var isShareSheetPresented = false
    @State private var statusMessage = "Import an audio file exported from Phone, Notes, or an external recorder."
    @State private var isError = false

    private let importService = RecordingImportService()

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "waveform")
                    .font(.system(size: 42, weight: .regular))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                Text("Call Recordings")
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                Text(isError ? "Error: \(statusMessage)" : statusMessage)
                    .multilineTextAlignment(.center)
                    .foregroundColor(isError ? .red : .secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(isError ? "Error: \(statusMessage)" : statusMessage)
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityIdentifier("library.status")

                Button {
                    isImporterPresented = true
                } label: {
                    Label("Import Audio File", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityHint("Opens the file picker so you can select an audio recording you exported.")
                .accessibilityIdentifier("library.importButton")
                .disabled(isImporting)

                if isImporting {
                    ProgressView("Validating and importing…")
                        .accessibilityLabel("Importing recording")
                        .accessibilityValue("Validating and copying the selected audio file")
                        .accessibilityIdentifier("library.importProgress")
                }

                if recordings.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.title)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text("No recordings yet")
                            .font(.headline)
                        Text("Select an audio file to add it to your library.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    List {
                        Section("Imported recordings") {
                            ForEach(displayedRecordings) { recording in
                                HStack(spacing: 12) {
                                    Image(systemName: "waveform")
                                        .foregroundStyle(.tint)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Recording")
                                            .font(.body.weight(.medium))
                                        Text(recording.importedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text("\(formattedDuration(recording.durationSeconds)) · \(formattedSize(recording.byteCount))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(recordingAccessibilitySummary(recording))
                                    .accessibilityIdentifier("library.recordingSummary")
                                    Spacer(minLength: 8)
                                    Button {
                                        shareRecording(recording)
                                    } label: {
                                        Image(systemName: "square.and.arrow.up")
                                            .frame(width: 36, height: 36)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Share \(recordingAccessibilityDate(recording))")
                                    .accessibilityIdentifier("library.shareButton")

                                    Button {
                                        togglePlayback(for: recording)
                                    } label: {
                                        Image(systemName: playingRecordingID == recording.id && isPlaying ? "pause.fill" : "play.fill")
                                            .frame(width: 36, height: 36)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(playingRecordingID == recording.id && isPlaying ? "Pause \(recordingAccessibilityDate(recording))" : "Play \(recordingAccessibilityDate(recording))")
                                    .accessibilityIdentifier("library.recordingPlaybackButton")
                                }
                            }
                            .onDelete { offsets in
                                deleteRecordings(ids: offsets.map { displayedRecordings[$0].id })
                            }
                        }
                    }
                    .listStyle(.plain)
                }

                if playingRecordingID != nil {
                    playbackControls
                }

                VStack(spacing: 4) {
                    Text("Files are imported only after you select them. The app does not access Phone or Notes private data.")
                    Text(retentionDescription)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            .padding()
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Date, duration, size, or format")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("Remote Vault Settings") { isRemoteVaultSettingsPresented = true }
                        if AppBrandConfiguration.isGhif {
                            Button("Ghif Account & Telemetry") { isGhifAccountSettingsPresented = true }
                        }
                        Button("Restore from Remote Vault") { isRemoteVaultRestorePresented = true }
                        Picker("Sort recordings", selection: $recordingSortOrder) {
                            Text("Newest first").tag("newest")
                            Text("Oldest first").tag("oldest")
                            Text("Longest first").tag("longest")
                            Text("Largest first").tag("largest")
                        }
                        Picker("Automatically delete recordings", selection: $retentionDays) {
                            Text("Never").tag(0)
                            Text("After 30 days").tag(30)
                            Text("After 90 days").tag(90)
                            Text("After 1 year").tag(365)
                        }
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Recording retention settings")
                    .accessibilityIdentifier("library.retentionSettingsButton")
                }
            }
            .fileImporter(
                isPresented: $isImporterPresented,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: true,
                onCompletion: handleImportSelection
            )
            .sheet(isPresented: $isRemoteVaultSettingsPresented) {
                NavigationStack { RemoteVaultSettingsView() }
            }
            .sheet(isPresented: $isGhifAccountSettingsPresented) {
                NavigationStack { GhifAccountSettingsView() }
            }
            .sheet(isPresented: $isRemoteVaultRestorePresented) {
                NavigationStack {
                    RemoteVaultRestoreView(importService: importService) { restored in
                        recordings.insert(restored, at: 0)
                        statusMessage = "Remote backup restored to the local library. The remote copy and other local recordings were preserved."
                        isError = false
                        announceStatus(statusMessage)
                    }
                }
            }
            .sheet(isPresented: $isShareSheetPresented, onDismiss: {
                shareRequestID = UUID()
                sharedRecordingID = nil
                sharedRecordingURL = nil
            }) {
                if let sharedRecordingURL {
                    ActivityView(activityItems: [sharedRecordingURL])
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notification in
                guard
                    let currentItem = player?.currentItem,
                    let finishedItem = notification.object as? AVPlayerItem,
                    finishedItem === currentItem
                else {
                    return
                }
                player?.pause()
                player?.seek(to: .zero)
                playbackCurrentTime = 0
                isPlaying = false
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
                handleAudioInterruption(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { notification in
                handleAudioRouteChange(notification)
            }
            .task {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
                    await prepareUITestVault()
                    return
                }
                #endif
                await processSharedImports()
                _ = await refreshRecordings()
                if remoteVaultSyncEnabled { await RemoteVaultSyncController.shared.resumePending() }
            }
            .onChange(of: scenePhase) { phase in
                guard phase == .active else { return }
                Task { await GhifTelemetryAppServices.flushIfOptedIn(sceneIsActive: true) }
                // Reconcile the private Share Extension inbox before catalog maintenance.
                Task {
                    await processSharedImports()
                    _ = await refreshRecordings()
                    if remoteVaultSyncEnabled { await RemoteVaultSyncController.shared.resumePending() }
                }
            }
            .onChange(of: remoteVaultSyncEnabled) { enabled in
                guard enabled else { return }
                Task { await RemoteVaultSyncController.shared.resumePending() }
            }
            .onChange(of: retentionDays) { _ in
                Task {
                    guard await refreshRecordings() else { return }
                    statusMessage = retentionDays == 0
                        ? "Automatic deletion is off. Recordings will be kept until you delete them."
                        : "Retention updated. Recordings older than \(retentionDays) days were removed."
                    isError = false
                }
            }
            .task { await GhifTelemetryAppServices.flushIfOptedIn(sceneIsActive: scenePhase == .active) }
            .onDisappear {
                stopPlayback()
            }
        }
        .modifier(AccessibilityUITestDynamicType(
            enabled: ProcessInfo.processInfo.arguments.contains("--ui-testing-accessibility-size")
        ))
    }

    private var playbackControls: some View {
        VStack(spacing: 8) {
            Slider(
                value: $playbackCurrentTime,
                in: 0...max(playbackDuration, 1),
                onEditingChanged: { editing in
                    isSeeking = editing
                    if !editing {
                        seekToCurrentPosition()
                    }
                }
            )
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(formattedDuration(playbackCurrentTime)) of \(formattedDuration(playbackDuration))")
            .accessibilityHint("Adjust to move to a different position in the recording.")

            HStack {
                Text(formattedDuration(playbackCurrentTime))
                    .accessibilityLabel("Elapsed time")
                Spacer()
                Button {
                    toggleCurrentPlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(isPlaying ? "Pause playback" : "Resume playback")
                .accessibilityIdentifier("library.playbackToggleButton")
                Spacer()
                Text(formattedDuration(playbackDuration))
                    .accessibilityLabel("Total duration")
            }
            .font(.caption.monospacedDigit())
        }
        .padding(.horizontal, 4)
    }

    private var retentionDescription: String {
        retentionDays == 0
            ? "Retention: keep recordings until you delete them."
            : "Retention: automatically delete recordings after \(retentionDays) days."
    }

    @MainActor
    private func handleImportSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            if isImportPickerCancellation(error) {
                statusMessage = "Import cancelled."
                isError = false
                announceStatus(statusMessage)
            } else {
                statusMessage = error.localizedDescription
                isError = true
                announceStatus(statusMessage, isError: true)
            }
        case .success(let urls):
            guard !urls.isEmpty else { return }
            isImporting = true
            isError = false
            announceStatus("Import started for \(urls.count) audio files.")
            let backgroundLease = BackgroundExecutionLease(name: "RecordingBatchImport")
            Task { @MainActor in
                defer {
                    backgroundLease.end()
                    isImporting = false
                }

                var importedCount = 0
                var duplicateCount = 0
                var failures: [ImportFileFailure] = []

                for (index, url) in urls.enumerated() {
                    announceStatus("Validating file \(index + 1) of \(urls.count).")
                    do {
                        let recording = try await importService.importRecording(
                            from: url,
                            source: .filesApp
                        )
                        recordings.insert(recording, at: 0)
                        importedCount += 1
                        await scheduleRemoteVaultSync(for: recording)
                    } catch RecordingImportServiceError.duplicateRecording {
                        duplicateCount += 1
                    } catch {
                        failures.append(ImportFileFailure(
                            fileName: url.lastPathComponent,
                            message: error.localizedDescription
                        ))
                    }
                }

                let report = ImportBatchReport(
                    importedCount: importedCount,
                    duplicateCount: duplicateCount,
                    failures: failures
                )
                statusMessage = report.statusMessage
                isError = report.isError
                announceStatus(statusMessage, isError: isError)
            }
        }
    }


    #if DEBUG
    /// Synthetic-only fixture setup for UI tests. It is reachable only from a Debug
    /// launch explicitly carrying --ui-testing and clears this app's private vault.
    @MainActor
    private func prepareUITestVault() async {
        let fileManager = FileManager.default
        UserDefaults.standard.removeObject(forKey: "recordingRetentionDays")
        UserDefaults.standard.removeObject(forKey: "recordingSortOrder")
        if let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first {
            try? fileManager.removeItem(
                at: applicationSupport.appendingPathComponent("CallRecorder", isDirectory: true)
            )
        }

        if ProcessInfo.processInfo.arguments.contains("--ui-testing-seed-recording") {
            var fixtureDurations: [UInt32] = [12, 1]
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-seed-long-recording") {
                fixtureDurations.append(120)
            }
            for duration in fixtureDurations {
                let fixtureURL = fileManager.temporaryDirectory
                    .appendingPathComponent("call-recorder-ui-fixture-\(UUID().uuidString).wav")
                do {
                    try makeUITestWAV(durationSeconds: duration).write(to: fixtureURL, options: .atomic)
                    _ = try await importService.importRecording(from: fixtureURL, source: .filesApp)
                    try? await Task.sleep(nanoseconds: 1_100_000_000)
                } catch {
                    statusMessage = "UI test fixture setup failed: \(error.localizedDescription)"
                    isError = true
                }
                try? fileManager.removeItem(at: fixtureURL)
            }
        }
        _ = await refreshRecordings()
    }

    private func makeUITestWAV(durationSeconds: UInt32) -> Data {
        let sampleRate: UInt32 = 8_000
        let sampleCount: UInt32 = sampleRate * durationSeconds
        let sampleBytes = sampleCount * 2
        var data = Data()
        func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        appendLE(UInt32(36) + sampleBytes, to: &data)
        data.append(contentsOf: "WAVEfmt ".utf8)
        appendLE(UInt32(16), to: &data)
        appendLE(UInt16(1), to: &data)
        appendLE(UInt16(1), to: &data)
        appendLE(sampleRate, to: &data)
        appendLE(sampleRate * 2, to: &data)
        appendLE(UInt16(2), to: &data)
        appendLE(UInt16(16), to: &data)
        data.append(contentsOf: "data".utf8)
        appendLE(sampleBytes, to: &data)
        data.append(contentsOf: repeatElement(UInt8(0), count: Int(sampleBytes)))
        return data
    }
    #endif

    private func togglePlayback(for recording: ImportedRecording) {
        if playingRecordingID == recording.id {
            toggleCurrentPlayback()
            return
        }

        let request = playbackRequestGate.begin(recordingID: recording.id)
        Task {
            do {
                let url = try await importService.playbackURL(for: recording.id)
                let availableIDs = Set(recordings.map(\.id))
                guard playbackRequestGate.accepts(request, availableRecordingIDs: availableIDs) else { return }
                playbackRequestGate.finish(request)
                stopPlayback()
                let nextPlayer = AVPlayer(url: url)
                player = nextPlayer
                playingRecordingID = recording.id
                playbackCurrentTime = 0
                playbackDuration = recording.durationSeconds
                isPlaying = true
                installPeriodicTimeObserver(on: nextPlayer)
                nextPlayer.play()
                statusMessage = "Playing selected recording. Check that both sides of the conversation are audible."
                isError = false
            } catch {
                guard playbackRequestGate.isCurrent(request) else { return }
                playbackRequestGate.finish(request)
                statusMessage = error.localizedDescription
                isError = true
                stopPlayback()
            }
        }
    }

    private func toggleCurrentPlayback() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    private func installPeriodicTimeObserver(on player: AVPlayer) {
        removePeriodicTimeObserver()
        periodicTimeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { time in
            guard !isSeeking else { return }
            let seconds = time.seconds
            guard seconds.isFinite else { return }
            playbackCurrentTime = min(max(seconds, 0), playbackDuration)
        }
    }

    private func removePeriodicTimeObserver() {
        guard let periodicTimeObserver, let player else {
            periodicTimeObserver = nil
            return
        }
        player.removeTimeObserver(periodicTimeObserver)
        self.periodicTimeObserver = nil
    }

    private func seekToCurrentPosition() {
        guard let player, playbackDuration > 0 else { return }
        let target = min(max(playbackCurrentTime, 0), playbackDuration)
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    private func stopPlayback() {
        playbackRequestGate.invalidateAll()
        player?.pause()
        removePeriodicTimeObserver()
        player = nil
        playingRecordingID = nil
        isPlaying = false
        playbackCurrentTime = 0
        playbackDuration = 0
        isSeeking = false
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard
            let userInfo = notification.userInfo,
            let rawType = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: rawType)
        else {
            return
        }

        switch type {
        case .began:
            player?.pause()
            isPlaying = false
            statusMessage = "Playback paused because another app or system service interrupted audio. Resume when ready."
            isError = false
        case .ended:
            // Do not resume automatically: the user explicitly chooses when audio starts again.
            isPlaying = false
            statusMessage = "Audio is available again. Press play to resume the recording."
            isError = false
        @unknown default:
            player?.pause()
            isPlaying = false
        }
    }

    private func handleAudioRouteChange(_ notification: Notification) {
        guard
            let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
            let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
        else {
            return
        }

        if reason == .oldDeviceUnavailable {
            // Avoid unexpectedly routing a private recording to the speaker when
            // headphones or another private output are disconnected.
            player?.pause()
            isPlaying = false
            statusMessage = "Playback paused because the audio output was disconnected. Press play to continue."
            isError = false
        }
    }

    private func shareRecording(_ recording: ImportedRecording) {
        let requestID = UUID()
        shareRequestID = requestID
        Task {
            do {
                let url = try await importService.playbackURL(for: recording.id)
                guard shareRequestID == requestID,
                      recordings.contains(where: { $0.id == recording.id }) else {
                    return
                }
                sharedRecordingID = recording.id
                sharedRecordingURL = url
                isShareSheetPresented = true
                statusMessage = "Choose an app or destination to export this recording."
                isError = false
            } catch {
                guard shareRequestID == requestID else { return }
                statusMessage = error.localizedDescription
                isError = true
            }
        }
    }

    private func processSharedImports() async {
        // App activation and the initial task can overlap. Serialize inbox
        // consumption so one manifest cannot be imported/removed twice.
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }

        guard let inbox = try? ShareImportInbox.appGroup() else { return }

        do {
            let pendingItems = try inbox.pendingItems()
            guard !pendingItems.isEmpty else { return }

            var importedCount = 0
            var duplicateCount = 0
            var failures: [ImportFileFailure] = []

            for item in pendingItems {
                do {
                    let recording = try await importService.importRecording(
                        from: inbox.fileURL(for: item),
                        source: .shareSheet
                    )
                    recordings.insert(recording, at: 0)
                    importedCount += 1
                    await scheduleRemoteVaultSync(for: recording)
                    inbox.remove(item)
                } catch RecordingImportServiceError.duplicateRecording {
                    duplicateCount += 1
                    inbox.remove(item)
                } catch {
                    // Preserve the staged original on storage/provider/transient
                    // failures; the next activation can retry without data loss.
                    failures.append(ImportFileFailure(
                        fileName: "Shared audio file (\(item.fileExtension.uppercased()))",
                        message: error.localizedDescription
                    ))
                }
            }

            let report = ImportBatchReport(
                importedCount: importedCount,
                duplicateCount: duplicateCount,
                failures: failures
            )
            statusMessage = report.statusMessage
            if !failures.isEmpty {
                statusMessage += " Failed shared items were kept in the private inbox for retry."
            }
            isError = report.isError
            announceStatus(statusMessage, isError: isError)
        } catch {
            statusMessage = "Could not read the shared audio import queue: \(error.localizedDescription)"
            isError = true
            announceStatus(statusMessage, isError: true)
        }
    }

    @MainActor
    private func scheduleRemoteVaultSync(for recording: ImportedRecording) async {
        guard remoteVaultSyncEnabled else { return }
        do {
            let fileURL = try await importService.localFileURL(for: recording)
            try await RemoteVaultSyncController.shared.enqueue(recording: recording, fileURL: fileURL)
        } catch {
            // Local import remains successful and the original stays in the library.
            statusMessage = "Recording imported locally. Remote Vault could not queue the backup; the local original was preserved."
            isError = false
            announceStatus(statusMessage)
        }
    }

    @discardableResult
    private func refreshRecordings() async -> Bool {
        do {
            let updatedRecordings = try await importService.recordings(retentionDays: retentionDays)
            await RemoteVaultSyncController.shared.reconcile(localRecordingIDs: Set(updatedRecordings.map(\.id)))
            recordings = updatedRecordings
            playbackRequestGate.invalidateMissing(from: Set(updatedRecordings.map(\.id)))
            if let playingRecordingID,
               !updatedRecordings.contains(where: { $0.id == playingRecordingID }) {
                stopPlayback()
            }
            if let sharedRecordingID,
               !updatedRecordings.contains(where: { $0.id == sharedRecordingID }) {
                shareRequestID = UUID()
                isShareSheetPresented = false
                self.sharedRecordingID = nil
                sharedRecordingURL = nil
            }
            return true
        } catch {
            statusMessage = error.localizedDescription
            isError = true
            return false
        }
    }

    private func deleteRecordings(ids: [UUID]) {
        // Invalidate any in-flight file lookup before deleting from storage.
        shareRequestID = UUID()
        playbackRequestGate.invalidate(recordingIDs: Set(ids))
        if let playingRecordingID, ids.contains(playingRecordingID) {
            stopPlayback()
        }
        if let sharedRecordingID, ids.contains(sharedRecordingID) {
            isShareSheetPresented = false
            self.sharedRecordingID = nil
            sharedRecordingURL = nil
        }
        Task {
            do {
                for id in ids {
                    try await importService.deleteRecording(id: id)
                }
                guard await refreshRecordings() else { return }
                statusMessage = "Selected recording(s) deleted."
                isError = false
            } catch {
                statusMessage = "A recording could not be deleted."
                isError = true
            }
        }
    }


    private var displayedRecordings: [ImportedRecording] {
        RecordingLibraryQuery.filterAndSort(
            recordings,
            query: searchText,
            sortOrder: recordingSortOrder
        )
    }

    private func announceStatus(_ message: String, isError: Bool = false) {
        statusMessage = message
        DispatchQueue.main.async {
            guard UIAccessibility.isVoiceOverRunning else { return }
            UIAccessibility.post(
                notification: .announcement,
                argument: isError ? "Error. \(message)" : message
            )
        }
    }

    private func recordingAccessibilityDate(_ recording: ImportedRecording) -> String {
        "recording from \(recording.importedAt.formatted(date: .abbreviated, time: .shortened))"
    }

    private func recordingAccessibilitySummary(_ recording: ImportedRecording) -> String {
        "\(recordingAccessibilityDate(recording)), duration \(formattedDuration(recording.durationSeconds)), size \(formattedSize(recording.byteCount))"
    }

    private func formattedDuration(_ duration: Double) -> String {
        let totalSeconds = max(0, Int(duration))
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private func formattedSize(_ byteCount: Int64) -> String {
        String(format: "%.1f MB", Double(byteCount) / 1_048_576)
    }
}

private struct AccessibilityUITestDynamicType: ViewModifier {
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.environment(\.dynamicTypeSize, .accessibility5)
        } else {
            content
        }
    }
}

private struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: activityItems,
            applicationActivities: nil
        )
    }

    func updateUIViewController(
        _ controller: UIActivityViewController,
        context: Context
    ) {}
}


private struct RemoteVaultRestoreView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var backups: [RemoteVaultBackup] = []
    @State private var isLoading = true
    @State private var restoringID: String?
    @State private var status = ""
    @State private var isError = false

    let importService: RecordingImportService
    let onImported: (ImportedRecording) -> Void

    var body: some View {
        List {
            if isLoading {
                ProgressView("Loading verified remote backups…")
            } else if backups.isEmpty {
                Text("No completed remote backups are available for this device.")
                    .foregroundStyle(.secondary)
            } else {
                Section("Completed remote backups") {
                    ForEach(backups) { backup in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Remote recording")
                                    .font(.body.weight(.medium))
                                Text("\(formattedSize(backup.byteCount)) · \(backup.contentType ?? "audio")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(restoringID == backup.id ? "Restoring…" : "Restore") {
                                Task { await restore(backup) }
                            }
                            .disabled(restoringID != nil)
                        }
                    }
                }
            }
            if !status.isEmpty {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(isError ? .red : .secondary)
            }
        }
        .navigationTitle("Restore Remote Backup")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task { await loadBackups() }
    }

    @MainActor
    private func loadBackups() async {
        isLoading = true
        defer { isLoading = false }
        do {
            backups = try await RemoteVaultSyncController.shared.completedBackups()
        } catch {
            status = "Remote backups are unavailable. Enable Remote Vault sync and verify the endpoint and Keychain credential."
            isError = true
        }
    }

    @MainActor
    private func restore(_ backup: RemoteVaultBackup) async {
        restoringID = backup.id
        defer { restoringID = nil }
        var downloadedURL: URL?
        do {
            let url = try await RemoteVaultSyncController.shared.restore(
                recordingID: backup.recordingID,
                contentType: backup.contentType
            )
            downloadedURL = url
            let imported = try await importService.importRecording(from: url, source: .other)
            onImported(imported)
            try? FileManager.default.removeItem(at: url)
            status = "Restore completed and passed local audio validation."
            isError = false
        } catch {
            if let downloadedURL {
                // Keep a failed partial download and its resume metadata for a safe retry.
                if FileManager.default.fileExists(atPath: downloadedURL.path) {
                    try? FileManager.default.removeItem(at: downloadedURL)
                }
            }
            status = "Restore failed. The local library was not changed; retry after checking storage, credentials and network access."
            isError = true
        }
    }

    private func formattedSize(_ byteCount: Int64) -> String {
        String(format: "%.1f MB", Double(byteCount) / 1_048_576)
    }
}

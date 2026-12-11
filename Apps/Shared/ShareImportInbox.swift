import Foundation
import CallRecorderCore

struct ShareImportInboxItem: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let fileExtension: String

    var fileName: String {
        "\(id.uuidString).\(fileExtension)"
    }
}

enum ShareImportInboxError: LocalizedError {
    case unavailable
    case unsupportedAudio
    case invalidFileSize

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "The shared import location is unavailable."
        case .unsupportedAudio:
            return "Choose an M4A, MP3, WAV, CAF, or AIFF audio file."
        case .invalidFileSize:
            return "The shared audio file is empty or exceeds the 500 MiB import limit."
        }
    }
}

/// A private, app-group handoff queue. The extension only stages a user-selected
/// file; the containing app remains the sole owner of media validation and catalog writes.
struct ShareImportInbox {
    static func appGroupIdentifier(infoDictionary: [String: Any]) -> String? {
        guard let value = infoDictionary["APP_GROUP_IDENTIFIER"] as? String else { return nil }
        let identifier = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard identifier.range(of: #"^group\\.[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil,
              !identifier.contains("$(") else { return nil }
        return identifier
    }

    private let rootURL: URL
    private let protectFiles: Bool
    private let fileManager = FileManager.default

    init(containerURL: URL, protectFiles: Bool = true) {
        rootURL = containerURL.appendingPathComponent("IncomingShares", isDirectory: true)
        self.protectFiles = protectFiles
    }

    static func appGroup(bundle: Bundle = .main) throws -> ShareImportInbox {
        guard let identifier = appGroupIdentifier(infoDictionary: bundle.infoDictionary ?? [:]),
              let containerURL = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: identifier
              ) else {
            throw ShareImportInboxError.unavailable
        }
        return ShareImportInbox(containerURL: containerURL)
    }

    @discardableResult
    func enqueue(from sourceURL: URL, suggestedFileName: String? = nil) throws -> ShareImportInboxItem {
        let suggestedExtension = suggestedFileName.map {
            URL(fileURLWithPath: $0).pathExtension.lowercased()
        } ?? ""
        let fileExtension = (sourceURL.pathExtension.isEmpty ? suggestedExtension : sourceURL.pathExtension)
            .lowercased()

        guard RecordingAudioContainer(rawValue: fileExtension) != nil else {
            throw ShareImportInboxError.unsupportedAudio
        }

        let attributes = try fileManager.attributesOfItem(atPath: sourceURL.path)
        guard let fileType = attributes[.type] as? FileAttributeType,
              fileType == .typeRegular,
              let byteCount = (attributes[.size] as? NSNumber)?.int64Value,
              byteCount > 0,
              byteCount <= RecordingImportValidator.maximumFileSizeBytes else {
            throw ShareImportInboxError.invalidFileSize
        }

        try ensureDirectory()
        let item = ShareImportInboxItem(id: UUID(), fileExtension: fileExtension)
        let destinationURL = fileURL(for: item)
        let manifestURL = manifestURL(for: item)

        do {
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
            if protectFiles {
                try fileManager.setAttributes(
                    [.protectionKey: FileProtectionType.complete],
                    ofItemAtPath: destinationURL.path
                )
            }
            let manifest = try JSONEncoder().encode(item)
            try manifest.write(to: manifestURL, options: .atomic)
            if protectFiles {
                try fileManager.setAttributes(
                    [.protectionKey: FileProtectionType.complete],
                    ofItemAtPath: manifestURL.path
                )
            }
            return item
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            try? fileManager.removeItem(at: manifestURL)
            throw error
        }
    }

    func pendingItems() throws -> [ShareImportInboxItem] {
        try ensureDirectory()
        let contents = try fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        var pending: [ShareImportInboxItem] = []

        for manifestURL in contents where manifestURL.pathExtension == "json" {
            do {
                let item = try JSONDecoder().decode(
                    ShareImportInboxItem.self,
                    from: Data(contentsOf: manifestURL)
                )
                guard RecordingAudioContainer(rawValue: item.fileExtension) != nil,
                      fileManager.fileExists(atPath: fileURL(for: item).path) else {
                    try? fileManager.removeItem(at: manifestURL)
                    continue
                }
                pending.append(item)
            } catch {
                try? fileManager.removeItem(at: manifestURL)
            }
        }

        let referencedFiles = Set(pending.map(\.fileName))
        for url in contents where url.pathExtension != "json" {
            if RecordingAudioContainer(rawValue: url.pathExtension.lowercased()) != nil,
               !referencedFiles.contains(url.lastPathComponent) {
                // A process termination between copying bytes and writing the
                // atomic manifest must not leave an orphaned shared-container file.
                try? fileManager.removeItem(at: url)
            }
        }

        return pending.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    func fileURL(for item: ShareImportInboxItem) -> URL {
        rootURL.appendingPathComponent(item.fileName, isDirectory: false)
    }

    func remove(_ item: ShareImportInboxItem) {
        try? fileManager.removeItem(at: fileURL(for: item))
        try? fileManager.removeItem(at: manifestURL(for: item))
    }

    private func manifestURL(for item: ShareImportInboxItem) -> URL {
        rootURL.appendingPathComponent(item.id.uuidString).appendingPathExtension("json")
    }

    private func ensureDirectory() throws {
        try fileManager.createDirectory(
            at: rootURL,
            withIntermediateDirectories: true
        )
        guard protectFiles else { return }
        try fileManager.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: rootURL.path
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var directory = rootURL
        try directory.setResourceValues(values)
    }
}

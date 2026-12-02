import Foundation

/// A transient per-file import failure. File names are shown only in the current
/// result message and are never written to the recording catalog.
struct ImportFileFailure: Equatable, Sendable {
    let fileName: String
    let message: String
}

/// Builds an accessible batch result without collapsing distinct file failures.
struct ImportBatchReport: Equatable, Sendable {
    let importedCount: Int
    let duplicateCount: Int
    let failures: [ImportFileFailure]

    var isError: Bool { !failures.isEmpty }

    var statusMessage: String {
        var summary = "Imported \(importedCount) recording(s)."
        if duplicateCount > 0 {
            summary += " Skipped \(duplicateCount) duplicate(s)."
        }
        if !failures.isEmpty {
            summary += " \(failures.count) file(s) could not be imported."
            summary += "\n" + failures.map { "\($0.fileName): \($0.message)" }
                .joined(separator: "\n")
        } else if importedCount == 0 && duplicateCount > 0 {
            summary = "No new recordings imported. All selected files were already in your library."
        }
        return summary
    }
}

/// SwiftUI's Files importer can report user cancellation through either the
/// Swift concurrency cancellation type or Foundation's user-cancelled error.
func isImportPickerCancellation(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    let value = error as NSError
    return value.domain == NSCocoaErrorDomain && value.code == CocoaError.Code.userCancelled.rawValue
}

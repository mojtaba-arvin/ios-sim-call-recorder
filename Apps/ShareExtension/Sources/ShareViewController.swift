import Foundation
import Social
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: SLComposeServiceViewController {
    override func isContentValid() -> Bool {
        true
    }

    override func didSelectPost() {
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let providers = items.flatMap { $0.attachments ?? [] }

        // Accept one selected item with any number of audio-compatible provider
        // representations; reject multi-file and mixed-type shares explicitly.
        let supportedAudioTypes = ["m4a", "mp3", "wav", "caf", "aiff"]
            .compactMap { UTType(filenameExtension: $0) }
        guard providers.count == 1, let provider = providers.first,
              let typeIdentifier = provider.registeredTypeIdentifiers.first(where: { identifier in
                  guard let providedType = UTType(identifier) else { return false }
                  return supportedAudioTypes.contains {
                      providedType == $0 || providedType.conforms(to: $0)
                  }
              }) else {
            extensionContext?.cancelRequest(withError: ShareImportInboxError.unsupportedAudio)
            return
        }

        let suggestedName = provider.suggestedName
        provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { [weak self] url, error in
            guard let self else { return }
            guard error == nil, let url else {
                let failure = error ?? ShareImportInboxError.unavailable
                DispatchQueue.main.async {
                    self.extensionContext?.cancelRequest(withError: failure)
                }
                return
            }

            do {
                let inbox = try ShareImportInbox.appGroup()
                try inbox.enqueue(from: url, suggestedFileName: suggestedName)
                DispatchQueue.main.async {
                    self.extensionContext?.completeRequest(returningItems: nil)
                }
            } catch {
                DispatchQueue.main.async {
                    self.extensionContext?.cancelRequest(withError: error)
                }
            }
        }
    }

    override func configurationItems() -> [Any]! {
        []
    }
}

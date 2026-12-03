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
        let audioProviders = providers.filter { provider in
            provider.registeredTypeIdentifiers.contains { identifier in
                UTType(identifier)?.conforms(to: .audio) == true
            }
        }

        guard audioProviders.count == 1, let provider = audioProviders.first,
              let typeIdentifier = provider.registeredTypeIdentifiers.first(where: {
                  UTType($0)?.conforms(to: .audio) == true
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

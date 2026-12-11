import RemoteVaultClient
import UIKit

final class RemoteVaultAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == RemoteVaultAppServices.backgroundSessionIdentifier else {
            completionHandler()
            return
        }
        RemoteVaultAppServices.backgroundUploader.handleEvents(completionHandler: completionHandler)
    }
}

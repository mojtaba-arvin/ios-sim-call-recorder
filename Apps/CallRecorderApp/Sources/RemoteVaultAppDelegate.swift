import RemoteVaultClient
import UIKit

final class RemoteVaultAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == "com.mojtabaarvin.callrecorder.remote-vault.uploads" else {
            completionHandler()
            return
        }
        BackgroundURLSessionUploader.shared.handleEvents(completionHandler: completionHandler)
    }
}

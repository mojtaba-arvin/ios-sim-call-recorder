import SwiftUI
import UIKit

@main
struct CallRecorderApp: App {
    @UIApplicationDelegateAdaptor(RemoteVaultAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { RecordingLibraryView().tint(AppBrandConfiguration.tintColor) }
    }
}

import SwiftUI
import WatchLinkCore

@main
struct WatchLinkApp: App {
    @UIApplicationDelegateAdaptor(WatchCameraNotifications.self) private var cameraNotifications
    @StateObject private var model = WatchLinkModel()

    var body: some Scene {
        WindowGroup {
            WatchLinkContentView(model: model, service: model.service)
                .modifier(WatchCameraPresentation())
        }
    }
}

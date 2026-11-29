import AVFoundation
import Photos
import SwiftUI
import UserNotifications

final class WatchCameraNotifications: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion(notification.request.identifier == WatchCamera.notice ? [.banner, .list, .sound] : [])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completion: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        Task { @MainActor in
            if response.notification.request.identifier == WatchCamera.notice,
               response.actionIdentifier == UNNotificationDefaultActionIdentifier,
               let key = info["session"] as? String {
                WatchCamera.shared.accept(key)
            }
            completion()
        }
    }
}

struct CameraInvitation: Codable, Identifiable {
    let id: UUID
    let peer: UUID
    let expires: Date
}

@MainActor
final class WatchCamera: ObservableObject {
    static let shared = WatchCamera()
    nonisolated static let notice = "watch.camera.invitation"
    @Published var active: CameraInvitation?
    @Published private(set) var status = ""
    @Published private(set) var setupText = ""
    let engine = CameraEngine()
    private let store = UserDefaults.standard
    private var ready = false
    private var taking = false
    private var lastShot: UUID?
    private var lastResult = ""
    private var lastPoll = Date()
    private var timeout: Task<Void, Never>?
    private var pending: CameraInvitation? {
        get { store.data(forKey: Self.notice).flatMap { try? JSONDecoder().decode(CameraInvitation.self, from: $0) } }
        set { store.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.notice) }
    }

    func setupNotifications() async {
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert,.sound])) == true
        setupText = ok ? "手錶相機通知已開啟" : "請在 iPhone 設定允許工具箱通知"
    }

    func command(_ op: String, id: UUID, shot: UUID?, peer: UUID, link: PeripheralService) {
        func reply(_ text: String) {
            link.sendCamera(["t":"camera","id":id.uuidString,"status":text], to: peer)
        }
        if op == "open" {
            guard active == nil else { reply("相機已開啟"); return }
            let invitation = CameraInvitation(id: id, peer: peer, expires: Date().addingTimeInterval(120))
            pending = invitation
            Task {
                let center = UNUserNotificationCenter.current()
                let settings = await center.notificationSettings()
                guard pending?.id == id else { return }
                guard [.authorized,.provisional,.ephemeral].contains(settings.authorizationStatus) else {
                    reply("請先在工具箱「手錶連結」開啟相機通知"); return
                }
                let content = UNMutableNotificationContent()
                content.title = "開啟手錶相機"
                content.body = "點一下，解鎖後在工具箱取景。"
                content.sound = .default
                content.userInfo = ["session":id.uuidString]
                do {
                    try await center.add(UNNotificationRequest(identifier: Self.notice, content: content, trigger: nil))
                    reply("請點 iPhone 的相機通知")
                } catch { reply("手機無法顯示通知") }
            }
            return
        }
        if op == "close", pending?.id == id, pending?.peer == peer { clearNotice() }
        guard active?.id == id, active?.peer == peer else {
            if op == "frame" {
                if pending?.id == id && pending?.peer == peer {
                    Task {
                        let auth = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                        reply(auth == .denied || auth == .notDetermined ? "請在工具箱開啟相機通知" : "請點 iPhone 的相機通知")
                    }
                } else { reply("尚未開啟取景") }
            }
            return
        }
        lastPoll = Date()
        if op == "close" { finish(); return }
        guard ready, UIApplication.shared.applicationState == .active else { reply(status); return }
        if op == "frame" {
            engine.nextFrame { [weak self] jpeg in
                Task { @MainActor in
                    guard let self, self.active?.id == id, self.ready,
                          UIApplication.shared.applicationState == .active else { return }
                    var packet = ["t":"camera","id":id.uuidString,"status":self.status,
                                  "result":self.lastResult,"shot":self.lastShot?.uuidString ?? ""]
                    if let jpeg { packet["jpeg"] = jpeg.base64EncodedString() }
                    link.sendCamera(packet, to: peer)
                }
            }
        } else if op == "shutter", let shot, shot != lastShot, !taking {
            lastShot = shot
            lastResult = "saving"
            taking = true
            status = "拍攝中…"
            engine.shoot { [weak self] ok in
                Task { @MainActor in
                    guard let self, self.active?.id == id else { return }
                    self.taking = false
                    self.lastResult = ok ? "saved" : "failed"
                    self.status = ok ? "已存入 iPhone 照片" : "拍攝或儲存失敗"
                }
            }
        }
    }

    func accept(_ key: String) {
        guard let invite = pending, invite.id.uuidString == key, invite.expires > Date() else { return }
        finish()
        active = invite
        status = "正在準備取景"
        lastPoll = Date()
        timeout = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                if Date().timeIntervalSince(lastPoll) > 45 { finish(); return }
            }
        }
    }

    func start(_ id: UUID) async {
        guard active?.id == id, !ready else { return }
        guard await AVCaptureDevice.requestAccess(for: .video) else { status = "請在 iPhone 設定允許工具箱使用相機"; return }
        guard active?.id == id else { return }
        let photos = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard photos == .authorized || photos == .limited else { status = "請允許工具箱新增照片"; return }
        guard active?.id == id, UIApplication.shared.applicationState == .active else { return }
        engine.start { ok in
            Task { @MainActor in
                guard self.active?.id == id else { return }
                self.ready = ok
                self.status = ok ? "手錶可以取景拍照" : "iPhone 鏡頭目前無法使用"
            }
        }
    }

    func disconnected(_ peer: UUID) {
        if active?.peer == peer { finish() }
    }

    private func clearNotice() {
        pending = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notice])
        center.removeDeliveredNotifications(withIdentifiers: [Self.notice])
    }

    func finish() {
        timeout?.cancel()
        timeout = nil
        engine.stop()
        ready = false
        taking = false
        lastShot = nil
        lastResult = ""
        active = nil
        clearNotice()
    }
}

struct WatchCameraPresentation: ViewModifier {
    @ObservedObject private var camera = WatchCamera.shared
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content.fullScreenCover(item: $camera.active) { invitation in
            VStack {
                CameraPreview(engine: camera.engine)
                Text(camera.status)
                Button("結束手錶相機") { camera.finish() }.padding()
            }
            .interactiveDismissDisabled()
            .task(id: phase) { if phase == .active { await camera.start(invitation.id) } }
        }
        .onChange(of: phase) { _, state in
            if state == .background && camera.active != nil { camera.finish() }
        }
    }
}

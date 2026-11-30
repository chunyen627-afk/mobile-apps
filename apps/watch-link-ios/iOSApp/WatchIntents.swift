import AppIntents
import Foundation

/// Siri 與「捷徑」可用的動作。手錶連結要先在工具箱裡開過，才有連線可用。
struct FindWatchIntent: AppIntent {
    static var title: LocalizedStringResource = "尋找手錶"
    static var description = IntentDescription("讓已連線的手錶響鈴並震動。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = WatchLinkModel.shared, model.findWatch(on: true) else {
            return .result(dialog: "手錶目前沒有連線。請先開啟工具箱的手錶連結。")
        }
        return .result(dialog: "已讓手錶響鈴震動。")
    }
}

struct StopFindWatchIntent: AppIntent {
    static var title: LocalizedStringResource = "停止手錶響鈴"
    static var description = IntentDescription("停止尋找手錶的響鈴與震動。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = WatchLinkModel.shared, model.findWatch(on: false) else {
            return .result(dialog: "手錶目前沒有連線。")
        }
        return .result(dialog: "已停止。")
    }
}

struct WatchStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "手錶狀態"
    static var description = IntentDescription("回報手錶電量、今日步數與連續達標天數。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = WatchLinkModel.shared else {
            return .result(dialog: "請先開啟工具箱的手錶連結。")
        }
        var parts: [String] = []
        if let status = model.watchStatus, status.battery >= 0 {
            parts.append("手錶電量 \(status.battery)%")
        }
        parts.append("今天 \(model.todaySteps) 步，目標 \(model.stepGoal) 步")
        if model.streak > 0 { parts.append("連續達標 \(model.streak) 天") }
        return .result(dialog: IntentDialog(stringLiteral: parts.joined(separator: "，") + "。"))
    }
}

struct NavigateOnWatchIntent: AppIntent {
    static var title: LocalizedStringResource = "導航並顯示在手錶"
    static var description = IntentDescription("用 Apple 地圖規劃機車路線，把轉彎與距離送到手錶。")

    @Parameter(title: "目的地")
    var destination: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = WatchLinkModel.shared else {
            return .result(dialog: "請先開啟工具箱的手錶連結。")
        }
        model.appleTrip.startByVoice(query: destination, mode: "scooter")
        return .result(dialog: IntentDialog(stringLiteral: "開始導航到\(destination)。"))
    }
}

struct ImportGoogleWatchPlaceIntent: AppIntent {
    static var title: LocalizedStringResource = "接收 Google 地圖地點"
    static var description = IntentDescription("從分享選單中的捷徑接收地點連結，開啟工具箱核對後送往手錶。")
    static var openAppWhenRun = true
    @Parameter(title: "地點連結") var link: URL
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard SharedMapPlace.allowed(link) else { return .result(dialog: "請分享 Google 地圖的地點連結。") }
        UserDefaults.standard.set("watch",forKey:"toolbox.tool")
        UserDefaults.standard.set(link.absoluteString,forKey:"watch.hub.shared-map")
        return .result(dialog:"請在工具箱確認目的地。")
    }
}

struct WatchLinkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: FindWatchIntent(),
            phrases: ["用\(.applicationName)尋找手錶", "\(.applicationName)找手錶"],
            shortTitle: "尋找手錶",
            systemImageName: "applewatch.radiowaves.left.and.right"
        )
        AppShortcut(
            intent: NavigateOnWatchIntent(),
            phrases: ["用\(.applicationName)導航", "\(.applicationName)手錶導航"],
            shortTitle: "手錶導航",
            systemImageName: "location.north.line.fill"
        )
        AppShortcut(
            intent: WatchStatusIntent(),
            phrases: ["\(.applicationName)手錶狀態", "用\(.applicationName)看手錶電量"],
            shortTitle: "手錶狀態",
            systemImageName: "applewatch"
        )
    }
}

import Combine
import Foundation
import WatchLinkCore

@MainActor
final class WorkoutRouteLibrary: ObservableObject {
    @Published private(set) var history: [WatchWorkoutRoute] = []
    @Published private(set) var error: String?
    let archive = WatchRouteArchive(folder: URL.applicationSupportDirectory.appendingPathComponent("WatchWorkoutRoutes"))

    init() {
        Task {
            do {
                let saved = try await archive.list()
                for route in saved { include(route) }
            } catch { self.error = "無法載入運動軌跡：\(error.localizedDescription)" }
        }
    }

    func receive(_ page: WatchRoutePage, link: PeripheralService) async {
        do {
            if let route = try await archive.receive(page) { include(route) }
            error = nil
            link.send(page.acknowledgement)
        } catch { self.error = "軌跡儲存失敗，手錶會保留副本並重試。" }
    }

    private func include(_ route: WatchWorkoutRoute) {
        guard !history.contains(where: { $0.id == route.id }) else { return }
        history.append(route)
        history.sort { $0.start > $1.start }
    }
}

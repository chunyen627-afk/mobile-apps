import Combine
import Foundation
import HealthKit
import WatchLinkCore

@MainActor
final class WatchHealthExport: ObservableObject {
    @Published private(set) var status = ""
    @Published private(set) var working = false
    private let store = HKHealthStore()
    private let steps = HKQuantityType(.stepCount)
    private let floors = HKQuantityType(.flightsClimbed)
    private let workouts = HKObjectType.workoutType()

    func write(_ day: HealthDay) async {
        guard !working else { return }
        guard HKHealthStore.isHealthDataAvailable() else { status = "此裝置無法寫入 Apple 健康"; return }
        working = true
        defer { working = false }
        do {
            try await store.requestAuthorization(toShare: [steps, floors, workouts], read: [])
            var items: [HKSample] = []
            var hasPermission = false
            for (key, type) in [("steps", steps), ("floors", floors)] {
                guard store.authorizationStatus(for: type) == .sharingAuthorized else { continue }
                hasPermission = true
                guard let value = day.totals[key], let end = day.lastTotalsUpdate[key],
                      let start = day.totalsStart[key], end >= start else { continue }
                items.append(HKQuantitySample(type: type, quantity: HKQuantity(unit: .count(), doubleValue: value),
                    start: start, end: end, metadata: metadata(key, start, end)))
            }
            if store.authorizationStatus(for: workouts) == .sharingAuthorized {
                hasPermission = true
                for entry in day.workouts {
                    guard let end = entry.end, end > entry.start else { continue }
                    let kinds: [String: HKWorkoutActivityType] = ["步行": .walking, "跑步": .running, "騎自行車": .cycling, "健行": .hiking, "walking": .walking, "running": .running, "biking": .cycling,
                        "cycling": .cycling, "hiking": .hiking, "swimming_pool": .swimming, "swimming_open_water": .swimming]
                    let type = entry.type.flatMap { kinds[$0.lowercased()] } ?? .other
                    items.append(HKWorkout(activityType: type, start: entry.start, end: end,
                        duration: end.timeIntervalSince(entry.start), totalEnergyBurned: nil, totalDistance: nil,
                        metadata: metadata("workout", entry.start, end)))
                }
            }
            guard hasPermission else { status = "尚未允許工具箱寫入健康資料"; return }
            guard !items.isEmpty else { status = "這天尚無可寫入的步數、樓層或完整運動"; return }
            try await store.save(items)
            status = "已同步所選日期；重複同步會沿用同一筆紀錄"
        } catch {
            status = "寫入失敗：\(error.localizedDescription)"
        }
    }

    private func metadata(_ kind: String, _ start: Date, _ end: Date) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: "watch-link.\(kind).\(Int64((start.timeIntervalSince1970 * 1000).rounded()))",
         HKMetadataKeySyncVersion: NSNumber(value: Int64((end.timeIntervalSince1970 * 1000).rounded()))]
    }
}

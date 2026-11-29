import SwiftUI
import WatchLinkCore

struct WatchActivitySummary: View {
    let day: HealthDay

    var body: some View {
        if !day.totals.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("當日活動").font(.subheadline.bold())
                if let steps = day.totals["steps"] { Text("步數　\(steps.formatted(.number.precision(.fractionLength(0)))) 步") }
                if let meters = day.totals["meters"] { Text("距離　\((meters / 1000).formatted(.number.precision(.fractionLength(2)))) 公里") }
                if let kcal = day.totals["kcal"] { Text("總消耗熱量　\(kcal.formatted(.number.precision(.fractionLength(0)))) 大卡") }
                if let floors = day.totals["floors"] { Text("樓層　\(floors.formatted(.number.precision(.fractionLength(0...1)))) 層") }
                if let gain = day.totals["elevation"] { Text("累計爬升　\(gain.formatted(.number.precision(.fractionLength(0...1)))) 公尺") }
            }
        }
        if !day.workouts.isEmpty {
            let seconds = day.workouts.reduce(0.0) { $0 + ($1.end?.timeIntervalSince($1.start) ?? 0) }
            Text("當日手錶運動　\(day.workouts.count) 次，已結束場次合計 \(Int(seconds / 60)) 分鐘")
                .font(.subheadline.bold())
        }
        ForEach(day.workouts) { session in
            VStack(alignment: .leading, spacing: 4) {
                Text(workoutName(session.type)).font(.subheadline.bold())
                if let end = session.end {
                    let minutes = Int(end.timeIntervalSince(session.start) / 60)
                    Text("\(time(session.start)) 至 \(time(end))　\(minutes) 分鐘")
                } else {
                    Text("\(time(session.start)) 開始，尚未收到結束時間")
                }
            }
        }
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    private func workoutName(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "運動" }
        let names = ["walking": "步行", "running": "跑步", "biking": "騎自行車", "cycling": "騎自行車",
                     "swimming_pool": "游泳（泳池）", "hiking": "健行", "unknown": "運動"]
        return names[raw.lowercased()] ?? raw.replacingOccurrences(of: "_", with: " ")
    }
}

import Foundation

public struct ActivityReading: Codable, Equatable {
    let kind: String
    let start: Int64
    let time: Int64
    let value: Double
    let revision: UUID
    let label: String?

    var key: String { "\(kind):\(start)" }
    var valid: Bool {
        guard start > 0, time >= start, time < 253_402_300_800_000, value.isFinite, value >= 0,
              (label?.utf8.count ?? 0) <= 100 else { return false }
        if kind == "workout" { return time == start && (value == 0 || value == 1) }
        return ["steps", "meters", "kcal", "floors", "elevation"].contains(kind)
            && time - start <= 26 * 3_600_000
    }
    var date: Date { Date(timeIntervalSince1970: Double(start) / 1000) }
}

public struct WatchWorkout: Identifiable {
    public var id: Date { start }
    public let start: Date
    public let end: Date?
    public let type: String?
}

extension HealthHistory {
    func addActivity(to days: inout [Date: HealthDay], now: Date, calendar: Calendar) {
        let entries = (activityReadings ?? [:]).values.filter { $0.date <= now }
        for entry in entries where entry.kind != "workout" {
            let date = calendar.startOfDay(for: entry.date)
            days[date]?.totals[entry.kind] = entry.value
            days[date]?.totalsStart[entry.kind] = entry.date
            days[date]?.lastTotalsUpdate[entry.kind] = Date(timeIntervalSince1970: Double(entry.time) / 1000)
        }
        var active: ActivityReading?
        func add(_ entry: ActivityReading, end: Date?) {
            let date = calendar.startOfDay(for: entry.date)
            days[date]?.workouts.append(WatchWorkout(start: entry.date, end: end, type: entry.label))
        }
        for entry in entries.filter({ $0.kind == "workout" }).sorted(by: { $0.start < $1.start }) {
            if let current = active {
                if entry.value == 1 && current.label == entry.label { continue }
                add(current, end: entry.date)
            }
            active = entry.value == 1 ? entry : nil
        }
        if let current = active { add(current, end: nil) }
    }
}

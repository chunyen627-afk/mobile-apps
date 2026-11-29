import Foundation

public struct HealthBatch: Decodable, Equatable {
    let hr: [[Int]]
    let sl: [[Int]]
    var activity: [ActivityReading]? = nil

    var valid: Bool {
        hr.count <= 60 && sl.count <= 60 && !(hr.isEmpty && sl.isEmpty && (activity ?? []).isEmpty)
            && (activity ?? []).count <= 16 && (activity ?? []).allSatisfy { $0.valid }
            && hr.allSatisfy { row in
                row.count == 5 && (1...420_759_360).contains(row[0])
                    && (25...240).contains(row[2]) && (row[2]...240).contains(row[1])
                    && (row[1]...240).contains(row[3]) && (1...Int(Int32.max)).contains(row[4])
            }
            && sl.allSatisfy { $0.count == 2 && (1...252_455_616_000).contains($0[0]) && (0...2).contains($0[1]) }
    }

    public var acknowledgement: Data {
        let heart = hr.map { $0[0] }.max() ?? -1
        let sleep = sl.map { $0[0] }.max() ?? -1
        if let activity, !activity.isEmpty {
            let ids = activity.map { $0.revision.uuidString.lowercased() }
            let ack: [String: Any] = ["t": "health_ack", "hr": heart, "sl": sleep, "activity_ack": ids]
            return (try? JSONSerialization.data(withJSONObject: ack)) ?? Data()
        }
        return Data("{\"t\":\"health_ack\",\"hr\":\(heart),\"sl\":\(sleep)}".utf8)
    }
}

public struct HeartBucket: Codable, Equatable {
    public let mean, low, high, count: Int
}

public struct HealthDay: Identifiable {
    public var id: Date { date }
    public internal(set) var totals: [String: Double] = [:]
    public internal(set) var lastTotalsUpdate: [String: Date] = [:]
    public internal(set) var totalsStart: [String: Date] = [:]
    public internal(set) var workouts: [WatchWorkout] = []
    public let date: Date
    public fileprivate(set) var low: Int?
    public fileprivate(set) var high: Int?
    fileprivate var total = 0.0, quietTotal = 0.0
    fileprivate var count = 0, quietCount = 0
    public var mean: Int? { count > 0 ? Int((total / Double(count)).rounded()) : nil }
    public var quietMean: Int? { quietCount > 0 ? Int((quietTotal / Double(quietCount)).rounded()) : nil }
    public fileprivate(set) var sleepStart: Date?
    public fileprivate(set) var sleepEnd: Date?
    public fileprivate(set) var sleepSeconds = 0
}

public struct HealthHistory: Codable {
    private var heart: [Int: HeartBucket] = [:]
    private var states: [Int: Int] = [:]
    var activityReadings: [String: ActivityReading]?

    public init() {}

    public mutating func merge(_ batch: HealthBatch, now: Date) {
        let cutoff = Int(now.timeIntervalSince1970) - 90 * 86_400
        var readings = activityReadings ?? [:]
        for item in batch.activity ?? [] where item.time / 1000 >= Int64(cutoff) {
            if let stored = readings[item.key], stored.time > item.time { continue }
            readings[item.key] = item
        }
        activityReadings = readings.filter { $0.value.time / 1000 >= Int64(cutoff) }
        for row in batch.hr where row[0] * 600 >= cutoff {
            heart[row[0]] = HeartBucket(mean: row[1], low: row[2], high: row[3], count: row[4])
        }
        for row in batch.sl { states[row[0]] = row[1] }
        heart = heart.filter { $0.key * 600 >= cutoff }
        // Retain the last transition before the window to interpret the first bucket.
        let anchor = states.keys.filter { $0 < cutoff }.max()
        states = states.filter { $0.key >= cutoff || $0.key == anchor }
    }

    public func recent(days: Int = 7, now: Date, calendar: Calendar) -> [HealthDay] {
        let today = calendar.startOfDay(for: now)
        let dates = (0..<max(0, min(days, 90))).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
        var result = Dictionary(uniqueKeysWithValues: dates.map { ($0, HealthDay(date: $0)) })
        guard let start = dates.first else { return [] }
        let changes = states.sorted { $0.key < $1.key }
        var transition = 0
        for key in heart.keys.sorted() where key * 600 >= Int(start.timeIntervalSince1970) {
            let sec = key * 600
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(sec)))
            guard var item = result[day], let bucket = heart[key] else { continue }
            item.low = min(item.low ?? bucket.low, bucket.low)
            item.high = max(item.high ?? bucket.high, bucket.high)
            let sum = Double(bucket.mean) * Double(bucket.count)
            item.total += sum
            item.count += bucket.count
            while transition < changes.count && changes[transition].key <= sec { transition += 1 }
            if transition > 0, changes[transition - 1].value == 0,
               transition == changes.count || changes[transition].key >= sec + 600 {
                item.quietTotal += sum
                item.quietCount += bucket.count
            }
            result[day] = item
        }
        var asleep: Int?
        for (sec, state) in changes where Double(sec) <= now.timeIntervalSince1970 {
            if state == 1 {
                if asleep == nil { asleep = sec }
            } else if let onset = asleep {
                asleep = nil
                let duration = sec - onset
                guard duration > 0 && duration <= 86_400 else { continue }
                let end = Date(timeIntervalSince1970: Double(sec))
                let day = calendar.startOfDay(for: end)
                guard var item = result[day] else { continue }
                let begin = Date(timeIntervalSince1970: Double(onset))
                item.sleepStart = min(item.sleepStart ?? begin, begin)
                item.sleepEnd = max(item.sleepEnd ?? end, end)
                item.sleepSeconds += duration
                result[day] = item
            }
        }
        addActivity(to: &result, now: now, calendar: calendar)
        return dates.compactMap { result[$0] }
    }
}

/// Serialize disk reads and atomic replacements away from the navigation UI.
public actor WatchHealthFile {
    private let file: URL
    public init(file: URL) { self.file = file }

    public func load() throws -> HealthHistory {
        do { return try JSONDecoder().decode(HealthHistory.self, from: Data(contentsOf: file)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return HealthHistory() }
    }

    public func receive(_ batch: HealthBatch, now: Date) throws -> HealthHistory {
        var history = try load()
        history.merge(batch, now: now)
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(history).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return history
    }
}

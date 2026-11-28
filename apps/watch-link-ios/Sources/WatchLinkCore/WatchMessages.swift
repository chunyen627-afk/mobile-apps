import Foundation

/// 手錶回報的狀態。數值為 -1 表示手錶拿不到。
public struct WatchStatus: Codable, Equatable {
    public var battery: Int
    public var charging: Bool
    public var steps: Int
    public var atMs: Int64

    public init(battery: Int, charging: Bool, steps: Int, atMs: Int64) {
        self.battery = battery
        self.charging = charging
        self.steps = steps
        self.atMs = atMs
    }
}

/// 手錶送到 iPhone 的訊息。必須與手錶端 BridgeService／LinkManager 一致。
public enum WatchMessage: Equatable {
    case sync
    case status(WatchStatus)
    case findPhone

    public static func parse(_ data: Data) -> WatchMessage? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["t"] as? String else { return nil }
        switch type {
        case "sync":
            return .sync
        case "find":
            return .findPhone
        case "status":
            return .status(WatchStatus(
                battery: (object["battery"] as? NSNumber)?.intValue ?? -1,
                charging: (object["charging"] as? Bool) ?? false,
                steps: (object["steps"] as? NSNumber)?.intValue ?? -1,
                atMs: (object["atMs"] as? NSNumber)?.int64Value ?? 0
            ))
        default:
            return nil
        }
    }
}

/// iPhone 送到手錶的指令。
public enum PhoneCommand {
    public static func findWatch(on: Bool) -> Data {
        Data("{\"t\":\"find\",\"on\":\(on ? "true" : "false")}".utf8)
    }
}

/// 每日步數紀錄與連續達標天數。
public enum StepHistory {
    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 記下某一天的步數。同一天只留最大值（手錶回報的是當日累計），並只保留最近 `keep` 天。
    public static func record(_ history: [String: Int], day: String, steps: Int, keep: Int = 60) -> [String: Int] {
        guard steps >= 0 else { return history }
        var next = history
        next[day] = max(next[day] ?? 0, steps)
        let extra = next.count - keep
        if extra > 0 {
            for key in next.keys.sorted().prefix(extra) { next.removeValue(forKey: key) }
        }
        return next
    }

    /// 連續達標天數。今天還沒達標時不算中斷，從昨天往回數。
    public static func streak(_ history: [String: Int], goal: Int, today: Date, calendar: Calendar) -> Int {
        guard goal > 0 else { return 0 }
        var count = 0
        var day = today
        if (history[dayKey(day, calendar: calendar)] ?? 0) < goal {
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = previous
        }
        while (history[dayKey(day, calendar: calendar)] ?? 0) >= goal {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    /// 最近 `days` 天的步數，由舊到新，沒有紀錄的日子為 0。
    public static func recent(_ history: [String: Int], days: Int, today: Date, calendar: Calendar) -> [Int] {
        (0..<days).reversed().map { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return 0 }
            return history[dayKey(day, calendar: calendar)] ?? 0
        }
    }
}

import Foundation

/// 手錶回報的狀態。數值為 -1 表示手錶拿不到。
public struct WatchStatus: Codable, Equatable {
    public var battery: Int
    public var charging: Bool
    public var steps: Int
    public var atMs: Int64
    public var network: String?
    public var bpm: Int?
    public var bpmAtMs: Int64?

    public init(battery: Int, charging: Bool, steps: Int, atMs: Int64, bpm: Int? = nil, bpmAtMs: Int64? = nil, network: String? = nil) {
        self.battery = battery
        self.charging = charging
        self.steps = steps
        self.bpm = bpm
        self.bpmAtMs = bpmAtMs
        self.atMs = atMs
        self.network = network
    }
}

/// 手錶送到 iPhone 的訊息。必須與手錶端 BridgeService／LinkManager 一致。
public enum WatchMessage: Equatable {
    case sync
    case camera(operation: String, session: UUID, shot: UUID?)
    case route(WatchRoutePage)
    case health(HealthBatch)
    case status(WatchStatus)
    case findPhone
    /// 手錶上用語音說出的目的地。
    case navigate(query: String, mode: String)
    case stopNavigation
    /// 同名地點有好幾個時，使用者在手錶清單上點的那一筆（清單中的順序，從 0 起算）。
    case choose(Int)
    /// 手錶錄下的一段語音（m4a），交給 iPhone 辨識。
    case voice(Data)

    public static let voiceMagic = Data("W7V1".utf8)

    public static func parse(_ data: Data) -> WatchMessage? {
        if data.count > voiceMagic.count, data.prefix(voiceMagic.count) == voiceMagic {
            return .voice(Data(data.dropFirst(voiceMagic.count)))
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["t"] as? String else { return nil }
        switch type {
        case "workout_route":
            guard let page = try? JSONDecoder().decode(WatchRoutePage.self, from: data), page.valid else { return nil }
            return .route(page)
        case "health":
            guard let batch = try? JSONDecoder().decode(HealthBatch.self, from: data), batch.valid else { return nil }
            return .health(batch)
        case "camera":
            guard let op = object["op"] as? String, ["open","frame","shutter","close"].contains(op),
                  let id = (object["id"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
            let shot = (object["shot"] as? String).flatMap(UUID.init(uuidString:))
            guard op != "shutter" || shot != nil else { return nil }
            return .camera(operation: op, session: id, shot: shot)
        case "sync":
            return .sync
        case "find":
            return .findPhone
        case "navigate":
            let query = ((object["q"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return nil }
            return .navigate(query: query, mode: (object["mode"] as? String) ?? "scooter")
        case "navigate_stop":
            return .stopNavigation
        case "choose":
            guard let index = (object["i"] as? NSNumber)?.intValue, index >= 0 else { return nil }
            return .choose(index)
        case "status":
            return .status(WatchStatus(
                battery: (object["battery"] as? NSNumber)?.intValue ?? -1,
                charging: (object["charging"] as? Bool) ?? false,
                steps: (object["steps"] as? NSNumber)?.intValue ?? -1,
                atMs: (object["atMs"] as? NSNumber)?.int64Value ?? 0,
                bpm: (object["bpm"] as? NSNumber)?.intValue,
                bpmAtMs: (object["bpmAtMs"] as? NSNumber)?.int64Value,
                network: object["network"] as? String
            ))
        default:
            return nil
        }
    }
}

/// iPhone 送到手錶的指令。
public enum PhoneCommand {
    /// 把辨識到的文字傳回手錶，讓使用者確認或重講。辨識失敗時 `text` 為空、`problem` 是原因。
    public static func heard(text: String, problem: String = "") -> Data {
        var object: [String: Any] = ["t": "heard", "text": text]
        if !problem.isEmpty { object["error"] = problem }
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    /// 同名地點有好幾個時，把候選清單送到手錶讓使用者選。
    public static func choices(query: String, items: [PlaceChoice]) -> Data {
        let list: [[String: Any]] = items.map { ["n": $0.name, "d": $0.detail, "m": $0.meters] }
        let object: [String: Any] = ["t": "choices", "q": query, "items": list]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    public static func findWatch(on: Bool) -> Data {
        Data("{\"t\":\"find\",\"on\":\(on ? "true" : "false")}".utf8)
    }
}

/// 手錶清單上的一個候選地點。
public struct PlaceChoice: Equatable {
    public var name: String
    public var detail: String
    public var meters: Int
    public init(name: String, detail: String, meters: Int) {
        self.name = name
        self.detail = detail
        self.meters = meters
    }
}

public enum PlaceChoices {
    /// 要列在手錶上的候選：保留搜尋結果最相關的前 `limit` 筆（去掉名稱與地址都相同的重複），再由近到遠排。
    /// 傳回的是原陣列的索引。只剩一筆時表示不用問，直接前往。
    public static func order(_ items: [PlaceChoice], limit: Int = 4) -> [Int] {
        var seen = Set<String>()
        var kept: [Int] = []
        for (index, item) in items.enumerated() {
            guard seen.insert(item.name + "\n" + item.detail).inserted else { continue }
            kept.append(index)
            if kept.count >= limit { break }
        }
        return kept.sorted { items[$0].meters < items[$1].meters }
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

/// 送到手錶的聯絡人清單。只帶姓名與電話，讓手錶的電話 App 能顯示來電者名字。
public struct ContactEntry: Equatable {
    public var name: String
    public var phones: [String]
    public init(name: String, phones: [String]) {
        self.name = name
        self.phones = phones
    }
}

public enum ContactPayload {
    /// 只留數字與開頭的加號。
    public static func normalize(_ phone: String) -> String {
        var out = ""
        for (index, ch) in phone.enumerated() {
            if ch.isASCII, ch.isNumber { out.append(ch) } else if ch == "+", index == 0 || out.isEmpty { out.append(ch) }
        }
        return out
    }

    /// 沒有姓名或沒有電話的略過；最多 `limit` 筆。
    public static func encode(_ contacts: [ContactEntry], limit: Int = 500) -> Data {
        var list: [[String: Any]] = []
        for contact in contacts {
            let name = contact.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let phones = contact.phones.map(normalize).filter { $0.count >= 3 }
            guard !name.isEmpty, !phones.isEmpty else { continue }
            list.append(["n": name, "p": phones])
            if list.count >= limit { break }
        }
        let object: [String: Any] = ["t": "contacts", "list": list]
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }
}

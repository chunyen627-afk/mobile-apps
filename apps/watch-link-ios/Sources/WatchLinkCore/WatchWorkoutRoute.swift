import Foundation

public struct WatchRoutePage: Codable, Equatable {
    public let id: UUID
    let kind: String
    let start, end: Int64
    let interrupted: Bool
    let offset, total: Int
    let meters: Double
    let points: [[Int64]]

    var valid: Bool {
        guard ["步行","跑步","騎自行車","健行","騎機車","其他"].contains(kind),
              start > 0, end >= start, end < 253_402_300_800_000, (0...2_000_000).contains(total),
              offset >= 0, offset % 32 == 0, (total == 0 ? offset == 0 : offset < total),
              points.count == min(32,total-offset), meters.isFinite, meters >= 0 else { return false }
        var previous: Int64?
        for row in points {
            guard row.count == 3, (start...end).contains(row[0]), previous.map({ $0 < row[0] }) ?? true,
                  (-900_000_000...900_000_000).contains(row[1]), (-1_800_000_000...1_800_000_000).contains(row[2]) else { return false }
            previous = row[0]
        }
        return true
    }

    public var acknowledgement: Data {
        Data("{\"t\":\"workout_route_ack\",\"id\":\"\(id.uuidString.lowercased())\",\"offset\":\(offset),\"next\":\(offset + points.count)}".utf8)
    }
}

public struct WatchWorkoutRoute: Identifiable, Codable, Equatable {
    public let id: UUID
    public let activity: String
    public let start, end: Date
    public let distance: Double
    public let count: Int
    public let interrupted: Bool

    init(_ page: WatchRoutePage) {
        id = page.id
        activity = page.kind
        start = Date(timeIntervalSince1970: Double(page.start)/1000)
        end = Date(timeIntervalSince1970: Double(page.end)/1000)
        distance = page.meters
        count = page.total
        interrupted = page.interrupted
    }
}

/// Coordinates stay on the phone. Publish a route only after its last page is safely on disk.
/// Atomic immutable pages make retrying after a lost acknowledgement safe.
public actor WatchRouteArchive {
    let folder: URL
    public init(folder: URL) { self.folder = folder }

    public func list() throws -> [WatchWorkoutRoute] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.map {
                try JSONDecoder().decode(WatchWorkoutRoute.self, from: Data(contentsOf: $0))
            }.sorted { $0.start > $1.start }
    }

    private func directory(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func rows(_ id: UUID, _ offset: Int) throws -> [[Int64]] {
        try JSONDecoder().decode([[Int64]].self, from: Data(contentsOf: directory(id).appendingPathComponent(String(offset))))
    }

    public func receive(_ page: WatchRoutePage) throws -> WatchWorkoutRoute? {
        guard page.valid else { throw CocoaError(.fileReadCorruptFile) }
        let info = WatchWorkoutRoute(page)
        let dir = directory(info.id)
        let name = dir.appendingPathComponent(String(page.offset))
        let fm = FileManager.default
        let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        if !fm.fileExists(atPath: dir.path) {
            guard page.offset == 0 else { throw CocoaError(.fileReadCorruptFile) }
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        var root = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        let header = dir.appendingPathComponent("header")
        if fm.fileExists(atPath: header.path) {
            guard try JSONDecoder().decode(WatchWorkoutRoute.self, from: Data(contentsOf: header)) == info else { throw CocoaError(.fileReadCorruptFile) }
        } else {
            guard page.offset == 0 else { throw CocoaError(.fileReadCorruptFile) }
            try JSONEncoder().encode(info).write(to: header, options: writeOptions)
        }
        if page.offset > 0 {
            let previous = try rows(info.id, page.offset-32)
            guard previous.count == 32, let last = previous.last?.first, let next = page.points.first?.first, last < next else { throw CocoaError(.fileReadCorruptFile) }
        }
        if fm.fileExists(atPath: name.path) {
            guard try rows(info.id,page.offset) == page.points else { throw CocoaError(.fileReadCorruptFile) }
        } else {
            try JSONEncoder().encode(page.points).write(to: name, options: writeOptions)
        }
        guard page.offset + page.points.count == info.count else { return nil }
        try JSONEncoder().encode(info).write(to: folder.appendingPathComponent(info.id.uuidString + ".json"), options: writeOptions)
        return info
    }

    public func segments(for route: WatchWorkoutRoute) throws -> [[[Double]]] {
        var result: [[[Double]]] = []
        var previous: Int64?
        for offset in stride(from: 0, to: route.count, by: 32) {
            for row in try rows(route.id,offset) {
                guard row.count == 3 else { throw CocoaError(.fileReadCorruptFile) }
                if previous.map({ row[0]-$0 > 90_000 }) ?? true { result.append([]) }
                result[result.count-1].append([Double(row[1])/1e7, Double(row[2])/1e7])
                previous = row[0]
            }
        }
        return result
    }
}

extension HealthDay {
    public func including(routes: [WatchWorkoutRoute], calendar: Calendar) -> HealthDay {
        var result = self
        let manual = routes.filter { calendar.isDate($0.start, inSameDayAs: date) }
        result.workouts.removeAll { passive in
            routes.contains { route in
                if passive.end == nil && abs(passive.start.timeIntervalSince(route.start)) > 300 { return false }
                let end = passive.end ?? route.end
                let overlap = min(end,route.end).timeIntervalSince(max(passive.start,route.start))
                let shorter = min(end.timeIntervalSince(passive.start),route.end.timeIntervalSince(route.start))
                return shorter > 0 && overlap > shorter * 0.5
            }
        }
        result.workouts += manual.map { WatchWorkout(start: $0.start,end: $0.end,type: $0.activity) }
        result.workouts.sort { $0.start < $1.start }
        return result
    }
}

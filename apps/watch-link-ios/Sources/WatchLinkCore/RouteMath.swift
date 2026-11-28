import Foundation

/// 導航用的純計算：轉彎箭頭與離路線的距離。不依賴地圖框架，可在模擬器單元測試。
public enum TurnArrow {
    /// 從中文轉彎指示判斷箭頭。必須與手錶端 TripDisplay 能顯示的符號一致。
    public static func symbol(for instruction: String) -> String {
        let text = instruction
        if text.contains("抵達") || text.contains("目的地") { return "⚑" }
        if text.contains("迴轉") || text.contains("回轉") { return "↩" }
        if text.contains("靠左") || text.contains("向左前方") || text.contains("稍向左") { return "↖" }
        if text.contains("靠右") || text.contains("向右前方") || text.contains("稍向右") { return "↗" }
        if text.contains("左轉") || text.contains("向左") { return "←" }
        if text.contains("右轉") || text.contains("向右") { return "→" }
        return "↑"
    }
}

public struct GeoPoint: Equatable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public enum RouteMath {
    private static let metersPerDegree = 111_320.0

    /// 兩點距離（公尺）。短距離用平面近似即可。
    public static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let scale = cos((a.latitude + b.latitude) / 2 * .pi / 180)
        let dx = (a.longitude - b.longitude) * metersPerDegree * scale
        let dy = (a.latitude - b.latitude) * metersPerDegree
        return (dx * dx + dy * dy).squareRoot()
    }

    /// 點到折線的最短距離（公尺）。折線少於兩點時回傳到該點的距離；空折線回傳無限大。
    public static func distance(from p: GeoPoint, toPath path: [GeoPoint]) -> Double {
        guard let first = path.first else { return .infinity }
        guard path.count > 1 else { return distance(p, first) }
        var best = Double.infinity
        let scale = cos(p.latitude * .pi / 180)
        func xy(_ g: GeoPoint) -> (Double, Double) {
            ((g.longitude - p.longitude) * metersPerDegree * scale, (g.latitude - p.latitude) * metersPerDegree)
        }
        for i in 0..<(path.count - 1) {
            let (ax, ay) = xy(path[i])
            let (bx, by) = xy(path[i + 1])
            let vx = bx - ax, vy = by - ay
            let length2 = vx * vx + vy * vy
            let t = length2 == 0 ? 0 : max(0, min(1, -(ax * vx + ay * vy) / length2))
            let cx = ax + t * vx, cy = ay + t * vy
            best = min(best, (cx * cx + cy * cy).squareRoot())
        }
        return best
    }

    /// 顯示用的距離：100 公尺以上取到 10 公尺，避免數字一直跳。
    public static func displayMeters(_ meters: Double) -> Int {
        let value = max(0, meters)
        return value >= 100 ? Int((value / 10).rounded()) * 10 : Int(value.rounded())
    }
}

/// 手錶上的簡化路線圖：以使用者為原點、行進方向朝上的整數座標。
public struct RouteSketch: Equatable {
    /// 依序為 x0, y0, x1, y1…；x 向右、y 向上，每單位 `RouteSketch.unitMeters` 公尺。
    public var points: [Int]
    /// 下一個轉彎點的座標，沒有時為空。
    public var turn: [Int]

    public static let unitMeters = 3.0
    private static let limit = 127

    /// 從 a 看 b 的方位角，正北為 0，順時針。
    public static func bearing(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let scale = cos((a.latitude + b.latitude) / 2 * .pi / 180)
        let east = (b.longitude - a.longitude) * scale
        let north = b.latitude - a.latitude
        let degrees = atan2(east, north) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    private static func local(_ p: GeoPoint, origin: GeoPoint, heading: Double) -> (Int, Int) {
        let scale = cos(origin.latitude * .pi / 180)
        let east = (p.longitude - origin.longitude) * 111_320 * scale
        let north = (p.latitude - origin.latitude) * 111_320
        let h = heading * .pi / 180
        let x = east * cos(h) - north * sin(h)
        let y = east * sin(h) + north * cos(h)
        func q(_ v: Double) -> Int { max(-limit, min(limit, Int((v / unitMeters).rounded()))) }
        return (q(x), q(y))
    }

    /// `ahead` 是從使用者前方開始的路線點。只取前 `maxMeters` 公尺，最多 `maxPoints` 點。
    public static func build(position: GeoPoint, heading: Double, ahead: [GeoPoint], turn: GeoPoint?,
                             maxMeters: Double = 350, maxPoints: Int = 32) -> RouteSketch {
        var kept: [GeoPoint] = [position]
        var travelled = 0.0
        for point in ahead {
            let step = RouteMath.distance(kept[kept.count - 1], point)
            if step < 1 { continue }
            kept.append(point)
            travelled += step
            if travelled >= maxMeters { break }
        }
        if kept.count > maxPoints {
            let stride = Int((Double(kept.count) / Double(maxPoints)).rounded(.up))
            var thinned: [GeoPoint] = []
            for (index, point) in kept.enumerated() where index % stride == 0 { thinned.append(point) }
            if let last = kept.last, thinned.last != last { thinned.append(last) }
            kept = thinned
        }
        var out: [Int] = []
        var previous: (Int, Int)?
        for point in kept {
            let xy = local(point, origin: position, heading: heading)
            if let previous, previous == xy { continue }
            out.append(xy.0)
            out.append(xy.1)
            previous = xy
        }
        var mark: [Int] = []
        if let turn {
            let xy = local(turn, origin: position, heading: heading)
            mark = [xy.0, xy.1]
        }
        return RouteSketch(points: out, turn: mark)
    }
}

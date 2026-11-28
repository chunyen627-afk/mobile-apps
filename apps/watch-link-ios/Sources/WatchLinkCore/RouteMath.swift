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

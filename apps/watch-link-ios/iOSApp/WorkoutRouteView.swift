import MapKit
import SwiftUI
import WatchLinkCore

struct WorkoutRouteView: View {
    @ObservedObject var library: WorkoutRouteLibrary

    var body: some View {
        List {
            if let error = library.error { Text(error) }
            if library.history.isEmpty {
                Text("在手錶開啟「運動 GPS」並選擇活動。結束後連上工具箱，這裡就能看見運動時間與地圖。")
            }
            ForEach(library.history) { route in
                NavigationLink {
                    StoredWorkoutView(route: route, archive: library.archive)
                } label: {
                    VStack(alignment: .leading) {
                        Text(route.activity + "　" + kilometers(route.distance))
                        Text(route.start.formatted()).font(.caption)
                    }
                }
            }
        }
        .navigationTitle("手錶運動軌跡")
    }
}

private func kilometers(_ value: Double) -> String {
    (value / 1000).formatted(.number.precision(.fractionLength(2))) + " 公里"
}

struct StoredWorkoutView: View {
    let route: WatchWorkoutRoute
    let archive: WatchRouteArchive
    @State private var lines: [[CLLocationCoordinate2D]] = []
    @State private var error: String?

    init(route: WatchWorkoutRoute, archive: WatchRouteArchive) {
        self.route = route
        self.archive = archive
    }

    var body: some View {
        List {
            Text(route.start.formatted())
            Text("結束 \(route.end.formatted(date: .omitted, time: .shortened))")
            Text("用時 \(Int(route.end.timeIntervalSince(route.start) / 60)) 分鐘")
            Text("手錶 GPS 距離 \(kilometers(route.distance))")
            if route.interrupted { Text("記錄曾中斷").foregroundStyle(.secondary) }
            if let error { Text(error) }
            else if let first = lines.first?.first {
                Map {
                    ForEach(lines.indices, id: \.self) { index in
                        if lines[index].count > 1 { MapPolyline(coordinates: lines[index]).stroke(.blue, lineWidth: 4) }
                    }
                    Marker("起點", coordinate: first).tint(.green)
                    if route.count > 1, let last = lines.last?.last { Marker("終點", coordinate: last).tint(.orange) }
                }
                .frame(height: 260)
            } else if route.count == 0 {
                Text("這場運動沒有收到有效定位，已保留起訖時間。")
            } else { ProgressView("載入軌跡") }
        }
        .navigationTitle(route.activity)
        .task(id: route.id) {
            do {
                let segments = try await archive.segments(for: route)
                lines = segments.map { $0.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) } }
            } catch { self.error = "軌跡讀取失敗：\(error.localizedDescription)" }
        }
    }
}

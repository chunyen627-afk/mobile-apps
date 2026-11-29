import Charts
import SwiftUI
import WatchLinkCore

struct WatchHealthCard: View {
    @ObservedObject var model: WatchLinkModel
    @ObservedObject var routes: WorkoutRouteLibrary
    @StateObject private var exporter = WatchHealthExport()
    @State private var selected: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 600)) { timeline in
            let days = model.health.recent(now: timeline.date, calendar: .current)
                .map { $0.including(routes: routes.history, calendar: .current) }
            let current = days.first { $0.date == selected } ?? days.last
            VStack(alignment: .leading, spacing: 12) {
                Text("健康與活動").font(.headline)
                if let error = model.healthError {
                    Text(error).foregroundStyle(.secondary)
                }
                if days.contains(where: { $0.mean != nil || $0.sleepStart != nil || !$0.totals.isEmpty || !$0.workouts.isEmpty }), let current {
                    Picker("檢視日期", selection: Binding(get: { current.date }, set: { selected = $0 })) {
                        ForEach(days) { day in
                            Text(day.date.formatted(.dateTime.month().day())).tag(day.date)
                        }
                    }
                    let week = days.flatMap(\.workouts)
                    let minutes = week.reduce(0.0) { $0 + ($1.end?.timeIntervalSince($1.start) ?? 0) } / 60
                    if !week.isEmpty {
                        Text("近七日手錶運動　\(week.count) 次，已結束場次合計 \(Int(minutes)) 分鐘")
                            .font(.subheadline.bold())
                    }
                    let dayRoutes = routes.history.filter { Calendar.current.isDate($0.start, inSameDayAs: current.date) }
                    WatchActivitySummary(day: current)
                    if !dayRoutes.isEmpty {
                        let km = dayRoutes.reduce(0.0) { $0 + $1.distance } / 1000
                        Text("當日運動 GPS 距離　\(km.formatted(.number.precision(.fractionLength(2)))) 公里")
                        ForEach(dayRoutes) { route in
                            NavigationLink {
                                StoredWorkoutView(route: route, archive: routes.archive)
                            } label: {
                                Label("\(route.activity)　\(route.start.formatted(date: .omitted, time: .shortened)) 軌跡", systemImage: "map")
                            }
                        }
                    }
                    if current.totals["steps"] != nil || current.totals["floors"] != nil || current.workouts.contains(where: { $0.end != nil }) {
                        Button("將這天的步數、樓層與運動寫入 Apple 健康") {
                            Task { await exporter.write(current) }
                        }.disabled(exporter.working)
                        if !exporter.status.isEmpty { Text(exporter.status).font(.footnote) }
                    }
                    if let mean = current.mean, let low = current.low, let high = current.high {
                        Text("平均 \(mean) 下／分").font(.title3.bold())
                        Text("最低 \(low)　最高 \(high) 下／分")
                        if let quiet = current.quietMean {
                            Text("非運動清醒時段平均 \(quiet) 下／分（靜止心率估計）")
                        }
                    } else {
                        Text("這天尚無心率樣本")
                    }
                    if days.contains(where: { $0.mean != nil }) {
                        Text("近七日心率範圍與平均（下／分）").font(.caption)
                        Chart(days) { day in
                            if let mean = day.mean, let low = day.low, let high = day.high {
                                RuleMark(x: .value("日期", day.date, unit: .day),
                                         yStart: .value("最低", low), yEnd: .value("最高", high))
                                PointMark(x: .value("日期", day.date, unit: .day), y: .value("平均", mean))
                            }
                        }.frame(height: 96).foregroundStyle(.pink)
                    }
                    if let start = current.sleepStart, let end = current.sleepEnd {
                        let minutes = current.sleepSeconds / 60
                        Text("睡眠合計 \(minutes / 60) 小時 \(minutes % 60) 分")
                        Text("最早入睡 \(start.formatted(date: .abbreviated, time: .shortened))\n最後醒來 \(end.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote)
                    } else {
                        Text("這天尚無完整睡眠區段")
                    }
                    if days.contains(where: { $0.sleepStart != nil }) {
                        Text("近七日睡眠（小時，依醒來日期）").font(.caption)
                        Chart(days) { day in
                            if day.sleepStart != nil {
                                BarMark(x: .value("日期", day.date, unit: .day),
                                        y: .value("小時", Double(day.sleepSeconds) / 3600))
                            }
                        }.frame(height: 96).foregroundStyle(.indigo)
                    }
                } else {
                    Text("等待手錶同步健康與活動資料").foregroundStyle(.secondary)
                }
                Text("心率每 10 分鐘彙整。睡眠只計入已收到入睡與醒來的區段。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

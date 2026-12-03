import SwiftUI
import WatchLinkCore

/// 手錶連結的主畫面：上方是裝置卡片，接著是活動、快捷功能、天氣與行事曆。
struct WatchLinkContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var camera = WatchCamera.shared
    @ObservedObject var model: WatchLinkModel
    @ObservedObject var service: PeripheralService

    @AppStorage("watch.hub.quick.v1") private var quick = "map,gallery,power"
    @AppStorage("watch.hub.shared-map") private var sharedMap = ""
    @State private var presentMap = false

    private var connected: Bool { service.subscribers > 0 || model.isDemo }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    deviceCard
                    NavigationLink {
                        WatchGallery(model:model,settings:model.gallery,service:service)
                    } label: {
                        HStack(spacing:14) {
                            Image(systemName:"clock.fill").font(.largeTitle).foregroundStyle(.teal)
                            VStack(alignment:.leading,spacing:4) {
                                Text("錶盤圖庫").font(.title3.bold())
                                Text("陀飛輪、功能與照片錶盤").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName:"chevron.right").foregroundStyle(.secondary)
                        }.card()
                    }.buttonStyle(.plain).accessibilityIdentifier("watch-gallery")
                    quickActions
                    VStack(spacing:0) {
                        NavigationLink { navigationPage } label: { hubRow("導航與騎乘","location.fill",.teal) }
                        Divider()
                        NavigationLink { alertsPage } label: { hubRow("通知與來電","bell.badge.fill",.red) }
                        Divider()
                        NavigationLink {
                            ScrollView { VStack(spacing:16) {
                                activityCard
                                NavigationLink("運動軌跡") { WorkoutRouteView(library:model.routeLibrary) }.card()
                                WatchHealthCard(model:model,routes:model.routeLibrary).card()
                            }.padding() }.navigationTitle("健康與運動").background(Color(.systemGroupedBackground))
                        } label: { hubRow("健康與運動", "figure.walk", .green) }
                        Divider()
                        NavigationLink {
                            ScrollView { VStack(spacing:16) {
                                NavigationLink { powerPage } label: { hubRow("電量與續航","battery.75",.green) }
                                NavigationLink { quickEditor } label: { hubRow("編輯首頁捷徑","slider.horizontal.3",.blue) }
                                #if TOOLBOX_WATCH_UPDATE
                                NavigationLink { WatchUpdateView() } label: { hubRow("更新手錶", "arrow.down.circle", .teal) }
                                #endif
                                actionTiles
                                Button("設定手錶相機通知") { Task { await WatchCamera.shared.setupNotifications() } }
                                if !camera.setupText.isEmpty { Text(camera.setupText).font(.footnote) }
                                if let message=model.contactsMessage {Text(message).font(.footnote)}
                            }.padding() }.navigationTitle("手錶工具")
                        } label: { hubRow("手錶工具","gearshape.2",.indigo) }
                        Divider()
                        NavigationLink {
                            ScrollView { VStack(spacing:16){weatherCard; calendarCard}.padding() }
                                .navigationTitle("天氣與行事曆").background(Color(.systemGroupedBackground))
                        } label: { hubRow("天氣與行事曆","cloud.sun",.orange) }
                    }.buttonStyle(.plain).card()
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("手錶連結")
            .toolbar { NavigationLink("導航") { navigationPage } }
            .navigationDestination(isPresented: $presentMap) { navigationPage }
            .onChange(of: sharedMap, initial:true) { _, value in if !value.isEmpty { presentMap = true } }
            .onChange(of: model.calendarEnabled) { _, _ in
                if !model.isDemo { model.refreshEvents() }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active, !model.isDemo else { return }
                while !Task.isCancelled {
                    service.checkConnection()
                    do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
                }
            }
            .task {
                if !model.isDemo {
                    await model.refreshWeather()
                    model.refreshEvents()
                }
            }
        }
    }

    private var navigationPage: some View { TripView(trip:model.trip, apple:model.appleTrip, service:service, model:model) }
    private var alertsPage: some View { WatchAlertView(hub:model.hub, service:service, demo:model.isDemo) }
    private var powerPage: some View { WatchPowerView(hub:model.hub, model:model) }
    private let shortcuts = [("map","地圖","map"),("gallery","錶盤","clock"),("power","電量","battery.75"),("alerts","通知","bell"),("find","尋找","applewatch.radiowaves.left.and.right"),("route","軌跡","figure.walk")]
    private var keys: [String] {
        let items = quick.split(separator:",").map(String.init)
        return Set(items).count == 3 && items.count == 3 && items.allSatisfy { key in shortcuts.contains { $0.0 == key } } ? items : ["map","gallery","power"]
    }
    private var quickActions: some View {
        HStack {
            ForEach(keys,id:\.self) { key in
                if let item = shortcuts.first(where:{$0.0 == key}) {
                    if key == "find" { Button { model.findWatch(on: !model.findingWatch) } label: {
                        Label(model.findingWatch ? "停止" : item.1,systemImage:item.2).frame(maxWidth:.infinity)
                    }.disabled(!connected) }
                    else { NavigationLink {
                        switch key {
                        case "map": navigationPage
                        case "gallery": WatchGallery(model:model,settings:model.gallery,service:service)
                        case "alerts": alertsPage
                        case "route": WorkoutRouteView(library:model.routeLibrary)
                        default: powerPage
                        }
                    } label: { Label(item.1,systemImage:item.2).frame(maxWidth:.infinity) } }
                }
            }
        }.font(.subheadline).buttonStyle(.bordered)
    }
    private var quickEditor: some View {
        Form {
            ForEach(0..<3,id:\.self) { index in
                Picker("捷徑 \(index+1)",selection:Binding(get:{keys[index]},set:{ value in
                    var items = keys
                    if let previous = items.firstIndex(of:value) { items.swapAt(previous,index) } else { items[index] = value }
                    quick = items.joined(separator:",")
                })) { ForEach(shortcuts,id:\.0) { Text($0.1).tag($0.0) } }
            }
        }.navigationTitle("首頁捷徑")
    }

    private func hubRow(_ title:String,_ symbol:String,_ tint:Color) -> some View {
        HStack(spacing:12) { Image(systemName:symbol).foregroundStyle(tint).frame(width:28)
            Text(title); Spacer(); Image(systemName:"chevron.right").font(.footnote).foregroundStyle(.secondary)
        }.padding(.vertical,13).contentShape(Rectangle())
    }

    // MARK: 裝置卡片

    private var deviceCard: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.15)).frame(width: 84, height: 84)
                Image(systemName: "applewatch")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Galaxy Watch7").font(.title3.weight(.semibold))
                HStack(spacing: 6) {
                    Circle().fill((service.receivedRecently || model.isDemo) ? Color.green : Color.orange).frame(width: 8, height: 8)
                    Text(service.stateText).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("watch-connection")
                if let status = model.watchStatus, status.battery >= 0 {
                    Label("\(status.battery)%" + (status.charging ? "・充電中" : ""), systemImage: Self.batteryIcon(status.battery, charging: status.charging))
                        .font(.subheadline)
                        .accessibilityIdentifier("watch-battery")
                } else {
                    Label("電量未知", systemImage: "battery.0").font(.subheadline).foregroundStyle(.secondary)
                }
                if let last = service.lastSync {
                    Text("上次同步 " + last.formatted(date: .omitted, time: .standard))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    // MARK: 活動

    private var activityCard: some View {
        let steps = model.todaySteps
        let goal = max(1, model.stepGoal)
        let progress = min(1, Double(steps) / Double(goal))
        return VStack(alignment: .leading, spacing: 12) {
            Text("今日活動").font(.headline)
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(Color.green.opacity(0.2), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "figure.walk").font(.title2).foregroundStyle(.green)
                }
                .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(steps) 步").font(.title2.weight(.semibold)).accessibilityIdentifier("watch-steps")
                    Text("目標 \(goal) 步").font(.subheadline).foregroundStyle(.secondary)
                    Label(model.streak > 0 ? "連續達標 \(model.streak) 天" : "今天達標就開始累積", systemImage: "flame.fill")
                        .font(.subheadline)
                        .foregroundStyle(model.streak > 0 ? Color.orange : Color.secondary)
                        .accessibilityIdentifier("watch-streak")
                }
                Spacer(minLength: 0)
            }
            weekBars(goal: goal)
            Stepper("每日目標 \(goal) 步", value: $model.stepGoal, in: 2000...30000, step: 1000)
                .font(.subheadline)
        }
        .card()
    }

    private func weekBars(goal: Int) -> some View {
        let values = model.recentSteps
        let top = max(goal, values.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(value >= goal ? Color.green : Color.green.opacity(0.35))
                        .frame(height: max(3, 44 * CGFloat(value) / CGFloat(top)))
                    Text(index == values.count - 1 ? "今天" : "\(values.count - 1 - index)天前")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 62, alignment: .bottom)
    }

    // MARK: 快捷功能

    private var actionTiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            Button {
                model.findWatch(on: !model.findingWatch)
            } label: {
                tile(model.findingWatch ? "停止響鈴" : "尋找手錶", "applewatch.radiowaves.left.and.right", .blue)
            }
            .disabled(!connected)
            .accessibilityIdentifier("find-watch")

            NavigationLink {
                navigationPage
            } label: {
                tile("手錶導航", "location.north.line.fill", .teal)
            }

            Button {
                Task { await model.refreshWeather() }
            } label: {
                tile("更新天氣", "cloud.sun.fill", .orange)
            }
            .disabled(model.isDemo)

            Button {
                Task { await model.sendContacts() }
            } label: {
                tile("同步聯絡人", "person.crop.circle.badge.checkmark", .purple)
            }
            .disabled(model.isDemo)
            .accessibilityIdentifier("sync-contacts")

            tile("已同步 \(service.syncCount) 次", "arrow.triangle.2.circlepath", .gray)
        }
        .buttonStyle(.plain)
    }

    private func tile(_ title: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 30)
            Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 天氣與行事曆

    private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("天氣").font(.headline)
                Spacer()
                Picker("地點", selection: $model.placeName) {
                    ForEach(Place.all) { place in
                        Text(place.name).tag(place.name)
                    }
                }
                .labelsHidden()
            }
            if let w = model.weather {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Self.degrees(w.tempC)).font(.system(size: 40, weight: .light))
                    Text(w.text).font(.title3)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("watch-weather")
                Text("高 \(Self.degrees(w.highC))　低 \(Self.degrees(w.lowC))　降雨 \(w.rainPercent)%")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if let error = model.weatherError {
                Text(error).font(.subheadline).foregroundStyle(.red)
            } else {
                Text("尚未取得").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var calendarCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("行事曆").font(.headline)
            if model.calendarAuthorized {
                Toggle("把行程送到手錶", isOn: $model.calendarEnabled).font(.subheadline)
                if model.calendarEnabled {
                    if model.events.isEmpty {
                        Text("未來 7 天沒有行程").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(Array(model.events.enumerated()), id: \.offset) { _, event in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title).font(.subheadline)
                            Text(Self.when(event)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Button("允許讀取行事曆") { Task { await model.requestCalendarAccess() } }
            }
        }
        .card()
    }

    // MARK: 文字

    static func degrees(_ value: Double) -> String {
        String(format: "%.0f°C", value)
    }

    static func batteryIcon(_ percent: Int, charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        switch percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    static func when(_ event: EventInfo) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(event.startMs) / 1000)
        let text = event.allDay
            ? date.formatted(date: .abbreviated, time: .omitted) + " 整天"
            : date.formatted(date: .abbreviated, time: .shortened)
        return event.location.isEmpty ? text : text + "・" + event.location
    }
}

private extension View {
    /// 白底圓角卡片。
    func card() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}

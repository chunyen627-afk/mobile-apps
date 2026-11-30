import Charts
import SwiftUI
import WatchLinkCore

struct AlertFlags: Codable, Equatable {
    var enabled = true
    var vibrate = true
    var wake = true
    var details = true
}

struct AlertPreferences: Codable, Equatable {
    var seconds = 3
    var line: AlertFlags?
    var sms: AlertFlags?
    var call: AlertFlags?
}

private struct AlertSourceDraft {
    var custom: Bool
    var flags: AlertFlags
    init(_ flags: AlertFlags? = nil) {
        custom = flags != nil
        self.flags = flags ?? AlertFlags()
    }
    var wireValue: AlertFlags? { custom ? flags : nil }
}

private struct AlertEditorDraft {
    var line: AlertSourceDraft
    var sms: AlertSourceDraft
    var call: AlertSourceDraft
    var seconds: Int
    init(_ value: AlertPreferences = AlertPreferences()) {
        line = AlertSourceDraft(value.line)
        sms = AlertSourceDraft(value.sms)
        call = AlertSourceDraft(value.call)
        seconds = value.seconds
    }
    var wireValue: AlertPreferences {
        AlertPreferences(seconds: seconds, line: line.wireValue, sms: sms.wireValue, call: call.wireValue)
    }
}

struct BatterySample: Identifiable, Codable {
    var id: Int64
    var percent: Int
    var charging: Bool
    var date: Date { Date(timeIntervalSince1970: Double(id) / 1000) }
}

struct SavedWatchPlace: Identifiable, Codable {
    var id = UUID()
    var title: String
    var address: String
    var lat: Double
    var lon: Double
    var place: AppleTripController.Place {
        .init(name: title, detail: address, coordinate: .init(latitude: lat, longitude: lon))
    }
}

@MainActor
final class WatchHub: ObservableObject {
    @Published var settings: AlertPreferences?
    @Published private(set) var busy = false
    @Published var notice = ""
    @Published private(set) var samples: [BatterySample]
    @Published private(set) var places: [SavedWatchPlace]
    private var request: UUID?
    private let defaults = UserDefaults.standard

    init() {
        samples = Self.load("watch.hub.battery") ?? []
        places = Self.load("watch.hub.places") ?? []
    }
    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    func record(_ status: WatchStatus) {
        guard (0...100).contains(status.battery), status.atMs > 0 else { return }
        if let last = samples.last {
            guard status.atMs > last.id else { return }
            if status.charging == last.charging && status.battery == last.percent && status.atMs - last.id < 900_000 { return }
            if status.charging == last.charging && status.atMs - last.id < 60_000 { return }
        }
        samples.removeAll { status.atMs - $0.id > 7 * 86_400_000 }
        samples.append(.init(id: status.atMs, percent: status.battery, charging: status.charging))
        defaults.set(try? JSONEncoder().encode(samples), forKey: "watch.hub.battery")
    }
    func save(_ place: AppleTripController.Place) {
        guard !places.contains(where: { abs($0.lat - place.coordinate.latitude) < 0.00001 && abs($0.lon - place.coordinate.longitude) < 0.00001 }) else { return }
        places.append(.init(title: place.name, address: place.detail, lat: place.coordinate.latitude, lon: place.coordinate.longitude))
        persistPlaces()
    }
    func remove(at offsets: IndexSet) { places.remove(atOffsets: offsets); persistPlaces() }
    private func persistPlaces() { defaults.set(try? JSONEncoder().encode(places), forKey: "watch.hub.places") }

    func invalidateAlertSession() {
        request = nil
        busy = false
        settings = nil
        notice = ""
    }

    func exchange(_ service: PeripheralService, saving: AlertPreferences? = nil) {
        guard !busy else { return }
        let id = UUID()
        var cmd: [String: Any] = ["t":"alert_settings", "request":id.uuidString, "action":saving == nil ? "read":"save"]
        if let saving, let bytes = try? JSONEncoder().encode(saving) {
            cmd["settings"] = try? JSONSerialization.jsonObject(with: bytes)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: cmd), service.sendPairedCommand(data) else {
            notice = "請確認手錶已連線，等目前傳輸完成後再試。"; return
        }
        request = id; busy = true; notice = "等待手錶確認…"
        Task {
            try? await Task.sleep(for: .seconds(12))
            if request == id { request = nil; busy = false; notice = "未收到手錶確認，請重讀設定。手錶橋接需 0.8.2 以上。" }
        }
    }
    func reply(_ json: [String: Any]) {
        guard let request, (json["request"] as? String).flatMap(UUID.init(uuidString:)) == request else { return }
        self.request = nil; busy = false
        guard json["ok"] as? Bool == true, let object = json["settings"] as? [String:Any],
              let bytes = try? JSONSerialization.data(withJSONObject: object),
              let value = try? JSONDecoder().decode(AlertPreferences.self, from: bytes) else {
            notice = "手錶未接受設定"; return
        }
        settings = value; notice = "已與手錶核對"
    }
}

struct WatchAlertView: View {
    @ObservedObject var hub: WatchHub
    @ObservedObject var service: PeripheralService
    var demo = false
    @State private var draft = AlertEditorDraft()
    @State private var loaded = false
    var body: some View {
        Form {
            sourceSection("LINE 訊息", id: "line", editing: $draft.line)
            sourceSection("簡訊", id: "sms", editing: $draft.sms)
            sourceSection("來電", id: "call", editing: $draft.call)
            Section("Google 地圖在前景時") {
                Picker("訊息橫幅", selection: $draft.seconds) {
                    Text("只收入通知清單").tag(0)
                    ForEach([2,3,5], id: \.self) { Text("\($0) 秒").tag($0) }
                }
            }.disabled(!loaded || hub.busy)
            Section {
                Button("套用到手錶") { hub.exchange(service, saving: draft.wireValue) }.disabled(!loaded || hub.busy || service.subscribers != 1)
                Button("重讀手錶設定") { hub.exchange(service) }.disabled(hub.busy || service.subscribers != 1)
                Text(hub.notice).font(.footnote)
            } footer: { Text("關閉自訂時沿用錶上提醒。勿擾、通知權限及系統頻道設定優先。") }
        }.navigationTitle("通知與來電")
        .onReceive(hub.$settings) { if let value = $0 { draft = AlertEditorDraft(value); loaded = true } }
        .task(id: service.subscribers) {
            loaded = false
            hub.invalidateAlertSession()
            if demo { draft = AlertEditorDraft(); loaded = true; return }
            guard service.subscribers == 1 else { return }
            // A thumbnail or snapshot can still own the outgoing queue just after reconnecting.
            for _ in 0..<12 {
                guard !Task.isCancelled else { return }
                hub.exchange(service)
                if hub.busy || hub.settings != nil { return }
                do { try await Task.sleep(for:.milliseconds(500)) } catch { return }
            }
        }
    }

    private func sourceSection(_ title: String, id: String, editing: Binding<AlertSourceDraft>) -> some View {
        Section(title) {
            Toggle("自訂提醒", isOn: editing.custom).accessibilityIdentifier("custom-" + id)
            if editing.wrappedValue.custom {
                Toggle("接收通知", isOn: editing.flags.enabled).accessibilityIdentifier("receive-" + id)
                if editing.wrappedValue.flags.enabled {
                    Toggle("震動", isOn: editing.flags.vibrate).accessibilityIdentifier("vibrate-" + id)
                    Toggle("亮螢幕", isOn: editing.flags.wake)
                    Toggle("顯示姓名與內容", isOn: editing.flags.details)
                }
            }
        }.disabled(!loaded || hub.busy)
    }
}

struct WatchPowerView: View {
    @ObservedObject var hub: WatchHub
    @ObservedObject var model: WatchLinkModel
    var segments: [[BatterySample]] {
        var groups: [[BatterySample]] = []
        for item in hub.samples {
            if let last = groups.last?.last, item.id-last.id < 3_600_000, item.charging == last.charging {
                groups[groups.count-1].append(item)
            } else { groups.append([item]) }
        }
        return groups
    }
    var body: some View {
        List {
            Section("近七天電量") {
                if hub.samples.isEmpty { Text("收到手錶電量後開始記錄") }
                else {
                    Chart {
                        ForEach(segments, id: \.first?.id) { group in
                            ForEach(group) { sample in
                                LineMark(x:.value("時間", sample.date), y:.value("電量",sample.percent),
                                         series:.value("區段",String(group[0].id)))
                                    .foregroundStyle(sample.charging ? Color.green : Color.blue)
                                PointMark(x:.value("時間",sample.date), y:.value("電量",sample.percent))
                                    .symbolSize(8).foregroundStyle(sample.charging ? Color.green : Color.blue)
                            }
                        }
                    }.chartYScale(domain:0...100).frame(height:170)
                    Text("綠色為充電，藍色為使用中。失聯超過一小時會分段。").font(.footnote)
                    if let span = segments.last, let a = span.first, let b = span.last, !b.charging, b.id-a.id >= 900_000, a.percent >= b.percent {
                        let rate = Double(a.percent-b.percent)*3_600_000/Double(b.id-a.id)
                        Text("最近放電時段每小時約 \(rate, specifier:"%.1f")%")
                    }
                }
            }
            Section("最近回報") {
                ForEach(hub.samples.suffix(8).reversed()) { item in
                    HStack { Text(item.date, format:.dateTime.month().day().hour().minute()); Spacer(); Text("\(item.percent)%\(item.charging ? " ⚡" : "")") }
                }
            }
        }.navigationTitle("電量與續航")
    }
}

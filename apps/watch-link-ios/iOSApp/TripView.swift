import SwiftUI
import GoogleMaps
import WatchLinkCore

private struct GoogleTripPanel: View {
    @ObservedObject var trip: TripController
    @ObservedObject var service: PeripheralService
    @State private var editingKey = false
    @State private var key = ""

    var body: some View {
        VStack(spacing: 12) {
            if !trip.ready || editingKey {
                SecureField("Google Maps Platform API 金鑰", text: $key)
                    .textContentType(.password).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().textFieldStyle(.roundedBorder)
                Button("儲存金鑰") {
                    trip.configure(key)
                    key = ""
                    editingKey = false
                }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Text("金鑰需啟用 Navigation SDK for iOS 與 Maps SDK for iOS，儲存在這支 iPhone 的鑰匙圈。").font(.footnote)
            } else {
                DestinationMap(trip: trip)
                if !trip.active {
                    Text("長按地圖選擇目的地").font(.footnote)
                    Picker("交通方式", selection: $trip.walking) {
                        Text("步行").tag(true)
                        Text("開車").tag(false)
                    }.pickerStyle(.segmented)
                    Button("開始導航") { trip.start() }
                        .buttonStyle(.borderedProminent).disabled(trip.destination == nil)
                } else {
                    if let meters = trip.meters { Text("\(meters) 公尺").font(.title2.bold()) }
                    Button("結束導航") { trip.stop() }.buttonStyle(.bordered)
                }
                if service.subscribers == 0 { Text("手錶尚未連上，重連後會顯示目前步驟。").font(.footnote) }
            }
            if !trip.instruction.isEmpty { Text(trip.instruction).multilineTextAlignment(.center) }
        }
        .toolbar {
            if trip.ready && !trip.active { Button(editingKey ? "取消" : "更換金鑰") { editingKey.toggle(); key = "" } }
        }
    }
}

private struct DestinationMap: UIViewRepresentable {
    @ObservedObject var trip: TripController

    func makeCoordinator() -> Coordinator { Coordinator(trip) }

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        let center = trip.destination ?? trip.location.location?.coordinate ??
            CLLocationCoordinate2D(latitude: 23.7, longitude: 120.96)
        options.camera = GMSCameraPosition.camera(withTarget: center, zoom: trip.location.location == nil && trip.destination == nil ? 7 : 15)
        let map = GMSMapView(options: options)
        map.delegate = context.coordinator
        trip.location.requestWhenInUseAuthorization()
        map.isMyLocationEnabled = true
        map.settings.myLocationButton = true
        return map
    }

    func updateUIView(_ map: GMSMapView, context: Context) {
        if let destination = trip.destination {
            context.coordinator.pin.position = destination
            context.coordinator.pin.map = map
        }
    }

    final class Coordinator: NSObject, GMSMapViewDelegate {
        let trip: TripController
        let pin = GMSMarker()
        init(_ trip: TripController) { self.trip = trip }
        func mapView(_ mapView: GMSMapView, didLongPressAt coordinate: CLLocationCoordinate2D) {
            if !trip.active { trip.destination = coordinate }
        }
    }
}

/// 導航頁：先選路線來源，再設定目的地。開始後可以把 iPhone 收起來，由手錶顯示轉彎與距離。
struct TripView: View {
    @ObservedObject var trip: TripController
    @ObservedObject var apple: AppleTripController
    @ObservedObject var service: PeripheralService
    @ObservedObject var model: WatchLinkModel
    @State private var engine = "watch"

    var body: some View {
        VStack(spacing: 12) {
            Picker("導航方式", selection: $engine) {
                Text("手錶 Google 地圖").tag("watch")
                Text("手機導航").tag("phone")
            }.pickerStyle(.segmented).disabled(trip.active || apple.active)
            if engine == "watch" {
                WatchMapsPanel(search:apple, service:service, model:model, hub:model.hub)
            } else {
                PhoneNavigationPanel(trip:trip,apple:apple,service:service)
            }
        }.padding().navigationTitle("導航")
        .onAppear { if trip.active || apple.active { engine = "phone" } }
    }
}

private struct PhoneNavigationPanel: View {
    @ObservedObject var trip: TripController
    @ObservedObject var apple: AppleTripController
    @ObservedObject var service: PeripheralService
    @State private var source = "maps"

    var body: some View {
        VStack {
            Picker("手機路線來源",selection:$source) {
                Text("Google 地圖").tag("maps")
                Text("Apple 地圖").tag("apple")
                Text("Google SDK").tag("sdk")
            }.pickerStyle(.segmented).disabled(trip.active || apple.active)
            if source == "maps" {
                Link("開啟 iPhone Google 地圖", destination: URL(string:"https://www.google.com/maps/")!)
                Text("此入口在手機上使用 Google 地圖。要從手機操作手錶，請選上方「手錶 Google 地圖」。").font(.footnote)
            } else if source == "sdk" {
                Text("Google SDK 需使用已啟用計費的個人金鑰。").font(.footnote)
                GoogleTripPanel(trip:trip,service:service)
            } else { AppleTripPanel(trip:apple,service:service) }
        }.onAppear { if trip.active { source = "sdk" } else if apple.active { source = "apple" } }
    }
}

private struct WatchMapsPanel: View {
    @ObservedObject var search: AppleTripController
    @ObservedObject var service: PeripheralService
    @ObservedObject var model: WatchLinkModel
    @ObservedObject var hub: WatchHub
    @AppStorage("watch.hub.shared-map") private var sharedMap = ""
    @State private var mapLink = ""
    @State private var importNote = ""
    @State private var resolving = false
    @State private var confirm: AppleTripController.Place?

    var body: some View {
        List {
            Section {
                Button("打開手錶 Google 地圖") { service.requestWatchMap() }
                    .disabled(service.subscribers != 1 || service.mapPending)
                Text("手錶連上手機熱點後，可直接用 Google 地圖；雙按主畫面鍵可語音搜尋。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("工具箱藍牙", value:service.receivedRecently ? "手錶已回應" : "等待手錶回應")
                LabeledContent("手錶網路", value:networkText)
                NavigationLink("騎乘時的訊息提示") { WatchAlertView(hub:hub, service:service, demo:model.isDemo) }
            }
            Section("從手機選目的地") {
                HStack {
                    TextField("搜尋目的地",text:$search.query).submitLabel(.search).onSubmit { search.search() }
                    Button("搜尋") { search.search() }.disabled(search.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                if search.searching { ProgressView() }
                ForEach(search.results) { place in
                    Button {
                        confirm = place
                    } label: {
                        VStack(alignment:.leading) {
                            Text(place.name)
                            Text(place.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }.disabled(service.mapPending || search.searching)
                }
                Picker("交通方式",selection:$search.mode) {
                    ForEach(AppleTripController.Mode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                Text("地點由 iPhone 的 Apple 地圖搜尋，確認後由手錶 Google 地圖依座標規劃路線。")
                    .font(.footnote).foregroundStyle(.secondary)
                if service.subscribers == 0 { Text("請先連上手錶").foregroundStyle(.secondary) }
                if !service.mapNotice.isEmpty { Text(service.mapNotice).accessibilityIdentifier("watch-map-status") }
            }
            Section("常用目的地") {
                if hub.places.isEmpty { Text("選取地點後，可在確認視窗加入常用。").foregroundStyle(.secondary) }
                ForEach(hub.places) { saved in Button(saved.title) { confirm = saved.place } }.onDelete(perform:hub.remove)
            }
            Section("Google 地圖分享連結") {
                TextField("貼上地點連結", text:$mapLink).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button(resolving ? "讀取中…" : "辨認地點") { Task { await importLink() } }
                    .disabled(resolving || mapLink.isEmpty)
                if !importNote.isEmpty { Text(importNote).font(.footnote) }
                DisclosureGroup("從 Google 地圖的分享選單使用") {
                    Text("在 Apple「捷徑」新增「接收 Google 地圖地點」動作，輸入選「捷徑輸入」，開啟「在共享表單中顯示」。之後分享店家給這個捷徑，就會開啟工具箱供你確認。")
                }.font(.footnote)
            }
        }.listStyle(.insetGrouped)
        .onChange(of:sharedMap, initial:true) { _, value in
            if !value.isEmpty { mapLink = value; sharedMap = ""; Task { await importLink() } }
        }
        .alert("在手錶開始導航？", isPresented: Binding(get:{ confirm != nil }, set:{ if !$0 { confirm = nil } }), presenting:confirm) { place in
            Button("在手錶開始導航") {
                let mode = search.mode == .scooter ? "l" : search.mode == .walk ? "w" : "d"
                service.requestWatchMap(coordinate:place.coordinate,mode:mode)
            }
            Button("加入常用目的地") { hub.save(place) }
            Button("取消",role:.cancel) {}
        } message: { place in Text(place.name + "\n" + place.detail + "\n" + search.mode.title) }
    }
    private var networkText: String {
        guard service.receivedRecently, let status = model.watchStatus,
              abs(Date().timeIntervalSince1970 - Double(status.atMs)/1000) < 90 else { return "等待回報" }
        switch status.network {
        case "wifi": return "Wi-Fi 可上網"
        case "online": return "可上網"
        case "offline": return "沒有網路"
        case "unverified": return "尚未確認可上網"
        default: return "無資料"
        }
    }
    @MainActor private func importLink() async {
        guard !resolving else { return }
        resolving = true; defer { resolving = false }
        do {
            let destination = try await SharedMapPlace.resolve(mapLink)
            if let point = destination.coordinate {
                confirm = .init(name:destination.name ?? "Google 地圖地點",
                                detail:String(format:"%.6f, %.6f",point.latitude,point.longitude), coordinate:point)
                importNote = "請核對目的地後再送到手錶"
            } else if let name = destination.name {
                search.query = name; search.search()
                importNote = "此連結提供名稱，請從搜尋結果核對地址。"
            }
        } catch { importNote = "無法確認目的地。請分享單一店家或圖釘，也可直接搜尋地址。" }
    }
}

private struct AppleTripPanel: View {
    @ObservedObject var trip: AppleTripController
    @ObservedObject var service: PeripheralService

    var body: some View {
        VStack(spacing: 12) {
            if trip.active {
                Text(TurnArrow.symbol(for: trip.instruction)).font(.system(size: 64))
                if let meters = trip.meters { Text("\(meters) 公尺").font(.title.bold()) }
                Text(trip.instruction).font(.title3).multilineTextAlignment(.center)
                Button("結束導航") { trip.stop() }.buttonStyle(.bordered)
                Text("可以把 iPhone 收起來了，手錶會顯示下一個轉彎。").font(.footnote).foregroundStyle(.secondary)
            } else {
                HStack {
                    TextField("搜尋目的地", text: $trip.query)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.search)
                        .onSubmit { trip.search() }
                    Button("搜尋") { trip.search() }
                        .disabled(trip.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if trip.searching { ProgressView() }
                List(trip.results) { place in
                    Button {
                        trip.destination = place
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name)
                                Text(place.detail).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if trip.destination == place { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
                Picker("交通方式", selection: $trip.mode) {
                    ForEach(AppleTripController.Mode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                if trip.mode == .scooter {
                    Text("機車：使用開車路線並避開高速公路與收費道路。Apple 地圖沒有機車專用路線，禁行機車的高架與地下道仍可能出現，請以現場標誌為準。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button("開始導航") { trip.start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(trip.destination == nil)
                if !trip.backgroundAllowed {
                    Button("允許背景定位（對手錶說話導航需要）") { trip.requestBackgroundAccess() }
                        .font(.footnote)
                }
                if !trip.speechAllowed {
                    Button("允許語音辨識（對手錶說話導航需要）") { trip.requestSpeechAccess() }
                        .font(.footnote)
                }
                if !trip.instruction.isEmpty { Text(trip.instruction).font(.footnote) }
            }
            if service.subscribers == 0 { Text("手錶尚未連上，重連後會顯示目前步驟。").font(.footnote) }
        }
    }
}

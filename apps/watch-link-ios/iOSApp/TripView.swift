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
    @AppStorage("watch.navEngine") private var engine = "apple"

    var body: some View {
        VStack(spacing: 12) {
            Picker("路線來源", selection: $engine) {
                Text("Apple 地圖").tag("apple")
                Text("Google").tag("google")
            }
            .pickerStyle(.segmented)
            .disabled(trip.active || apple.active)
            if engine == "google" {
                GoogleTripPanel(trip: trip, service: service)
            } else {
                AppleTripPanel(trip: apple, service: service)
            }
        }
        .padding()
        .navigationTitle("導航")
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

import CoreLocation
import Foundation
import MapKit
import WatchLinkCore

/// 用 Apple 地圖的路線做逐步導航，把下一個轉彎與距離送到手錶。不需要金鑰，也不收費。
/// 在 iPhone 設好目的地並開始後，就可以把手機收起來，之後由手錶顯示。
final class AppleTripController: NSObject, ObservableObject, CLLocationManagerDelegate {

    enum Mode: String, CaseIterable, Identifiable {
        case scooter, car, walk
        var id: String { rawValue }
        var title: String {
            switch self {
            case .scooter: return "機車"
            case .car: return "開車"
            case .walk: return "步行"
            }
        }
    }

    struct Place: Identifiable, Equatable {
        let id = UUID()
        let name: String
        let detail: String
        let coordinate: CLLocationCoordinate2D
        static func == (a: Place, b: Place) -> Bool { a.id == b.id }
    }

    private let bridge: PeripheralService
    private let location = CLLocationManager()
    private var tripID: UUID?
    private var steps: [MKRoute.Step] = []
    private var next = 0
    private var offRouteCount = 0
    private var rerouting = false
    private var refresh: Timer?
    private var lastSentMeters = -1
    private var lastSentText = ""
    private var phase = "ended"
    private var arrow = ""
    private var sketch: RouteSketch?
    private var pendingVoice: (query: String, nearest: Bool)?
    private var resolving = false
    private var candidates: [Place] = []
    private var choiceTimeout: Timer?

    @Published var query = ""
    @Published private(set) var results: [Place] = []
    @Published var destination: Place?
    @Published var mode: Mode = .scooter
    @Published private(set) var active = false
    @Published private(set) var instruction = ""
    @Published private(set) var meters: Int?
    @Published private(set) var searching = false
    @Published private(set) var speechAllowed = VoiceTranscriber.authorized

    init(service: PeripheralService) {
        bridge = service
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        location.activityType = .automotiveNavigation
    }

    // MARK: 目的地搜尋

    func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let here = location.location?.coordinate {
            request.region = MKCoordinateRegion(center: here, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self else { return }
            self.searching = false
            self.results = (response?.mapItems ?? []).prefix(8).map { item in
                Place(name: item.name ?? text, detail: item.placemark.title ?? "", coordinate: item.placemark.coordinate)
            }
            if self.results.isEmpty { self.instruction = "找不到這個地點" }
        }
    }

    // MARK: 開始與結束

    /// 背景定位：對手錶說話開始導航時 iPhone 通常在口袋裡，需要「永遠」的定位權限才能啟動。
    var backgroundAllowed: Bool { location.authorizationStatus == .authorizedAlways }

    func requestBackgroundAccess() {
        location.requestAlwaysAuthorization()
    }

    func requestSpeechAccess() {
        VoiceTranscriber.requestAccess { [weak self] allowed in self?.speechAllowed = allowed }
    }

    /// 手錶或 Siri 用語音送來目的地：先取得目前位置，再以該位置搜尋。
    /// 說「最近的加油站」「附近的餐廳」或只說類別時，挑距離最近的一間。
    func startByVoice(query text: String, mode name: String) {
        if active { stop("改為新的目的地") }
        let parsed = VoiceQuery.parse(text)
        mode = Mode(rawValue: name) ?? .scooter
        query = parsed.query
        destination = nil
        pendingVoice = parsed
        tripID = UUID()
        active = true
        // 先把聽到的原句顯示在手錶上，辨識錯了使用者才看得出來
        update("routing", parsed.nearest ? "聽到「\(text)」\n找最近的\(parsed.query)" : "聽到「\(text)」\n搜尋中")
        authorizeAndBegin()
    }

    private func resolveVoice(near here: CLLocation) {
        guard let pending = pendingVoice, let id = tripID, !resolving else { return }
        resolving = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = pending.query
        let span: CLLocationDistance = pending.nearest ? 10_000 : 50_000
        request.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: span, longitudinalMeters: span)
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self, self.tripID == id else { return }
            self.resolving = false
            self.pendingVoice = nil
            var items = response?.mapItems ?? []
            func away(_ c: CLLocationCoordinate2D) -> CLLocationDistance {
                here.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            }
            if pending.nearest {
                items.sort { away($0.placemark.coordinate) < away($1.placemark.coordinate) }
            }
            guard !items.isEmpty else {
                self.stop("找不到「\(pending.query)」")
                return
            }
            let places = items.map { item in
                Place(name: item.name ?? pending.query, detail: item.placemark.title ?? "", coordinate: item.placemark.coordinate)
            }
            if !pending.nearest, places.count > 1 {
                // 同名地點有好幾個（例如不同院區、分店）：讓使用者在手錶上選，不替他猜
                let all = places.map { place in
                    PlaceChoice(name: place.name, detail: place.detail, meters: Int(away(place.coordinate)))
                }
                let order = PlaceChoices.order(all)
                if order.count > 1, self.bridge.send(PhoneCommand.choices(query: pending.query, items: order.map { all[$0] })) {
                    self.candidates = order.map { places[$0] }
                    self.update("routing", "請在手錶選擇地點")
                    self.choiceTimeout?.invalidate()
                    self.choiceTimeout = Timer.scheduledTimer(withTimeInterval: 90, repeats: false) { [weak self] _ in
                        guard let self, self.tripID == id, !self.candidates.isEmpty else { return }
                        self.stop("沒有選擇地點")
                    }
                    return
                }
            }
            self.go(to: places[0], from: here.coordinate)
        }
    }

    private func go(to place: Place, from origin: CLLocationCoordinate2D) {
        destination = place
        update("routing", place.detail.isEmpty ? "前往 \(place.name)" : "前往 \(place.name)\n\(place.detail)")
        route(from: origin)
    }

    /// 使用者在手錶清單上點了第 `index` 筆。
    func choose(_ index: Int) {
        guard active, candidates.indices.contains(index) else { return }
        let place = candidates[index]
        candidates = []
        choiceTimeout?.invalidate()
        choiceTimeout = nil
        // 有現成的位置就立刻規劃；沒有的話下一次定位更新會接手
        if let here = location.location {
            go(to: place, from: here.coordinate)
        } else {
            destination = place
        }
    }

    func start() {
        guard !active, destination != nil else { return }
        tripID = UUID()
        active = true
        update("routing", "正在取得目前位置")
        authorizeAndBegin()
    }

    private func authorizeAndBegin() {
        switch location.authorizationStatus {
        case .notDetermined:
            location.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            beginUpdates()
        default:
            stop("請在 iPhone 設定允許使用定位")
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard active, steps.isEmpty else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: beginUpdates()
        case .denied, .restricted: stop("定位權限已關閉")
        default: break
        }
    }

    private func beginUpdates() {
        // 手機鎖定或收進口袋後仍要繼續更新位置
        location.allowsBackgroundLocationUpdates = true
        location.pausesLocationUpdatesAutomatically = false
        location.showsBackgroundLocationIndicator = true
        location.startUpdatingLocation()
        refresh?.invalidate()
        refresh = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in self?.send(force: true) }
    }

    func stop(_ text: String = "導航已結束") {
        refresh?.invalidate()
        refresh = nil
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        sketch = nil
        pendingVoice = nil
        resolving = false
        candidates = []
        choiceTimeout?.invalidate()
        choiceTimeout = nil
        update("ended", text)
        tripID = nil
        steps = []
        next = 0
        offRouteCount = 0
        rerouting = false
        active = false
    }

    // MARK: 路線

    private func route(from origin: CLLocationCoordinate2D) {
        guard let destination, let id = tripID, !rerouting else { return }
        rerouting = true
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination.coordinate))
        switch mode {
        case .walk:
            request.transportType = .walking
        case .car:
            request.transportType = .automobile
        case .scooter:
            // Apple 地圖沒有機車模式：用開車路線並避開高速公路與收費道路
            request.transportType = .automobile
            request.highwayPreference = .avoid
            request.tollPreference = .avoid
        }
        MKDirections(request: request).calculate { [weak self] response, error in
            guard let self, self.tripID == id else { return }
            self.rerouting = false
            guard let found = response?.routes.first else {
                self.stop("規劃路線失敗：\(error?.localizedDescription ?? "沒有可用的路線")")
                return
            }
            self.steps = found.steps.filter { $0.polyline.pointCount > 0 }
            // 第一段通常是出發，下一個要提示的是第二段開頭的轉彎
            self.next = self.steps.count > 1 ? 1 : 0
            self.offRouteCount = 0
            if let here = self.location.location { self.advance(with: here) }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard active, let here = locations.last, here.horizontalAccuracy >= 0, here.horizontalAccuracy < 100 else { return }
        if steps.isEmpty {
            if pendingVoice != nil {
                resolveVoice(near: here)
                return
            }
            // 等使用者在手錶上選地點
            if !candidates.isEmpty { return }
            if !rerouting {
                update("routing", "正在規劃路線")
                route(from: here.coordinate)
            }
            return
        }
        advance(with: here)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if active && steps.isEmpty { update("routing", "等待定位訊號") }
    }

    private static func point(_ c: CLLocationCoordinate2D) -> GeoPoint {
        GeoPoint(latitude: c.latitude, longitude: c.longitude)
    }

    private static func path(_ step: MKRoute.Step) -> [GeoPoint] {
        var coordinates = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: step.polyline.pointCount)
        step.polyline.getCoordinates(&coordinates, range: NSRange(location: 0, length: step.polyline.pointCount))
        return coordinates.map(point)
    }

    private func advance(with here: CLLocation) {
        guard let destination, !steps.isEmpty else { return }
        let me = Self.point(here.coordinate)

        // 抵達
        if RouteMath.distance(me, Self.point(destination.coordinate)) < 30 {
            stop("已抵達目的地")
            return
        }

        // 已經通過下一個轉彎點，就往後推進
        while next < steps.count, let turn = Self.path(steps[next]).first, RouteMath.distance(me, turn) < 20 {
            next += 1
        }

        // 偏離路線：離目前與下一段都超過 60 公尺，連續 3 次就重新規劃
        let current = Self.path(steps[max(0, min(next, steps.count) - 1)])
        let upcoming = next < steps.count ? Self.path(steps[next]) : []
        let off = min(RouteMath.distance(from: me, toPath: current), RouteMath.distance(from: me, toPath: upcoming))
        if off > 60 {
            offRouteCount += 1
            if offRouteCount >= 3 {
                steps = []
                update("rerouting", "正在重新規劃路線")
                route(from: here.coordinate)
                return
            }
        } else {
            offRouteCount = 0
        }

        sketch = makeSketch(me: me, here: here, current: current)
        if next < steps.count, let turn = Self.path(steps[next]).first {
            let text = steps[next].instructions.isEmpty ? "繼續前進" : steps[next].instructions
            update("guiding", text, TurnArrow.symbol(for: text), RouteMath.displayMeters(RouteMath.distance(me, turn)))
        } else {
            let remaining = RouteMath.distance(me, Self.point(destination.coordinate))
            update("guiding", "前往 \(destination.name)", "⚑", RouteMath.displayMeters(remaining))
        }
    }

    /// 前方路線的簡化形狀：目前這一段剩下的部分，加上接下來的兩段。
    private func makeSketch(me: GeoPoint, here: CLLocation, current: [GeoPoint]) -> RouteSketch {
        var nearest = 0
        var best = Double.infinity
        for (index, point) in current.enumerated() {
            let d = RouteMath.distance(me, point)
            if d < best { best = d; nearest = index }
        }
        var ahead = Array(current.dropFirst(nearest + 1))
        var index = next
        while index < steps.count, index < next + 2 {
            ahead.append(contentsOf: Self.path(steps[index]))
            index += 1
        }
        // 有在移動就用實際行進方向，否則用路線的方向
        var heading = here.course
        if heading < 0 || here.speed < 1 {
            heading = ahead.first { RouteMath.distance(me, $0) > 5 }.map { RouteSketch.bearing(me, $0) } ?? 0
        }
        let turn = next < steps.count ? Self.path(steps[next]).first : nil
        return RouteSketch.build(position: me, heading: heading, ahead: ahead, turn: turn)
    }

    // MARK: 送到手錶

    private func update(_ state: String, _ text: String, _ symbol: String = "", _ distance: Int? = nil) {
        phase = state
        instruction = text
        arrow = symbol
        meters = distance
        send(force: false)
    }

    private func send(force: Bool) {
        guard let tripID else { return }
        let value = meters ?? -1
        // 文字沒變、距離變化不到 10 公尺就不重送，省電也避免手錶畫面一直閃
        if !force, instruction == lastSentText, abs(value - lastSentMeters) < 10 { return }
        lastSentText = instruction
        lastSentMeters = value
        var payload: [String: Any] = ["t": "navigation", "trip": tripID.uuidString, "state": phase,
                                      "text": instruction, "arrow": arrow]
        if let meters { payload["meters"] = meters }
        if phase == "guiding", let sketch {
            payload["path"] = sketch.points
            if !sketch.turn.isEmpty { payload["turn"] = sketch.turn }
        }
        if let data = try? JSONSerialization.data(withJSONObject: payload) { bridge.publishTrip(data) }
    }
}

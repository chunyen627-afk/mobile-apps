import Contacts
import EventKit
import Foundation
import UIKit
import UserNotifications
import WatchLinkCore

struct Place: Identifiable, Equatable {
    let name: String
    let latitude: Double
    let longitude: Double
    var id: String { name }

    static let all: [Place] = [
        Place(name: "台北", latitude: 25.033, longitude: 121.565),
        Place(name: "新北", latitude: 25.012, longitude: 121.465),
        Place(name: "桃園", latitude: 24.994, longitude: 121.301),
        Place(name: "新竹", latitude: 24.804, longitude: 120.971),
        Place(name: "台中", latitude: 24.148, longitude: 120.674),
        Place(name: "嘉義", latitude: 23.480, longitude: 120.449),
        Place(name: "台南", latitude: 22.999, longitude: 120.227),
        Place(name: "高雄", latitude: 22.627, longitude: 120.301),
        Place(name: "宜蘭", latitude: 24.757, longitude: 121.753),
        Place(name: "花蓮", latitude: 23.991, longitude: 121.611),
        Place(name: "台東", latitude: 22.758, longitude: 121.144),
    ]
}

/// App 的狀態：設定、天氣、行事曆，以及要送給手錶的資料。
@MainActor
final class WatchLinkModel: ObservableObject {
    /// 給捷徑使用：目前執行中的手錶連結。
    static weak var shared: WatchLinkModel?
    let gallery = GallerySettings()
    let hub = WatchHub()
    let service = PeripheralService()
    lazy var trip = TripController(service: service)
    lazy var appleTrip = AppleTripController(service: service)
    private let store = EKEventStore()
    private let defaults = UserDefaults.standard

    @Published var placeName: String {
        didSet {
            defaults.set(placeName, forKey: "place")
            weather = nil
        }
    }
    @Published var calendarEnabled: Bool {
        didSet { defaults.set(calendarEnabled, forKey: "calendarEnabled") }
    }
    @Published var weather: WeatherInfo?
    @Published var weatherError: String?
    @Published var events: [EventInfo] = []
    @Published var calendarAuthorized = false
    @Published var watchStatus: WatchStatus?
    @Published var stepHistory: [String: Int] = [:]
    @Published var stepGoal: Int {
        didSet { defaults.set(stepGoal, forKey: "watch.stepGoal") }
    }
    @Published var findingWatch = false
    @Published var contactsAuthorized = false
    @Published var contactsMessage: String?

    @Published private(set) var health = HealthHistory()
    @Published private(set) var healthError: String?
    private let healthFile = WatchHealthFile(file: URL.applicationSupportDirectory
        .appendingPathComponent("WatchHealth/history.json"))
    let routeLibrary = WorkoutRouteLibrary()
    let isDemo: Bool

    init() {
        isDemo = ProcessInfo.processInfo.arguments.contains("-uiTestDemo")
        placeName = defaults.string(forKey: "place") ?? "台北"
        calendarEnabled = defaults.bool(forKey: "calendarEnabled")
        let savedGoal = defaults.integer(forKey: "watch.stepGoal")
        stepGoal = savedGoal > 0 ? savedGoal : 8000
        stepHistory = (defaults.dictionary(forKey: "watch.stepHistory") as? [String: Int]) ?? [:]
        UIDevice.current.isBatteryMonitoringEnabled = true
        if isDemo {
            loadDemo()
        } else {
            calendarAuthorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
            contactsAuthorized = CNContactStore.authorizationStatus(for: .contacts) == .authorized
            service.snapshotProvider = { [weak self] in
                await self?.makeSnapshot() ?? Snapshot(nowMs: 0, battery: -1, weather: nil, events: [])
            }
            service.onWatchMessage = { [weak self] message in
                Task { @MainActor in self?.handle(message) }
            }
            Task {
                do { health = try await healthFile.load() }
                catch { healthError = "無法讀取手機上的健康紀錄" }
            }
            service.onFaceReply = { [weak self] reply in
                Task { @MainActor in self?.gallery.acknowledge(reply) }
            }
            service.onAlertReply = { [weak self] reply in
                Task { @MainActor in self?.hub.reply(reply) }
            }
            service.start()
        }
        WatchLinkModel.shared = self
    }

    // MARK: 手錶狀態、活動與互找

    var todaySteps: Int { max(0, watchStatus?.steps ?? stepHistory[StepHistory.dayKey(Date(), calendar: .current)] ?? 0) }

    var streak: Int { StepHistory.streak(stepHistory, goal: stepGoal, today: Date(), calendar: .current) }

    var recentSteps: [Int] { StepHistory.recent(stepHistory, days: 7, today: Date(), calendar: .current) }

    private let transcriber = VoiceTranscriber()

    /// 手錶送來一段錄音：在 iPhone 辨識成文字後傳回手錶，由使用者在手錶上確認或重講。
    /// 確認後手錶會另外送 navigate 訊息，這裡不直接開始導航。
    private func handleVoice(_ audio: Data) {
        transcriber.transcribe(audio) { [weak self] text, problem in
            guard let self else { return }
            self.service.send(PhoneCommand.heard(text: text ?? "", problem: problem ?? ""))
        }
    }

    private func handle(_ message: WatchMessage) {
        switch message {
        case .camera: break // Camera messages are routed with their requesting Bluetooth central.
        case .route(let page):
            Task { await routeLibrary.receive(page, link: service) }
        case .health(let batch):
            Task {
                do {
                    health = try await healthFile.receive(batch, now: Date())
                    healthError = nil
                    service.send(batch.acknowledgement)
                } catch {
                    healthError = "手機尚未存妥，手錶會在下次同步重送"
                }
            }
        case .status(let status):
            watchStatus = status
            hub.record(status)
            stepHistory = StepHistory.record(stepHistory, day: StepHistory.dayKey(Date(), calendar: .current), steps: status.steps)
            defaults.set(stepHistory, forKey: "watch.stepHistory")
        case .findPhone:
            ringPhone()
        case .navigate(let query, let mode):
            appleTrip.startByVoice(query: query, mode: mode)
        case .stopNavigation:
            if appleTrip.active { appleTrip.stop() }
        case .choose(let index):
            appleTrip.choose(index)
        case .voice(let audio):
            handleVoice(audio)
        case .sync:
            break
        }
    }

    /// 讓手錶響鈴震動，或停止。手錶沒連線時回傳 false。
    @discardableResult
    func findWatch(on: Bool) -> Bool {
        let sent = service.send(PhoneCommand.findWatch(on: on))
        findingWatch = sent && on
        return sent
    }

    /// 把聯絡人的姓名與電話送到手錶，讓手錶的電話 App 顯示來電者名字。
    func sendContacts() async {
        let store = CNContactStore()
        if !contactsAuthorized {
            contactsAuthorized = (try? await store.requestAccess(for: .contacts)) ?? false
        }
        guard contactsAuthorized else {
            contactsMessage = "沒有聯絡人權限"
            return
        }
        let entries: [ContactEntry] = await Task.detached { () -> [ContactEntry] in
            var found: [ContactEntry] = []
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor]
            let request = CNContactFetchRequest(keysToFetch: keys)
            try? store.enumerateContacts(with: request) { contact, _ in
                let person = (contact.familyName + contact.givenName).trimmingCharacters(in: .whitespaces)
                let name = person.isEmpty ? contact.organizationName : person
                found.append(ContactEntry(name: name, phones: contact.phoneNumbers.map { $0.value.stringValue }))
            }
            return found
        }.value
        let usable = entries.filter { !$0.name.isEmpty && !$0.phones.isEmpty }.count
        if service.send(ContactPayload.encode(entries)) {
            contactsMessage = "已送出 \(min(usable, 500)) 位聯絡人，請在手錶上允許寫入"
        } else {
            contactsMessage = "手錶沒有連線，尚未送出"
        }
    }

    /// 手錶在找這支 iPhone：以通知鈴聲提醒。靜音或專注模式下系統可能不出聲。
    private func ringPhone() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "手錶正在找這支 iPhone"
            content.body = "點一下即可停止。"
            content.sound = .defaultRingtone
            center.add(UNNotificationRequest(identifier: "watch.findPhone", content: content, trigger: nil))
        }
    }

    var place: Place { Place.all.first { $0.name == placeName } ?? Place.all[0] }

    private func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    /// 手錶要資料時呼叫。天氣 30 分鐘內用快取，避免每次都連網。
    func makeSnapshot() async -> Snapshot {
        if weather == nil || nowMs() - (weather?.fetchedAtMs ?? 0) > 30 * 60 * 1000 {
            await refreshWeather()
        }
        refreshEvents()
        let level = UIDevice.current.batteryLevel
        return Snapshot(
            nowMs: nowMs(),
            battery: level < 0 ? -1 : Int((level * 100).rounded()),
            weather: weather,
            events: events
        )
    }

    func refreshWeather() async {
        let target = place
        guard let url = OpenMeteo.url(latitude: target.latitude, longitude: target.longitude) else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            if let parsed = OpenMeteo.parse(data, place: target.name, fetchedAtMs: nowMs()) {
                weather = parsed
                weatherError = nil
            } else {
                weatherError = "天氣資料格式無法解析"
            }
        } catch {
            weatherError = "無法取得天氣：\(error.localizedDescription)"
        }
    }

    func requestCalendarAccess() async {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        calendarAuthorized = granted
        if granted {
            calendarEnabled = true
            refreshEvents()
        }
    }

    func refreshEvents() {
        guard calendarEnabled, calendarAuthorized else {
            events = []
            return
        }
        let now = Date()
        let end = now.addingTimeInterval(7 * 24 * 3600)
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let found = store.events(matching: predicate).map { e in
            EventInfo(
                title: e.title ?? "",
                startMs: Int64(e.startDate.timeIntervalSince1970 * 1000),
                endMs: Int64(e.endDate.timeIntervalSince1970 * 1000),
                allDay: e.isAllDay,
                location: e.location ?? ""
            )
        }
        events = EventPicker.upcoming(found, nowMs: nowMs(), limit: 5)
    }

    private func loadDemo() {
        let now = nowMs()
        weather = WeatherInfo(place: "台北", tempC: 22.4, code: 80, text: "陣雨", highC: 25.1, lowC: 19.3, rainPercent: 65, fetchedAtMs: now)
        calendarAuthorized = true
        calendarEnabled = true
        events = [
            EventInfo(title: "示範行程：週會", startMs: now + 3_600_000, endMs: now + 7_200_000, allDay: false, location: "會議室"),
            EventInfo(title: "示範行程：晚餐", startMs: now + 18_000_000, endMs: now + 21_600_000, allDay: false, location: ""),
        ]
        service.stateText = "示範模式（未啟動藍牙）"
        watchStatus = WatchStatus(battery: 76, charging: false, steps: 5230, atMs: now)
        let today = Date()
        for (offset, steps) in [9100, 8400, 10250, 7600, 8800, 9300].enumerated() {
            if let day = Calendar.current.date(byAdding: .day, value: -(offset + 1), to: today) {
                stepHistory[StepHistory.dayKey(day, calendar: .current)] = steps
            }
        }
    }
}

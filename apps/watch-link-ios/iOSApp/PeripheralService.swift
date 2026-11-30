import CoreLocation
import CoreBluetooth
import Foundation
import WatchLinkCore

/// 在 iPhone 上發佈一個藍牙服務，讓已配對的手錶來要資料。
/// 手錶寫入請求時，系統會把背景中的 App 喚醒約 10 秒，足夠回覆一次。
final class PeripheralService: NSObject, ObservableObject, CBPeripheralManagerDelegate {

    static let serviceUUID = CBUUID(string: "5F2A0001-8C1D-4B6E-9A37-D4E1C0B2A6F3")
    static let rxUUID = CBUUID(string: "5F2A0002-8C1D-4B6E-9A37-D4E1C0B2A6F3")
    static let txUUID = CBUUID(string: "5F2A0003-8C1D-4B6E-9A37-D4E1C0B2A6F3")

    @Published var stateText = "尚未啟動"
    @Published var subscribers = 0
    @Published private(set) var receivedRecently = false
    private var lastMessageUptime: TimeInterval?
    private var lastProbeUptime: TimeInterval?
    private var sessionGeneration = 0
    @Published var lastSync: Date?
    @Published var syncCount = 0

    /// 由 App 提供目前要送給手錶的資料。
    var snapshotProvider: (() async -> Snapshot)?
    /// 手錶送來、不是要資料的訊息（狀態回報、尋找手機）。
    var onWatchMessage: ((WatchMessage) -> Void)?

    private var manager: CBPeripheralManager?
    private var tx: CBMutableCharacteristic?
    private var restoredService: CBMutableService?
    private var serviceReady = false
    private var advertisingRequested = false
    private var incoming: [UUID: Reassembler] = [:]
    private var cameraOutput: (peer: CBCentral, chunks: ArraySlice<Data>)?
    private var peers: [UUID: CBCentral] = [:]
    private var pending: [Data] = []
    private var chunkSize = 20
    private var latestTrip: Data?
    private var queuedTrip: Data?

    func publishTrip(_ data: Data) {
        latestTrip = data
        guard subscribers > 0 else { return }
        queuedTrip = data
        flush()
    }

    /// 送一則指令給手錶。手錶沒連線時回傳 false。
    @discardableResult
    func send(_ data: Data) -> Bool {
        guard subscribers > 0 else { return false }
        pending.append(contentsOf: Framing.split(data, maxChunk: chunkSize))
        flush()
        return true
    }

    @Published private(set) var mapNotice = ""
    @Published private(set) var mapPending = false
    private var mapRequest: UUID?
    func requestWatchMap(coordinate: CLLocationCoordinate2D? = nil, mode: String = "l") {
        guard !mapPending else { return }
        let request = UUID()
        var message: [String:Any] = ["t":"open_watch_map", "request":request.uuidString,
                                     "atMs":Int64(Date().timeIntervalSince1970 * 1000), "action":"open"]
        if let coordinate {
            guard CLLocationCoordinate2DIsValid(coordinate), ["l","d","w"].contains(mode) else { return }
            message["action"] = "navigate"
            message["lat"] = coordinate.latitude
            message["lon"] = coordinate.longitude
            message["mode"] = mode
        }
        guard let bytes = try? JSONSerialization.data(withJSONObject:message), sendPairedCommand(bytes) else {
            mapNotice = "請先確認手錶已連線，等目前傳輸完成後再試。"
            return
        }
        mapPending = true; mapRequest = request; mapNotice = "等待手錶回應…"
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self] in
            guard let self, self.mapRequest == request else { return }
            self.mapPending = false; self.mapRequest = nil
            self.mapNotice = "沒有收到確認，請先看手錶上的 Google 地圖。"
        }
    }
    private func receivedMapReply(_ reply:[String:Any]) {
        guard let id=mapRequest, (reply["request"] as? String).flatMap(UUID.init(uuidString:)) == id else { return }
        mapPending=false; mapRequest=nil
        switch reply["result"] as? String {
        case "visible": mapNotice="手錶 Google 地圖已開啟，請依錶上路線畫面指示。"
        case "notification": mapNotice="請在手錶點「開啟 Google 地圖」繼續。"
        case "missing": mapNotice="手錶未找到可用的 Google 地圖。"
        case "expired": mapNotice="指令已過期，請重新確認目的地。"
        default: mapNotice="手錶無法開啟地圖，請在手錶打開 Google 地圖。"
        }
    }

    var onAlertReply: (([String:Any]) -> Void)?
    var onFaceReply: (([String:Any]) -> Void)?

    func sendPairedCommand(_ data: Data) -> Bool {
        guard peers.count == 1, let peer = peers.values.first, cameraOutput == nil,
              pending.isEmpty, queuedTrip == nil else { return false }
        cameraOutput = (peer, Framing.split(data, maxChunk: max(20,peer.maximumUpdateValueLength))[...])
        flush()
        return true
    }

    func start() {
        guard manager == nil else { return }
        manager = CBPeripheralManager(
            delegate: self,
            queue: .main,
            options: [CBPeripheralManagerOptionRestoreIdentifierKey: "watchlink.peripheral"]
        )
    }

    /// Called only while the link page is visible and the phone is active.
    func checkConnection() {
        guard let manager, manager.state == .poweredOn, serviceReady else { return }
        restoreSubscribers()
        advertiseIfNeeded(manager)
        guard subscribers > 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let age = lastMessageUptime.map { now - $0 } ?? .infinity
        if age > 16 {
            receivedRecently = false
            stateText = lastProbeUptime == nil ? "正在確認手錶連線" : "等待手錶回應"
        }
        guard age >= 8, now - (lastProbeUptime ?? -.infinity) >= 8,
              pending.isEmpty, cameraOutput == nil, queuedTrip == nil else { return }
        lastProbeUptime = now
        _ = send(Data(#"{"t":"status_probe"}"#.utf8))
    }

    private func clearSession() {
        sessionGeneration += 1
        for id in peers.keys { Task { @MainActor in WatchCamera.shared.disconnected(id) } }
        pending.removeAll()
        peers.removeAll()
        incoming.removeAll()
        cameraOutput = nil
        queuedTrip = nil
        subscribers = 0
        tx = nil
        serviceReady = false
        advertisingRequested = false
        lastMessageUptime = nil
        lastProbeUptime = nil
        receivedRecently = false
    }

    // MARK: CBPeripheralManagerDelegate

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        clearSession()
        switch peripheral.state {
        case .poweredOn:
            if let restored = restoredService,
               restored.characteristics?.contains(where: { $0.uuid == Self.rxUUID && $0.properties.contains(.write) }) == true,
               let output = restored.characteristics?.first(where: { $0.uuid == Self.txUUID && $0.properties.contains(.notifyEncryptionRequired) }) as? CBMutableCharacteristic {
                tx = output
                restoredService = nil
                serviceReady = true
                stateText = "等待手錶連線"
                restoreSubscribers()
                advertiseIfNeeded(peripheral)
                checkConnection()
            } else {
                restoredService = nil
                publish(peripheral)
            }
        case .poweredOff:
            stateText = "藍牙未開啟"
        case .unauthorized:
            stateText = "沒有藍牙權限"
        case .unsupported:
            stateText = "此裝置不支援藍牙"
        default:
            stateText = "藍牙準備中"
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        let services = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService]
        restoredService = services?.first(where: { $0.uuid == Self.serviceUUID })
    }

    private func publish(_ peripheral: CBPeripheralManager) {
        peripheral.removeAllServices()
        let rx = CBMutableCharacteristic(
            type: Self.rxUUID,
            properties: [.write],
            value: nil,
            permissions: [.writeEncryptionRequired]
        )
        let tx = CBMutableCharacteristic(
            type: Self.txUUID,
            properties: [.notifyEncryptionRequired],
            value: nil,
            permissions: [.readEncryptionRequired]
        )
        let service = CBMutableService(type: Self.serviceUUID, primary: true)
        service.characteristics = [rx, tx]
        self.tx = tx
        peripheral.add(service)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard peripheral.state == .poweredOn, let tx,
              service.characteristics?.contains(where: { $0 === tx }) == true else { return }
        if let error {
            stateText = "服務發佈失敗：\(error.localizedDescription)"
            return
        }
        serviceReady = true
        stateText = "等待手錶連線"
        restoreSubscribers()
        advertiseIfNeeded(peripheral)
    }

    private func advertiseIfNeeded(_ peripheral: CBPeripheralManager) {
        guard !peripheral.isAdvertising, !advertisingRequested else { return }
        advertisingRequested = true
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.serviceUUID]])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        advertisingRequested = false
        if error != nil && peers.isEmpty { stateText = "藍牙廣播未就緒，等待重試" }
    }

    private func restoreSubscribers() {
        for central in tx?.subscribedCentrals ?? [] where peers[central.identifier] == nil {
            register(central)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        guard peripheral.state == .poweredOn, characteristic === tx else { return }
        register(central)
    }

    private func register(_ central: CBCentral) {
        guard peers[central.identifier] == nil else { return }
        chunkSize = max(20, central.maximumUpdateValueLength)
        peers[central.identifier] = central
        subscribers = peers.count
        stateText = "正在確認手錶連線"
        queuedTrip = latestTrip
        flush()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard characteristic === tx else { return }
        peers.removeValue(forKey: central.identifier)
        incoming.removeValue(forKey: central.identifier)
        if cameraOutput?.peer.identifier == central.identifier { cameraOutput = nil }
        Task { @MainActor in WatchCamera.shared.disconnected(central.identifier) }
        subscribers = peers.count
        if subscribers == 0 {
            sessionGeneration += 1
            receivedRecently = false
            lastMessageUptime = nil
            lastProbeUptime = nil
            pending.removeAll()
            queuedTrip = nil
            incoming.removeAll()
            stateText = "等待手錶連線"
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        if serviceReady { restoreSubscribers() }
        for request in requests where request.characteristic.uuid == Self.rxUUID {
            chunkSize = max(20, request.central.maximumUpdateValueLength)
            if let value = request.value, let message = incoming[request.central.identifier, default: Reassembler()].feed(value) {
                handle(message, peer: request.central.identifier)
            }
        }
        if let first = requests.first {
            peripheral.respond(to: first, withResult: .success)
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        flush()
    }

    // MARK: 訊息

    private func handle(_ message: Data, peer: UUID) {
        if peers[peer] != nil, message.first == 123,
           let reply = (try? JSONSerialization.jsonObject(with:message)) as? [String:Any],
           let type = reply["t"] as? String {
            switch type {
            case "face_ack", "face_thumb": markPeerActive(); onFaceReply?(reply); return
            case "alert_reply": markPeerActive(); onAlertReply?(reply); return
            case "watch_map_ack": markPeerActive(); receivedMapReply(reply); return
            default: break
            }
        }
        guard let parsed = WatchMessage.parse(message) else { return }
        if peers[peer] != nil { markPeerActive() }
        if case let .camera(op, id, shot) = parsed {
            guard peers[peer] != nil else { return }
            Task { @MainActor in WatchCamera.shared.command(op, id: id, shot: shot, peer: peer, link: self) }
            return
        }
        guard parsed == .sync else {
            onWatchMessage?(parsed)
            return
        }
        guard let provider = snapshotProvider else { return }
        let generation = sessionGeneration
        Task { @MainActor in
            let snapshot = await provider()
            guard self.sessionGeneration == generation, self.peers[peer] != nil else { return }
            self.pending.append(contentsOf: Framing.split(snapshot.encoded(), maxChunk: self.chunkSize))
            self.flush()
            self.lastSync = Date()
            self.syncCount += 1
        }
    }

    private func markPeerActive() {
        lastMessageUptime = ProcessInfo.processInfo.systemUptime
        receivedRecently = true
        stateText = "手錶已連線"
    }

    // Only the requesting encrypted subscriber receives viewfinder pixels.
    func sendCamera(_ object: [String: String], to id: UUID) {
        guard let peer = peers[id], cameraOutput == nil, pending.isEmpty, queuedTrip == nil,
              let bytes = try? JSONSerialization.data(withJSONObject: object) else { return }
        cameraOutput = (peer, Framing.split(bytes, maxChunk: max(20, peer.maximumUpdateValueLength))[...])
        flush()
    }

    private func flush() {
        guard let manager, let tx else { return }
        while var packet = cameraOutput, let chunk = packet.chunks.first {
            guard manager.updateValue(chunk, for: tx, onSubscribedCentrals: [packet.peer]) else { return }
            packet.chunks = packet.chunks.dropFirst()
            cameraOutput = packet.chunks.isEmpty ? nil : packet
        }
        while true {
            if pending.isEmpty, let data = queuedTrip {
                queuedTrip = nil
                pending = Framing.split(data, maxChunk: chunkSize)
            }
            guard let next = pending.first else { return }
            if manager.updateValue(next, for: tx, onSubscribedCentrals: nil) {
                pending.removeFirst()
            } else {
                // 佇列滿了，等系統呼叫 peripheralManagerIsReady 再繼續
                return
            }
        }
    }
}

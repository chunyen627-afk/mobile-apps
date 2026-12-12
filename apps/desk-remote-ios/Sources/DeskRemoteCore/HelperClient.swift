import Foundation

/// Where a PC's helper listens: a host name or IP address and a port, plain HTTP inside the
/// private ZeroTier network. No address is built into the app.
public struct HelperEndpoint: Equatable, Hashable, Sendable {
    public let host: String
    public let port: Int

    /// nil for an empty host, one with a scheme, path, spaces or credentials, or a bad port.
    public init?(host: String, port: Int) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:")
        guard !trimmed.isEmpty, trimmed.count <= 253,
              trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              !trimmed.hasPrefix("-"), !trimmed.hasPrefix("."),
              (1 ... 65535).contains(port)
        else { return nil }
        // A colon is only valid inside an IPv6 address.
        if trimmed.contains(":") && trimmed.filter({ $0 == ":" }).count < 2 { return nil }
        self.host = trimmed
        self.port = port
    }

    /// URL for a path made of already-validated segments plus query items.
    public func url(_ segments: [String], query: [URLQueryItem] = []) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host.contains(":") ? "[\(host)]" : host
        components.port = port
        components.percentEncodedPath = "/" + segments.map {
            $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
        }.joined(separator: "/")
        components.queryItems = query.isEmpty ? nil : query
        return components.url
    }
}

/// Why a request to the helper failed; `DeskText.failure` turns it into Chinese.
public enum HelperFailure: Error, Equatable, Sendable {
    case unauthorized
    case lockedOut
    case notFound(String?)
    case forbidden
    case readOnly
    /// Someone used the PC this many seconds ago; the phone may confirm and send anyway.
    case busyUser(Int?)
    case locked
    /// A UAC prompt waits on the PC; only someone at the PC can answer it (helper 0.5.12).
    case uac
    case promptChanged
    case badRequest(String?)
    case queueFull
    /// The PC refused this phone's approval signature (wrong or missing key for that PC).
    case badSignature
    case server(String?)
    case unreachable
    case timeout
    case badResponse
    case cancelled
}

/// Which of a PC's two addresses answered last: its ZeroTier address, or the local-network one
/// the helper reported (0.5.44) for a phone on the same Wi-Fi. `HelperClient.state()` sends to
/// both at once and keeps the winner for the other requests; a request that cannot reach the kept
/// address forgets it, so the next `state()` races again. Keyed by the PC's ZeroTier address.
///
/// Why: with the phone and the PC on the same office Wi-Fi, ZeroTier takes minutes to find the
/// direct path (both sit behind one NAT) and the relayed path in between times out, while the
/// local address answers at once (2026-11-11).
public final class RouteBook: @unchecked Sendable {
    public static let shared = RouteBook()
    private let lock = NSLock()
    private var lanWins: Set<String> = []

    public init() {}

    public func prefersLAN(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return lanWins.contains(key)
    }

    public func note(_ key: String, lanWon: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if lanWon { lanWins.insert(key) } else { lanWins.remove(key) }
    }

    public func forget(_ key: String) { note(key, lanWon: false) }
}

/// Reads one PC's helper. Every request carries `Authorization: Bearer <token>`, uses an
/// ephemeral session (no cookies, cache or stored credentials), never follows a redirect and
/// accepts at most 4 MB of JSON.
public struct HelperClient: Sendable {
    public let endpoint: HelperEndpoint
    /// The helper's address on the PC's local network, when the PC reported one (helper 0.5.44).
    public let lan: HelperEndpoint?
    private let token: String
    private let session: URLSession
    private let routes: RouteBook
    static let maxBytes = 4 * 1024 * 1024

    public init(endpoint: HelperEndpoint, token: String, session: URLSession? = nil, lan: HelperEndpoint? = nil,
                routes: RouteBook = .shared) {
        self.endpoint = endpoint
        self.lan = lan
        self.token = token
        self.session = session ?? Self.sharedSession
        self.routes = routes
    }

    /// The address the requests go to now: the local one while it is the one that answered last.
    public var active: HelperEndpoint { viaLAN ? (lan ?? endpoint) : endpoint }

    /// The local-network address is in use (shown as 「區網」 in the PC list).
    public var viaLAN: Bool { lan != nil && routes.prefersLAN(routeKey) }

    private var routeKey: String { "\(endpoint.host):\(endpoint.port)" }

    /// Sends the same request to the ZeroTier and the local-network address at once and returns
    /// the first answer, remembering which address gave it. Both failing throws the ZeroTier one's
    /// error (the phone's own network problems show there).
    private func racing<T: Sendable>(_ lan: HelperEndpoint,
                                     _ send: @escaping @Sendable (HelperEndpoint) async throws -> T) async throws -> T {
        let routes = routes, key = routeKey, primary = endpoint
        return try await withThrowingTaskGroup(of: (Bool, Result<T, any Error>).self) { group in
            for (isLAN, target) in [(false, primary), (true, lan)] {
                group.addTask {
                    do {
                        let value = try await send(target)
                        return (isLAN, .success(value))
                    } catch {
                        return (isLAN, .failure(error))
                    }
                }
            }
            var errors: [Bool: any Error] = [:]
            for try await (isLAN, result) in group {
                switch result {
                case .success(let value):
                    routes.note(key, lanWon: isLAN)
                    group.cancelAll()
                    return value
                case .failure(let error):
                    errors[isLAN] = error
                }
            }
            throw errors[false] ?? errors[true] ?? HelperFailure.unreachable
        }
    }

    /// One ephemeral session for every PC, so views can create clients freely.
    static let sharedSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 40
        configuration.waitsForConnectivity = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    public func state() async throws -> HelperState {
        guard let lan else { return try await get(["v1", "state"], timeout: 10) }
        return try await racing(lan) { target -> HelperState in try await self.get(["v1", "state"], timeout: 10, at: target) }
    }

    public func sessions(_ app: DeskApp, limit: Int = 50) async throws -> SessionList {
        try await get(["v1", app.rawValue, "sessions"], query: [URLQueryItem(name: "limit", value: String(limit))], timeout: 15)
    }

    /// Long-polls for events after `cursor` in `epoch`, waiting up to `wait` seconds.
    public func events(_ app: DeskApp, session id: String, after cursor: Int, epoch: String,
                       knownPrompt: String?, knownQuestion: String? = nil, wait: Int) async throws -> EventPage {
        try await get(["v1", app.rawValue, "sessions", id, "events"], query: [
            URLQueryItem(name: "after", value: String(cursor)),
            URLQueryItem(name: "epoch", value: epoch),
            URLQueryItem(name: "prompt", value: knownPrompt ?? ""),
            URLQueryItem(name: "question", value: knownQuestion ?? ""),
            URLQueryItem(name: "wait", value: String(wait)),
        ], timeout: TimeInterval(wait + 10))
    }

    /// Answers the option question waiting now, one `QuestionAnswer` per question.
    public func answerQuestion(_ app: DeskApp, session id: String, questionId: String, answers: [QuestionAnswer],
                               force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "answer"],
                       ActionRequest(questionId: questionId, answers: answers, force: force ? true : nil))
    }

    /// Codex: presses the card's own 略過 on the PC (helper 0.5.95; an older one answers 404).
    public func skipQuestion(_ app: DeskApp, session id: String, questionId: String,
                             force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "skip"],
                       ActionRequest(questionId: questionId, force: force ? true : nil))
    }

    /// Full text of an event the helper shortened.
    public func item(_ app: DeskApp, session id: String, item itemId: String) async throws -> String {
        let body: ItemText = try await get(["v1", app.rawValue, "sessions", id, "items", itemId], timeout: 15)
        return body.text
    }

    // MARK: - Actions on the PC's windows (each returns at once; follow the action for its result)

    /// Pastes `text` into the conversation on the PC and presses Enter. `clientMsgId` makes a
    /// retry safe: the helper sends one message per id.
    /// Photos go first, in order: one as `image` (every helper takes it), several as `images`.
    public func send(_ app: DeskApp, session id: String, text: String, clientMsgId: String, images: [Data] = [],
                     effort: String? = nil, force: Bool = false) async throws -> ActionStatus {
        let encoded = images.map { $0.base64EncodedString() }
        return try await post(["v1", app.rawValue, "sessions", id, "messages"],
                              ActionRequest(text: text, clientMsgId: clientMsgId, effort: effort, image: encoded.count == 1 ? encoded[0] : nil,
                                            images: encoded.count > 1 ? encoded : nil, force: force ? true : nil),
                              timeout: images.isEmpty ? 20 : 30 + 15 * TimeInterval(images.count))
    }

    /// Presses `button` in a window that popped up on the PC (one of `HelperState.shownPopups`).
    public func pressPopup(_ id: String, button: String) async throws -> ActionStatus {
        try await post(["v1", "popups", id, "press"], ActionRequest(button: button))
    }

    /// Picks a reasoning effort (one of `HelperState.efforts(app)`) in the conversation's menu.
    public func setEffort(_ app: DeskApp, session id: String, effort: String, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "effort"], ActionRequest(effort: effort, force: force ? true : nil))
    }

    /// Picks a permission mode (one of `HelperState.modes(app)`) for the conversation.
    public func setMode(_ app: DeskApp, session id: String, mode: String, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "mode"], ActionRequest(mode: mode, force: force ? true : nil))
    }

    /// Restarts the helper into the newer one on disk; it is back about 15 seconds later (0.5.30).
    public func restartHelper() async throws -> HelperRestart {
        try await post(["v1", "helper", "restart"], ActionRequest())
    }

    /// Presses Claude's own "重新啟動以更新" on the PC; it restarts Claude, ending its Claude Code sessions.
    public func updateApp(_ app: DeskApp, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "update"], ActionRequest(force: force ? true : nil))
    }

    /// Turns Codex's fast mode (the lightning switch) on or off, through the conversation's model menu.
    public func setFast(_ app: DeskApp, session id: String, on: Bool, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "fast"], ActionRequest(fast: on, force: force ? true : nil))
    }

    /// Presses the stop button of the conversation's running turn.
    public func stop(_ app: DeskApp, session id: String, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "stop"], ActionRequest(force: force ? true : nil))
    }

    /// A JPEG of the PC's whole desktop right now.
    public func screen() async throws -> Data {
        try await imageBytes(["v1", "screen"])
    }

    /// The next frame from the PC's webcam (helper 0.5.41): the PC opens the camera on the first
    /// call and closes it a few seconds after the last one. Small (data saver) unless `clear`
    /// asks for the bigger, sharper picture (helper 0.5.42).
    public func cameraFrame(clear: Bool = false) async throws -> Data {
        try await imageBytes(["v1", "camera", "frame"], query: clear ? [URLQueryItem(name: "clear", value: "1")] : [])
    }

    /// The light the PC watches in its camera picture and its last `days` days of changes
    /// (helper 0.5.45); `.notFound` when the PC watches none.
    public func light(days: Int = 1) async throws -> LightReport {
        try await get(["v1", "light"], query: [URLQueryItem(name: "days", value: String(days))], timeout: 15)
    }

    /// A picture from a conversation (a photo sent from here, a screenshot a tool took), by the
    /// id an event carries in `images`.
    public func image(_ app: DeskApp, session id: String, image imageId: String) async throws -> Data {
        try await imageBytes(["v1", app.rawValue, "sessions", id, "images", imageId])
    }

    private func imageBytes(_ path: [String], query: [URLQueryItem] = []) async throws -> Data {
        guard let url = active.url(path, query: query) else { throw HelperFailure.badResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: NoRedirect.shared)
        } catch {
            throw unreached(Self.failure(for: error))
        }
        guard let http = response as? HTTPURLResponse, data.count <= Self.maxBytes else { throw HelperFailure.badResponse }
        if http.statusCode == 200, (http.value(forHTTPHeaderField: "Content-Type") ?? "").hasPrefix("image/") {
            return data
        }
        let _: HelperErrorBody = try Self.decode(HelperErrorBody.self, status: http.statusCode == 200 ? 500 : http.statusCode,
                                                 data: data)
        throw HelperFailure.badResponse
    }

    /// Answers the permission question the PC shows now: allow once or deny, nothing broader.
    public func answer(_ app: DeskApp, session id: String, promptId: String, allow: Bool, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "permission"],
                       ActionRequest(promptId: promptId, decision: allow ? "allow_once" : "deny", force: force ? true : nil))
    }

    /// Starts a new conversation with `text` as its first message; `model`, `effort` and `mode`
    /// (from `HelperState.models(app)` / `efforts(app)` / `modes(app)`) are picked on its empty
    /// page first (helper 0.5.36; the mode from helper 0.5.97).
    public func newSession(_ app: DeskApp, text: String, clientMsgId: String, model: String? = nil, effort: String? = nil,
                           mode: String? = nil, images: [Data] = [], force: Bool = false) async throws -> ActionStatus {
        // Photos as in `send` (helper 0.5.60, capability "new-photos").
        let encoded = images.map { $0.base64EncodedString() }
        return try await post(["v1", app.rawValue, "sessions"],
                              ActionRequest(text: text, clientMsgId: clientMsgId, model: model, effort: effort, mode: mode,
                                            image: encoded.count == 1 ? encoded[0] : nil,
                                            images: encoded.count > 1 ? encoded : nil, force: force ? true : nil),
                              timeout: images.isEmpty ? 20 : 30 + 15 * TimeInterval(images.count))
    }

    /// Picks `model` (one of `HelperState.models(app)`) in the conversation's model menu on the PC.
    public func setModel(_ app: DeskApp, session id: String, model: String, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "model"], ActionRequest(model: model, force: force ? true : nil))
    }

    /// Brings the conversation up on the PC (to answer a question it is waiting on).
    public func openOnPC(_ app: DeskApp, session id: String, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "sessions", id, "open"], ActionRequest(force: force ? true : nil))
    }

    /// Shows the desktop app's window on the PC: starts it, or brings it back from the tray.
    public func launch(_ app: DeskApp, force: Bool = false) async throws -> ActionStatus {
        try await post(["v1", app.rawValue, "launch"], ActionRequest(force: force ? true : nil))
    }

    private struct DailyRequest: Encodable {
        let confirmation: String
        let startMining: Bool
    }

    public func returnToDaily(_ snapshot: DeskConsoleStatus) async throws -> ActionStatus {
        guard snapshot.canReturnDaily, let token = snapshot.dailyConfirmation,
              let running = snapshot.minerRunning else { throw HelperFailure.badResponse }
        return try await post(["v1", "hermes", "daily"],
                              body: DailyRequest(confirmation: token, startMining: !running), timeout: 20)
    }

    // MARK: - Administrator commands

    public func elevateList() async throws -> ElevateList {
        try await get(["v1", "elevate"], timeout: 15)
    }

    /// Approves with the phone's signature, or denies (no signature needed). Returns the new state.
    @discardableResult
    public func decideElevate(_ id: String, allow: Bool, signature: String?) async throws -> String? {
        guard let url = active.url(["v1", "elevate", id]) else { throw HelperFailure.badResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(ElevateDecision(decision: allow ? "allow" : "deny", hmac: signature))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let answer: DecisionAnswer = try await perform(request)
        return answer.state
    }

    public func action(_ id: String) async throws -> ActionStatus {
        try await get(["v1", "actions", id], timeout: 10)
    }

    /// Polls an action once a second until it finishes or `timeout` passes, reporting each change.
    public func follow(_ start: ActionStatus, timeout: TimeInterval = 90,
                       onUpdate: @MainActor (ActionStatus) -> Void = { _ in }) async throws -> ActionStatus {
        var current = start
        let deadline = Date().addingTimeInterval(timeout)
        while !current.finished && Date() < deadline {
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let next = try await action(current.id)
            if next != current { await onUpdate(next) }
            current = next
        }
        return current
    }

    // MARK: - Shared clipboard (helper 0.5.40, capability "clipboard")

    /// The shared clipboard folder's items, newest first. Short, so the next PC is tried soon
    /// when this one is off.
    public func clipboard(limit: Int = 30) async throws -> ClipboardList {
        try await get(["v1", "clipboard"], query: [URLQueryItem(name: "limit", value: String(limit))], timeout: 6)
    }

    /// The whole text of a long item.
    public func clipboardText(_ id: String) async throws -> String {
        let body: ItemText = try await get(["v1", "clipboard", "items", id], timeout: 15)
        return body.text
    }

    /// A picture item; `small` asks for the phone's copy (long side 1600 px at most).
    public func clipboardImage(_ id: String, small: Bool = true) async throws -> Data {
        try await imageBytes(["v1", "clipboard", "images", id], query: small ? [URLQueryItem(name: "small", value: "1")] : [])
    }

    /// Sends the phone's text: stored in the shared folder when `store`, and put into this PC's
    /// clipboard either way.
    public func sendClipboard(text: String, store: Bool = true) async throws -> ClipboardItem? {
        let put: ClipboardPut = try await post(["v1", "clipboard"], body: ClipboardRequest(text: text, store: store ? nil : false), timeout: 15)
        return put.item
    }

    /// Sends the phone's picture (JPEG or PNG bytes).
    public func sendClipboard(image: Data, store: Bool = true) async throws -> ClipboardItem? {
        let put: ClipboardPut = try await post(["v1", "clipboard"], body: ClipboardRequest(image: image.base64EncodedString(), store: store ? nil : false),
                                               timeout: 40)
        return put.item
    }

    /// Puts a stored item into this PC's clipboard.
    public func applyClipboard(_ id: String) async throws {
        let _: OkBody = try await post(["v1", "clipboard", "items", id, "apply"], body: ClipboardRequest(), timeout: 15)
    }

    private func post<T: Decodable>(_ segments: [String], _ body: ActionRequest, timeout: TimeInterval = 20) async throws -> T {
        try await post(segments, body: body, timeout: timeout)
    }

    private func post<B: Encodable, T: Decodable>(_ segments: [String], body: B, timeout: TimeInterval) async throws -> T {
        guard let url = active.url(segments) else { throw HelperFailure.badResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await perform(request)
    }

    /// `at` sends to that address instead of the active one (the race in `state()`).
    private func get<T: Decodable>(_ segments: [String], query: [URLQueryItem] = [], timeout: TimeInterval,
                                   at target: HelperEndpoint? = nil) async throws -> T {
        guard let url = (target ?? active).url(segments, query: query) else { throw HelperFailure.badResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        return try await perform(request, forgetting: target == nil)
    }

    /// The active address did not answer: stop preferring the local one, so the next `state()`
    /// races both again (the phone left that Wi-Fi).
    private func unreached(_ failure: HelperFailure) -> HelperFailure {
        if viaLAN, failure == .unreachable || failure == .timeout { routes.forget(routeKey) }
        return failure
    }

    private func perform<T: Decodable>(_ original: URLRequest, forgetting: Bool = true) async throws -> T {
        var request = original
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: NoRedirect.shared)
        } catch {
            throw forgetting ? unreached(Self.failure(for: error)) : Self.failure(for: error)
        }
        guard let http = response as? HTTPURLResponse, data.count <= Self.maxBytes else { throw HelperFailure.badResponse }
        return try Self.decode(T.self, status: http.statusCode, data: data)
    }

    /// Maps a status and body to the decoded value or a `HelperFailure`. Internal for tests.
    static func decode<T: Decodable>(_ type: T.Type, status: Int, data: Data) throws -> T {
        if status == 200 || status == 202 {
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw HelperFailure.badResponse
            }
        }
        let body = try? JSONDecoder().decode(HelperErrorBody.self, from: data)
        switch (status, body?.error) {
        case (401, _): throw HelperFailure.unauthorized
        case (429, "locked-out"): throw HelperFailure.lockedOut
        case (429, _): throw HelperFailure.queueFull
        case (409, "busy-user"): throw HelperFailure.busyUser(body?.idleSeconds)
        case (409, "prompt-changed"), (409, "question-changed"): throw HelperFailure.promptChanged
        case (423, "uac"): throw HelperFailure.uac
        case (423, _): throw HelperFailure.locked
        case (403, "bad-signature"): throw HelperFailure.badSignature
        case (410, _): throw HelperFailure.notFound(body?.message ?? "這個請求已經逾時")
        case (503, "elevate-unavailable"): throw HelperFailure.server(body?.message)
        case (400, _), (413, _): throw HelperFailure.badRequest(body?.message)
        case (403, _): throw HelperFailure.forbidden
        case (404, _): throw HelperFailure.notFound(body?.message)
        case (405, _): throw HelperFailure.readOnly
        default: throw HelperFailure.server(body?.message)
        }
    }

    static func failure(for error: Error) -> HelperFailure {
        if error is CancellationError { return .cancelled }
        guard let urlError = error as? URLError else { return .unreachable }
        switch urlError.code {
        case .cancelled: return .cancelled
        case .timedOut: return .timeout
        default: return .unreachable
        }
    }
}

/// Refuses every redirect: the helper never redirects, so one means something else answered.
final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = NoRedirect()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}

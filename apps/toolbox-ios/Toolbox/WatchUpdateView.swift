import SwiftUI
import Security
import UniformTypeIdentifiers

private struct WatchUpdateFailure: LocalizedError {
    var message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

private struct WatchPackageVersion: Identifiable, Decodable {
    let id: String
    let name: String
    let version: String?
    let code: Int
    let target: Int
}

private enum WatchUpdateIdentity {
    static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "toolbox.watch.wireless-update",
        kSecAttrAccount as String: "paired-watch"
    ]

    static func load() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw WatchUpdateFailure("無法從鑰匙圈讀取配對，請解鎖 iPhone。")
        }
        return data
    }

    static func save(_ data: Data) throws {
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attrs) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw WatchUpdateFailure("無法將配對儲存到 iPhone 鑰匙圈。") }
    }
}

@MainActor
private final class WatchUpdater: ObservableObject {
    @Published var versions = [WatchPackageVersion]()
    @Published var status = ""
    @Published var busy = false
    @Published var paired = false
    @Published var imported: Set<String> = []

    static let packages = [
        ("tw.royaloak.tourbillon", "原生錶面 1.4"),
        ("tw.royaloak.viewer", "流暢版 1.10.5"),
        ("io.github.chunyen627afk.watch7bridge", "橋接器 0.8.6")
    ]
    private func directory() throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        var dir = root.appendingPathComponent("WatchUpdates", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        return dir
    }

    func refreshLocal() {
        do {
            paired = try WatchUpdateIdentity.load() != nil
            let dir = try directory()
            imported = Set(Self.packages.map { $0.0 }.filter {
                FileManager.default.fileExists(atPath: dir.appendingPathComponent($0 + ".apk").path)
            })
        } catch { status = error.localizedDescription }
    }

    func loadBundledUpdates() {
        refreshLocal()
        let files = Self.packages.compactMap { id, _ in
            imported.contains(id) ? nil : Bundle.main.url(forResource: id, withExtension: "apk", subdirectory: "WatchUpdates")
        }
        if !files.isEmpty { perform("正在核對內附的更新檔…") { try await self.importFiles(files) } }
    }

    private func invoke(_ request: [String: Any]) async throws -> Data {
        let bytes = try JSONSerialization.data(withJSONObject: request)
        let result = try await Task.detached(priority: .userInitiated) {
            let string = String(decoding: bytes, as: UTF8.self)
            return try string.withCString { pointer -> Data in
                guard let output = watch_update_run(pointer) else { throw WatchUpdateFailure("手錶更新程序沒有回應。") }
                defer { watch_update_free(output) }
                return Data(bytes: output, count: strlen(output))
            }
        }.value
        struct Response: Decodable { let error: String? }
        if let message = try JSONDecoder().decode(Response.self, from: result).error {
            throw WatchUpdateFailure(message)
        }
        return result
    }

    func perform(_ label: String, _ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        status = label
        Task {
            defer { busy = false }
            do { try await operation() }
            catch { status = error.localizedDescription }
        }
    }

    func pair(host: String, port: Int, code: String) async throws {
        let data = try await invoke(["action": "pair", "host": host, "port": port, "code": code])
        try WatchUpdateIdentity.save(data)
        versions = []
        paired = true
        status = "配對成功。請回到手錶無線偵錯首頁，輸入連線埠並讀取版本。"
    }

    func readOrUpdate(host: String, port: Int, update: Bool) async throws {
        guard let data = try WatchUpdateIdentity.load() else { throw WatchUpdateFailure("請先與手錶配對。") }
        let request: [String: Any] = ["action": update ? "update" : "versions", "host": host, "port": port,
                                      "identity": try JSONSerialization.jsonObject(with: data), "directory": try directory().path]
        versions = []
        let reply = try await invoke(request)
        struct Reply: Decodable { let versions: [WatchPackageVersion] }
        versions = try JSONDecoder().decode(Reply.self, from: reply).versions
        status = versions.contains { $0.code < $0.target } ? "已從手錶讀回版本，可更新下列套件。" : "已從手錶確認，三個套件都已支援照片自由配置與外圈。"
    }

    func importFiles(_ urls: [URL]) async throws {
        let dir = try directory()
        defer { refreshLocal() }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let temp = dir.appendingPathComponent(UUID().uuidString + ".apk")
            defer { try? FileManager.default.removeItem(at: temp) }
            try await Task.detached(priority: .userInitiated) {
                let values = try url.resourceValues(forKeys: [.fileSizeKey])
                guard let size = values.fileSize, size > 0, size <= 64 * 1024 * 1024 else {
                    throw WatchUpdateFailure("請選擇已簽署的單一 APK，每檔上限 64 MB。")
                }
                try FileManager.default.copyItem(at: url, to: temp)
            }.value
            struct FileID: Decodable { let id: String }
            let result = try await invoke(["action":"identify", "path":temp.path])
            let id = try JSONDecoder().decode(FileID.self, from: result).id
            let target = dir.appendingPathComponent(id + ".apk")
            if FileManager.default.fileExists(atPath: target.path) {
                _ = try FileManager.default.replaceItemAt(target, withItemAt: temp)
            } else {
                try FileManager.default.moveItem(at: temp, to: target)
            }
        }
        status = "已核對並匯入更新檔。"
    }
}

struct WatchUpdateView: View {
    @StateObject private var updater = WatchUpdater()
    @AppStorage("watch.update.host") private var host = ""
    @AppStorage("watch.update.connectPort") private var connectPort = ""
    @State private var pairPort = ""
    @State private var code = ""
    @State private var showPairing = false
    @State private var importing = false
    @State private var confirm = false

    private var readyToUpdate: Bool {
        let needs = updater.versions.filter { $0.code < $0.target }
        return !needs.isEmpty && needs.allSatisfy { updater.imported.contains($0.id) }
    }

    var body: some View {
        Form {
            Section {
                TextField("手錶 IP 位址", text: $host).keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if !updater.paired || showPairing {
                    TextField("配對埠", text: $pairPort).keyboardType(.numberPad)
                    SecureField("六位配對碼", text: $code).keyboardType(.numberPad)
                    Button("配對這支手錶") {
                        guard let port = Int(pairPort) else { return }
                        updater.perform("正在與手錶配對…") {
                            try await updater.pair(host: host, port: port, code: code)
                            code = ""; showPairing = false
                        }
                    }.disabled(host.isEmpty || Int(pairPort) == nil || code.count != 6)
                } else {
                    Button("重新配對") { showPairing = true }
                }
                TextField("連線埠", text: $connectPort).keyboardType(.numberPad)
                Button("讀取手錶版本") {
                    guard let port = Int(connectPort) else { return }
                    updater.perform("正在讀取手錶版本…") { try await updater.readOrUpdate(host: host, port: port, update: false) }
                }.disabled(!updater.paired || host.isEmpty || Int(connectPort) == nil)
            } header: { Text("連接 Watch7") } footer: {
                Text("請先開啟手錶 Wi-Fi，讓兩台裝置連到同一網路。在手錶「開發人員選項 → 無線偵錯」點「使用配對碼配對裝置」。配對後回上一頁查看連線埠；兩個埠號可能不同。")
            }
            Section("更新檔") {
                ForEach(WatchUpdater.packages, id: \.0) { item in
                    LabeledContent(item.1, value: updater.imported.contains(item.0) ? "已備妥" : "待匯入")
                }
                Button("從「檔案」匯入已簽署 APK") { importing = true }
            }
            if !updater.versions.isEmpty {
                Section("手錶目前版本") {
                    ForEach(updater.versions) { pkg in
                        LabeledContent(pkg.name, value: "\(pkg.version ?? "未知")（\(pkg.code)）")
                    }
                    Button("更新手錶") { confirm = true }.disabled(!readyToUpdate)
                }
            }
            if !updater.status.isEmpty {
                Section { if updater.busy { ProgressView() }; Text(updater.status).textSelection(.enabled) }
            }
        }
        .disabled(updater.busy)
        .interactiveDismissDisabled(updater.busy)
        .navigationBarBackButtonHidden(updater.busy)
        .navigationTitle("更新手錶")
        .onAppear { updater.loadBundledUpdates() }
        .onChange(of: host) { _, _ in updater.versions = [] }
        .onChange(of: connectPort) { _, _ in updater.versions = [] }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                updater.perform("正在核對更新檔…") { try await updater.importFiles(urls) }
            }
        }
        .confirmationDialog("已開啟手錶 Wi-Fi，並要安裝相容的更新？", isPresented: $confirm, titleVisibility: .visible) {
            Button("開始更新") {
                guard let port = Int(connectPort) else { return }
                updater.perform("正在安裝並讀回版本，請保持工具箱在前景…") { try await updater.readOrUpdate(host: host, port: port, update: true) }
            }
            Button("取消", role: .cancel) {}
        }
    }
}

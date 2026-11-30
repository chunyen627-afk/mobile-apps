import Foundation
import SwiftUI

struct FreeFace: Identifiable, Codable {
    let slug: String
    let name: String
    let kind: String
    let preview: URL?
    var id: String { slug }
    var url: URL { URL(string:"https://faceoff.watch/faces/")!.appendingPathComponent(slug) }
}

@MainActor final class FreeFaceCatalogue: ObservableObject {
    @Published private(set) var items = [FreeFace]()
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    @Published private(set) var checked: Date?
    private struct Cache: Codable { let at: Date; let items: [FreeFace] }
    private var updateTask: Task<Void, Never>?
    private let file = URL.cachesDirectory.appendingPathComponent("free-watch7-catalogue.json")
    init() {
        if let data=try? Data(contentsOf:file), let cache=try? JSONDecoder().decode(Cache.self,from:data) {
            items=cache.items;checked=cache.at
        }
    }
    private func page(_ path:String) async throws -> String {
        var request=URLRequest(url:URL(string:"https://faceoff.watch/"+path)!)
        request.timeoutInterval=12
        let (data,response)=try await URLSession.shared.data(for:request)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,http.url?.host=="faceoff.watch",data.count<1_500_000,
              let html=String(data:data,encoding:.utf8) else { throw URLError(.badServerResponse) }
        return html
    }
    private func captures(_ pattern:String,in text:String) -> [String] {
        guard let regex=try? NSRegularExpression(pattern:pattern,options:[.dotMatchesLineSeparators,.caseInsensitive]) else {return []}
        return regex.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap { match in
            Range(match.range(at:1),in:text).map { String(text[$0]) }
        }
    }
    private func read(_ slug:String) async throws -> FreeFace? {
        let html=try await page("faces/"+slug)
        guard captures(#"<strong class="product-price">\s*(Free)\s*</strong>"#,in:html).first != nil,
              let raw=captures(#"Wear runtime</span>\s*<strong>Android API (\d+)\+"#,in:html).first, let api=Int(raw),api<=36,
              let version=captures(#"Wear runtime</span>\s*<strong>Android API \d+\+[^<]*WFF v(\d+)"#,in:html).first,
              let wff=Int(version),(1...4).contains(wff),
              let json=captures(#"<script type="application/ld\+json">(.*?)</script>"#,in:html).first,
              let object=(try? JSONSerialization.jsonObject(with:Data(json.utf8))) as? [String:Any],
              let graph=object["@graph"] as? [[String:Any]],let entry=graph.first(where:{$0["@type"] as? String=="WebPage"}),
              let name=entry["name"] as? String else { return nil }
        let tags = captures(#"Types</span>\s*<strong>([^<]+)</strong>"#,in:html).first
        let words=(tags ?? (name+" "+(entry["description"] as? String ?? ""))).lowercased()
        let analog=words.contains("analog"), digital=words.contains("digital")
        let kind = words.contains("hybrid") || (analog && digital) ? "混合" : analog ? "指針" : digital ? "數位" :
            words.contains("photo") ? "照片" : "其他"
        let path = captures(#"<img\b[^>]*\bsrc="(/public/uploads/watchfaces/previews/[a-zA-Z0-9._?=/-]+)"[^>]*alt="[^"]*Normal[^"]*""#, in: html).first
        let preview = path.flatMap { URL(string: "https://faceoff.watch" + $0) }
        return FreeFace(slug: slug, name: name, kind: kind, preview: preview)
    }
    func refresh(force: Bool = false) {
        guard updateTask == nil else { return }
        if !force, let checked, Date().timeIntervalSince(checked) < 86_400 { return }
        busy = true
        updateTask = Task {
            defer { busy = false; updateTask = nil }
            do {
                let index = try await page("watch-faces/galaxy-watch")
                let slugs = Set(captures(#"<h3>\s*<a href="https://faceoff\.watch/faces/([a-z0-9-]+)">"#, in: index))
                guard !slugs.isEmpty else { throw URLError(.cannotParseResponse) }
                var found = [FreeFace]()
                var unavailable = 0
                for slug in slugs.sorted() {
                    do {
                        if let face = try await read(slug) { found.append(face) }
                    } catch {
                        unavailable += 1
                    }
                }
                // Keep the last complete list if a detail page could not be checked.
                if unavailable > 0 {
                    if checked == nil { items = sorted(found) }
                    message = checked == nil ? "部分來源暫時無法核對，先顯示已確認的款式。" : "部分來源無法核對，顯示上次完整清單。"
                    return
                }
                let now = Date()
                items = sorted(found)
                let data = try JSONEncoder().encode(Cache(at: now, items: items))
                try data.write(to: file, options: .atomic)
                checked = now
                message = found.isEmpty ? "這次沒有查到符合條件的免費錶盤。" : ""
            } catch {
                message = "暫時無法更新，請稍後重試。"
            }
        }
    }

    private func sorted(_ faces: [FreeFace]) -> [FreeFace] {
        faces.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct FreeFaceList: View {
    @ObservedObject var catalogue: FreeFaceCatalogue

    var body: some View {
        List {
            Section {
                Text("Face-Off 上標示免費、版本符合 Watch7 的錶盤。點選款式可查看作者的安裝方式。")
                if let date = catalogue.checked { Text("上次核對 " + date.formatted()).font(.caption) }
                if catalogue.busy {
                    ProgressView("核對免費款式")
                } else {
                    Button("重新整理") { catalogue.refresh(force: true) }
                }
                if !catalogue.message.isEmpty { Text(catalogue.message) }
            }
            ForEach(["指針", "數位", "混合", "照片", "其他"], id: \.self) { kind in
                let entries = catalogue.items.filter { $0.kind == kind }
                if !entries.isEmpty {
                    Section(kind + "（" + String(entries.count) + "）") {
                        ForEach(entries) { face in
                            Link(destination: face.url) {
                                HStack(spacing: 12) {
                                    AsyncImage(url: face.preview) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFit()
                                        } else {
                                            Image(systemName: "applewatch").foregroundStyle(.secondary)
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                                    .accessibilityHidden(true)
                                    Text(face.name)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.caption).accessibilityHidden(true)
                                }
                            }
                        }
                    }
                }
            }
        }.navigationTitle("免費錶盤資源")
    }
}

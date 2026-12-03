import SwiftUI
import PhotosUI
import ImageIO

struct GalleryFace: Identifiable {
    let id: String
    let title: String
    let color: Color
    var mechanical: Bool { id.hasPrefix("tour") }
    static let all: [Self] = [
        .init(id:"tour0",title:"煙燻藍格紋",color:Color(red:0.17,green:0.28,blue:0.36)),
        .init(id:"tour1",title:"煙燻酒紅",color:Color(red:0.44,green:0.14,blue:0.20)),
        .init(id:"tour2",title:"煙燻藍綠",color:Color(red:0.10,green:0.37,blue:0.38)),
        .init(id:"tour3",title:"灰面象牙圈",color:Color(white:0.53)),
        .init(id:"tour4",title:"噴砂藍",color:Color(red:0.20,green:0.38,blue:0.53)),
        .init(id:"tour5",title:"藍色格紋",color:Color(red:0.15,green:0.26,blue:0.48)),
        .init(id:"day",title:"日常數位",color:Color(red:0.08,green:0.23,blue:0.24)),
        .init(id:"sport",title:"運動數位",color:Color(red:0.15,green:0.19,blue:0.09)),
        .init(id:"photo",title:"我的照片",color:.indigo)
    ]
}

struct FaceDraft: Codable, Equatable {
    var smooth: Bool
    var top: String
    var bottom: String
    var photo: Data?
    var photoLayout: PhotoFaceLayout?
    var usePhotoLayout: Bool?
    var activePhotoLayout: PhotoFaceLayout? { usePhotoLayout == false ? nil : photoLayout }
    var tickEnabled: Bool?
    var tickVolume: Int?
    var volumePercent: Int { min(100, max(0, tickVolume ?? 100)) }
    // Optional so the nine drafts saved before build 40 still decode.
    var edges: [String]?
    var edgeFields: [String] {
        get { edges?.count == 4 ? edges! : Array(repeating: "none", count: 4) }
        set { edges = newValue }
    }
    static let edgeNames = ["左上", "右上", "左下", "右下"]
    static let edgeOptions = fields + [("heart","最近心率")]
    static let fields = [("none","不顯示"),("date","日期"),("battery","手錶電量"),("steps","今日步數"),("weather","天氣")]
    init(_ face: GalleryFace) {
        smooth = face.mechanical
        top = face.mechanical ? "none" : "date"
        bottom = face.mechanical ? "none" : face.id == "sport" ? "steps" : "battery"
    }
}

struct GalleryPreset: Identifiable, Codable {
    var id = UUID()
    let name: String
    let face: String
    let draft: FaceDraft
}

@MainActor
final class GallerySettings: ObservableObject {
    @Published private(set) var drafts = [String: FaceDraft]()
    @Published private(set) var thumbnails = [String:UIImage]()
    @Published var notice = ""
    @Published private(set) var sending = false
    @Published private(set) var applied: String?
    private var requiresPhotoLayout = false
    private var requiresEdges = false
    private var ticket: UUID?
    private let file = URL.applicationSupportDirectory.appendingPathComponent("watch-face-drafts.json")

    @Published private(set) var presets: [GalleryPreset] = []
    private let presetFile = URL.applicationSupportDirectory.appendingPathComponent("watch-gallery-presets.json")

    func addPreset(name: String, face: GalleryFace, draft: FaceDraft) {
        let clean = String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(50))
        guard !clean.isEmpty else { return }
        persist(presets + [.init(name:clean,face:face.id,draft:draft)])
    }
    func removePresets(_ offsets:IndexSet) {
        var next = presets; next.remove(atOffsets:offsets); persist(next)
    }
    private func persist(_ next:[GalleryPreset]) {
        do {
            try FileManager.default.createDirectory(at:presetFile.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(next).write(to:presetFile,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            presets=next; notice="我的錶盤已儲存"
        } catch { notice="無法儲存我的錶盤" }
    }
    init() {
        if let bytes = try? Data(contentsOf:presetFile), let saved = try? JSONDecoder().decode([GalleryPreset].self,from:bytes) { presets = saved }
        if let data = try? Data(contentsOf:file), let saved = try? JSONDecoder().decode([String:FaceDraft].self,from:data) { drafts = saved }
        for face in GalleryFace.all where face.mechanical {
            thumbnails[face.id] = UIImage(contentsOfFile: Self.thumbURL(face.id).path)
        }
        applied = UserDefaults.standard.string(forKey:"watch.gallery.applied")
    }
    private static func thumbURL(_ id:String) -> URL { URL.cachesDirectory.appendingPathComponent("dial-thumbnail-v1-"+id+".jpg") }
    func fetchThumbnails(_ service:PeripheralService) async {
        for face in GalleryFace.all where face.mechanical && thumbnails[face.id] == nil {
            guard !Task.isCancelled, service.subscribers == 1 else {return}
            let request=Data("{\"t\":\"face_thumbnail\",\"face\":\"\(face.id)\"}".utf8)
            guard service.sendPairedCommand(request) else { return }
            for _ in 0..<100 where thumbnails[face.id] == nil {
                do { try await Task.sleep(nanoseconds:200_000_000) } catch { return }
            }
            if thumbnails[face.id] == nil {return}
        }
    }
    func save(_ draft: FaceDraft, for id: String) throws {
        var next = drafts
        next[id] = draft
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(next).write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        drafts = next
    }
    func apply(_ draft: FaceDraft, face: GalleryFace, service: PeripheralService, stepGoal: Int) {
        guard !sending else { return }
        do {
            try save(draft,for:face.id)
            let id = UUID()
            var object: [String:Any] = ["t":"face_apply","request":id.uuidString,"face":face.id,"smooth":draft.smooth,"top":draft.top,"bottom":draft.bottom]
            object["edges"] = draft.edgeFields
            object["tickEnabled"] = draft.tickEnabled ?? face.mechanical
            object["tickVolume"] = draft.volumePercent
            object["stepGoal"] = stepGoal
            if face.id == "photo" {
                guard let photo = draft.photo else { notice = "請先選一張照片"; return }
                object["photo"] = photo.base64EncodedString()
                if let layout = draft.activePhotoLayout {
                    object["photoLayout"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(layout))
                }
            }
            let data = try JSONSerialization.data(withJSONObject:object)
            guard service.sendPairedCommand(data) else { notice = "設定已儲存。請確認手錶已連線，等傳輸完成後再套用。"; return }
            requiresPhotoLayout = object["photoLayout"] != nil
            requiresEdges = draft.edgeFields.contains { $0 != "none" }
            ticket = id; sending = true; notice = "已送出，等待手錶確認…"
            Task {
                try? await Task.sleep(nanoseconds:60_000_000_000)
                if ticket == id { ticket = nil; sending = false; notice = "尚未收到手錶確認，可以重新套用。" }
            }
        } catch { notice = "手機無法儲存錶盤設定" }
    }
    func acknowledge(_ reply: [String:Any]) {
        if reply["t"] as? String == "face_thumb" {
            guard let key=reply["face"] as? String,GalleryFace.all.contains(where:{$0.id==key && $0.mechanical}),
                  let base64=reply["jpeg"] as? String,base64.count<150_000,
                  let bytes=Data(base64Encoded:base64),let img=UIImage(data:bytes),img.size.width==288,img.size.height==288 else{return}
            thumbnails[key]=img
            try? bytes.write(to:Self.thumbURL(key),options:.atomic)
            return
        }
        guard let id = ticket, (reply["request"] as? String).flatMap(UUID.init(uuidString:)) == id else { return }
        ticket = nil; sending = false
        if requiresPhotoLayout && (reply["photoLayoutVersion"] as? Int ?? 0) < 1 {
            notice = "手錶尚未確認自由配置，請確認橋接與照片錶面版本後再套用。"
            return
        }
        if requiresPhotoLayout && requiresEdges && (reply["photoLayoutVersion"] as? Int ?? 0) < 2 {
            notice = "照片自由配置的外圈資訊需要手錶橋接 0.8.6。更新後請再套用。"
            return
        }
        if requiresEdges && (reply["edgeVersion"] as? Int ?? 0) < 1 {
            notice = "請先更新手錶橋接到 0.8.1，再套用外圈資訊。"
            return
        }
        if reply["ok"] as? Bool == true, let face = reply["face"] as? String {
            applied = face; UserDefaults.standard.set(face,forKey:"watch.gallery.applied")
            notice = (reply["soundVersion"] as? Int ?? 0) >= 1
                ? "手錶已儲存這款錶盤和走時聲設定"
                : "錶盤已儲存。走時聲需要手錶橋接 0.8.4 和流暢版 1.10.4。"
        } else { notice = "手錶未能套用，請確認已更新手錶橋接和錶盤。" }
    }
}

struct WatchGallery: View {
    @ObservedObject var model: WatchLinkModel
    @ObservedObject var settings: GallerySettings
    @ObservedObject var service:PeripheralService
    @StateObject private var resources = FreeFaceCatalogue()
    private let columns = [GridItem(.adaptive(minimum:135),spacing:12)]
    init(model:WatchLinkModel,settings:GallerySettings,service:PeripheralService) {
        self.model=model;self.settings=settings;self.service=service
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                NavigationLink {
                    List {
                        if settings.presets.isEmpty { Text("在任一款錶盤的編輯頁，將配色、照片、資訊欄位和流暢設定命名儲存。") }
                        ForEach(settings.presets) { preset in
                            if let face = GalleryFace.all.first(where:{$0.id == preset.face}) {
                                NavigationLink { FaceEditor(model:model,settings:settings,face:face,preset:preset.draft) } label: {
                                    VStack(alignment:.leading) { Text(preset.name); Text(face.title).font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                        }.onDelete(perform:settings.removePresets)
                    }.navigationTitle("我的錶盤")
                } label: { Label("我的錶盤",systemImage:"star") }
                ForEach(["陀飛輪","功能與照片"],id:\.self) { category in
                    Text(category).font(.headline)
                    LazyVGrid(columns:columns,spacing:12) {
                        ForEach(GalleryFace.all.filter { $0.mechanical == (category == "陀飛輪") }) { face in
                            NavigationLink {
                                FaceEditor(model:model,settings:settings,face:face)
                            } label: {
                                VStack(spacing:6) {
                                    FacePreview(face:face,draft:settings.drafts[face.id] ?? FaceDraft(face),model:model,art:settings.thumbnails[face.id])
                                        .frame(maxWidth:92).aspectRatio(1,contentMode:.fit)
                                    HStack { Text(face.title); if settings.applied == face.id { Image(systemName:"checkmark.circle.fill").foregroundStyle(.green) } }
                                }.font(.subheadline.weight(.medium)).frame(maxWidth:.infinity).padding(10)
                                    .background(.background,in:RoundedRectangle(cornerRadius:14))
                            }.buttonStyle(.plain).accessibilityIdentifier("gallery-"+face.id)
                        }
                    }
                }
                NavigationLink { FreeFaceList(catalogue:resources) } label: { Label("免費錶盤資源",systemImage:"square.and.arrow.down") }
            }.padding()
        }.background(Color(.systemGroupedBackground)).navigationTitle("錶盤圖庫")
        .task { if !model.isDemo { resources.refresh() } }
        .task(id:service.subscribers) { if !model.isDemo {await settings.fetchThumbnails(service)} }
    }
}

private extension WatchLinkModel {
    func galleryField(_ key:String) -> String {
        switch key {
        case "date": return Date().formatted(.dateTime.month().day())
        case "steps": return "\(todaySteps) 步"
        case "battery": return (watchStatus?.battery).flatMap { $0 >= 0 ? "\($0)%" : nil } ?? "電量 —"
        case "weather": return weather.map { "\(Int($0.tempC.rounded()))°" } ?? "天氣 —"
        default: return ""
        }
    }
}

struct GalleryEdgeOverlay: View {
    @ObservedObject var model: WatchLinkModel
    let fields: [String]
    let side: CGFloat
    var colors: [Int?] = []
    var editEdge: ((Int) -> Void)? = nil
    static func edgeColor(_ key: String) -> Color {
        switch key { case "battery": return .green; case "steps": return .cyan; case "heart": return .pink; case "weather": return .yellow; default: return .white }
    }
    private func edgeProgress(_ key:String) -> Double {
        if key == "battery" { return min(1, max(0, Double(model.watchStatus?.battery ?? 0) / 100)) }
        if key == "steps" { return min(1, max(0, Double(model.todaySteps) / Double(max(1,model.stepGoal)))) }
        return 1
    }
    private func edgeText(_ key:String) -> String {
        if key == "heart" {
            guard let value=model.watchStatus?.bpm, let at=model.watchStatus?.bpmAtMs,
                  (0...900).contains(Date().timeIntervalSince1970 - Double(at)/1000) else { return "♥ —" }
            return "♥ " + String(value)
        }
        if key == "date" { return Date().formatted(.dateTime.month(.twoDigits).day(.twoDigits)) }
        return model.galleryField(key)
    }
    var body: some View {
        ForEach(0..<4, id: \.self) { index in
            let key = fields[index]
            let angle = [225.0, 315.0, 135.0, 45.0][index]
            let rad = angle * .pi / 180
            let x = side * (0.5 + 0.399 * cos(rad))
            let y = side * (0.5 + 0.399 * sin(rad))
            if key != "none" {
                let custom = colors.indices.contains(index) ? colors[index].map { Color(photoRGB: $0) } : nil
                let tint = custom ?? Self.edgeColor(key)
                let progress = edgeProgress(key)
                Path { path in path.addArc(center: CGPoint(x: side / 2, y: side / 2), radius: side * 0.46, startAngle: .degrees(angle-27), endAngle: .degrees(angle+27), clockwise: false) }
                    .stroke(.black.opacity(0.8), style: StrokeStyle(lineWidth: side * 0.043, lineCap: .round))
                if progress > 0 {
                    Path { path in path.addArc(center: CGPoint(x: side / 2, y: side / 2), radius: side * 0.46, startAngle: .degrees(angle-27), endAngle: .degrees(angle-27+54*progress), clockwise: false) }
                        .stroke(tint, style: StrokeStyle(lineWidth: side * 0.012, lineCap: .round))
                }
                Text(edgeText(key)).font(.system(size: side * 0.043, weight: .semibold)).foregroundStyle(custom ?? .white).padding(.horizontal, 3)
                    .background(.black.opacity(0.8), in: Capsule()).position(x:x,y:y)
            }
            if let editEdge {
                Button { editEdge(index) } label: {
                    if key == "none" {
                        Image(systemName:"plus.circle.fill").foregroundStyle(.white,.black.opacity(0.68))
                    } else { Color.clear }
                }.frame(width:44,height:44).contentShape(Rectangle()).buttonStyle(.plain)
                    .accessibilityLabel(FaceDraft.edgeNames[index] + "外圈")
                    .accessibilityValue(FaceDraft.edgeOptions.first { $0.0 == key }?.1 ?? "不顯示")
                    .position(x:x,y:y)
            }
        }
    }
}

private struct FacePreview: View {
    let face: GalleryFace
    let draft: FaceDraft
    @ObservedObject var model: WatchLinkModel
    let art:UIImage?
    var editEdge: ((Int) -> Void)? = nil
    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width,g.size.height)
            ZStack {
                Circle().fill(face.color.gradient)
                if face.id == "photo", let data=draft.photo, let image=UIImage(data:data) {
                    Image(uiImage:image).resizable().scaledToFill().frame(width:side,height:side).clipped()
                    Color.black.opacity(0.25)
                }
                if face.id == "photo", let layout = draft.activePhotoLayout {
                    PhotoFaceOverlay(layout: layout, model: model, edges: draft.edgeFields, editEdge: editEdge)
                } else {
                Canvas { c,size in
                    let s=min(size.width,size.height), center=CGPoint(x:s/2,y:s/2)
                    for i in 0..<60 where face.mechanical || i % 5 == 0 {
                        let a=Double(i)*Double.pi/30
                        let r=s*(i%5 == 0 ? 0.411 : 0.449)
                        var p=Path();p.move(to:CGPoint(x:center.x+sin(a)*r,y:center.y-cos(a)*r))
                        p.addLine(to:CGPoint(x:center.x+sin(a)*s*0.465,y:center.y-cos(a)*s*0.465))
                        c.stroke(p,with:.color(.white.opacity(i%5==0 ? 0.9 : 0.45)),lineWidth:max(1,s*(i%5==0 ? 0.011:0.003)))
                    }
                    if face.mechanical {
                        let ring=CGRect(x:s*0.375,y:s*0.59,width:s*0.25,height:s*0.25)
                        c.fill(Path(ellipseIn:ring),with:.color(.black.opacity(0.8)));c.stroke(Path(ellipseIn:ring.insetBy(dx:s*0.025,dy:s*0.025)),with:.color(.gray),lineWidth:s*0.013)
                        var p=Path();p.move(to:CGPoint(x:s*0.27,y:s*0.34));p.addLine(to:center);p.addLine(to:CGPoint(x:s*0.80,y:s*0.30))
                        c.stroke(p,with:.color(face.id=="tour3" ? .orange:.white),style:StrokeStyle(lineWidth:s*0.029,lineCap:.round))
                    }
                }
                if let art, face.mechanical {Image(uiImage:art).resizable().scaledToFit()}
                if !face.mechanical { Text("10:08").font(.system(size:side*0.22,weight:.semibold,design:.rounded)).monospacedDigit() }
                GalleryEdgeOverlay(model: model, fields: draft.edgeFields, side: side, editEdge: editEdge)
                ForEach([0,1],id:\.self) { n in
                    let value=model.galleryField(n == 0 ? draft.top:draft.bottom)
                    if !value.isEmpty { Text(value).font(.system(size:side*0.06,weight:.semibold)).padding(.horizontal,side*0.025)
                        .background(.black.opacity(0.65),in:Capsule()).position(x:side/2,y:side*(n == 0 ? 0.27:0.81)) }
                }
                }
            }.foregroundStyle(.white).frame(width:side,height:side).clipShape(Circle()).frame(maxWidth:.infinity,maxHeight:.infinity)
        }.aspectRatio(1,contentMode:.fit).accessibilityHidden(editEdge == nil)
    }
}

private struct FaceEditor: View {
    @ObservedObject var model: WatchLinkModel
    @ObservedObject var settings: GallerySettings
    let face:GalleryFace
    @State private var draft: FaceDraft
    @State private var picker: PhotosPickerItem?
    @State private var editingEdge = 0
    @State private var choosingEdge = false
    @State private var workingLayout = PhotoFaceLayout()
    @State private var workingEdges = [String]()
    @State private var editingPhotoLayout = false
    @State private var loadingPhoto=false
    @State private var presetName = ""
    init(model:WatchLinkModel,settings:GallerySettings,face:GalleryFace,preset:FaceDraft? = nil) {
        self.model=model; self.settings=settings; self.face=face
        _draft=State(initialValue:preset ?? settings.drafts[face.id] ?? FaceDraft(face))
    }
    var body: some View {
        Form {
            Section {
                FacePreview(face:face,draft:draft,model:model,art:settings.thumbnails[face.id], editEdge: { index in
                    editingEdge = index; choosingEdge = true
                }).frame(height:208).frame(maxWidth:.infinity)
            } footer: { Text(face.mechanical && settings.thumbnails[face.id] == nil ? "配置示意 · 連錶後讀取原錶盤預覽" : "配置預覽 · 手錶顯示當地時間") }
            if face.id == "photo" {
                Section {
                    PhotosPicker(selection:$picker,matching:.images) { Label(draft.photo == nil ? "選擇照片":"更換照片",systemImage:"photo") }
                    if loadingPhoto { ProgressView() }
                    Button("編輯照片錶盤") {
                        workingLayout = draft.photoLayout ?? PhotoFaceLayout()
                        workingEdges = draft.edgeFields
                        editingPhotoLayout = true
                    }.accessibilityIdentifier("photo-layout-editor")
                    if draft.activePhotoLayout != nil {
                        Button("使用預設配置") { draft.usePhotoLayout = false }
                            .accessibilityIdentifier("photo-layout-default")
                    }
                } footer: { Text("照片會置中裁成圓形，透過藍牙傳到手錶。") }
            }
            if face.id != "photo" || draft.activePhotoLayout == nil {
                Section("顯示資訊") {
                    fieldPicker("上方欄位",selection:$draft.top)
                    fieldPicker("下方欄位",selection:$draft.bottom)
                }
            }
            Section("外圈資訊") {
                ForEach(0..<4,id:\.self) { index in
                    Button {
                        editingEdge = index
                        choosingEdge = true
                    } label: {
                        HStack { Text(FaceDraft.edgeNames[index]); Spacer()
                            Text(FaceDraft.edgeOptions.first { $0.0 == draft.edgeFields[index] }?.1 ?? "不顯示").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("我的錶盤") {
                TextField("組合名稱",text:$presetName)
                Button("儲存這組配置") { settings.addPreset(name:presetName,face:face,draft:draft); presetName="" }
                    .disabled(presetName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || loadingPhoto || (face.id == "photo" && draft.photo == nil))
            }
            Section { Toggle("自動啟動流暢版",isOn:$draft.smooth) }
                footer:{ Text("只套用到這一款。關閉後，抬腕時使用原生錶面。") }
            Section {
                Toggle("走時聲", isOn: Binding(get: { draft.tickEnabled ?? face.mechanical },
                                             set: { draft.tickEnabled = $0 }))
                HStack {
                    Text("音量")
                    Slider(value: Binding(get: { Double(draft.volumePercent) },
                                          set: { draft.tickVolume = Int($0.rounded()) }), in: 0...100, step: 1)
                        .accessibilityLabel("走時聲音量")
                        .accessibilityValue("\(draft.volumePercent)%")
                    Text("\(draft.volumePercent)%").monospacedDigit()
                }
            } header: { Text("錶盤音效") }
              footer: { Text("每款分開記住。按「套用到手錶」後，流暢版顯示時播放，充電時靜音。") }
            Section {
                Button("套用到手錶") { settings.apply(draft,face:face,service:model.service,stepGoal:model.stepGoal) }
                    .disabled(settings.sending || loadingPhoto || (face.id == "photo" && draft.photo == nil))
                if !settings.notice.isEmpty { Text(settings.notice).font(.footnote) }
            }
        }.navigationTitle(face.title)
        .sheet(isPresented: $editingPhotoLayout, onDismiss: {
            var edited = draft
            edited.photoLayout = workingLayout
            edited.edgeFields = workingEdges
            edited.usePhotoLayout = true
            draft = edited
        }) {
            PhotoLayoutEditor(layout: $workingLayout, edges: $workingEdges, photo: draft.photo, model: model)
        }
        .confirmationDialog(FaceDraft.edgeNames[editingEdge] + "外圈資訊",isPresented:$choosingEdge,titleVisibility:.visible) {
            ForEach(FaceDraft.edgeOptions,id:\.0) { item in
                Button(item.1) { draft.edgeFields[editingEdge] = item.0 }
            }
        }
        .onChange(of:draft) { _, next in
            do { try settings.save(next,for:face.id) } catch { settings.notice="手機無法儲存這款錶盤的設定" }
        }
        .task(id:picker) {
            guard let picker else { return }
            loadingPhoto=true
            defer { if !Task.isCancelled { loadingPhoto=false } }
            do {
                guard let bytes=try await picker.loadTransferable(type:Data.self),
                      let src=CGImageSourceCreateWithData(bytes as CFData,nil),
                      let cg=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1200] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
                let minSide=min(cg.width,cg.height)
                guard let square=cg.cropping(to:CGRect(x:(cg.width-minSide)/2,y:(cg.height-minSide)/2,width:minSide,height:minSide)) else { throw CocoaError(.fileReadCorruptFile) }
                let format=UIGraphicsImageRendererFormat(); format.scale=1;format.opaque=true
                let photo=UIGraphicsImageRenderer(size:CGSize(width:480,height:480),format:format).image { _ in UIImage(cgImage:square).draw(in:CGRect(x:0,y:0,width:480,height:480)) }
                guard let jpeg=[0.80,0.64,0.46,0.30].compactMap({ photo.jpegData(compressionQuality:$0) }).first(where:{ $0.count <= 96_000 }) else { throw CocoaError(.fileWriteOutOfSpace) }
                if !Task.isCancelled { draft.photo=jpeg;settings.notice="" }
            } catch { if !Task.isCancelled { settings.notice="無法讀取這張照片，請重新選擇。" } }
        }
    }
    private func fieldPicker(_ label:String,selection:Binding<String>) -> some View {
        Picker(label,selection:selection) { ForEach(FaceDraft.fields,id:\.0) { item in Text(item.1).tag(item.0) } }
    }
}

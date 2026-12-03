import SwiftUI
import UIKit

extension Color {
    init(photoRGB rgb: Int) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255,
                  green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    var photoRGB: Int? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        func channel(_ n: CGFloat) -> Int { Int((min(1, max(0, n)) * 255).rounded()) }
        return (channel(r) << 16) | (channel(g) << 8) | channel(b)
    }
}

struct PhotoFaceLayout: Codable, Equatable {
    struct Layer: Codable, Equatable {
        var x: Double = 0.5
        var y: Double
        var size: Double
        var rgb: Int = 0xffffff
        var visible = true

        var color: Color { Color(photoRGB: rgb) }
        mutating func setColor(_ color: Color) {
            if let value = color.photoRGB { rgb = value }
        }
    }

    enum Item: String, CaseIterable, Identifiable {
        case time, date, steps
        var id: Self { self }
        var title: String {
            switch self { case .time: return "時間"; case .date: return "日期"; case .steps: return "步數" }
        }
    }

    var time = Layer(y: 0.50, size: 0.16)
    var date = Layer(y: 0.30, size: 0.07)
    var steps = Layer(y: 0.72, size: 0.07)
    // Absent in build 43 presets. A nil entry follows the data type's standard color.
    var edgeRGB: [Int?]?
    var edgeColors: [Int?] {
        get { if let edgeRGB, edgeRGB.count == 4 { return edgeRGB }; return Array(repeating: nil, count: 4) }
        set { edgeRGB = newValue.contains(where: { $0 != nil }) ? newValue : nil }
    }

    var hour24 = true
    var seconds = false
    subscript(_ item: Item) -> Layer {
        get { switch item { case .time: return time; case .date: return date; case .steps: return steps } }
        set { switch item { case .time: time = newValue; case .date: date = newValue; case .steps: steps = newValue } }
    }

    func label(_ item: Item, now: Date, count: Int) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .month, .day], from: now)
        switch item {
        case .time:
            let h = c.hour ?? 0
            let hour = hour24 ? String(format: "%02d", h) : String(h % 12 == 0 ? 12 : h % 12)
            return hour + String(format: ":%02d", c.minute ?? 0) + (seconds ? String(format: ":%02d", c.second ?? 0) : "")
        case .date: return "\(c.month ?? 1)/\(c.day ?? 1)"
        case .steps: return "\(count) 步"
        }
    }
}

private struct PhotoMinuteMarks: Shape {
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = min(rect.width, rect.height) / 2
        let inner: CGFloat = radius * (137.0 / 160.0)
        let outer: CGFloat = radius * (149.0 / 160.0)
        var path = Path()
        for mark in 0..<12 {
            let angle: Double = Double(mark) * Double.pi / 6
            let dx = CGFloat(sin(angle))
            let dy = CGFloat(-cos(angle))
            path.move(to: CGPoint(x: rect.midX + dx * inner, y: rect.midY + dy * inner))
            path.addLine(to: CGPoint(x: rect.midX + dx * outer, y: rect.midY + dy * outer))
        }
        return path
    }
}

struct PhotoFaceOverlay: View {
    let layout: PhotoFaceLayout
    @ObservedObject var model: WatchLinkModel
    let edges: [String]
    var editEdge: ((Int) -> Void)? = nil
    private let order: [PhotoFaceLayout.Item] = [.date, .steps, .time]

    @ViewBuilder private func label(_ item: PhotoFaceLayout.Item, at now: Date, side: CGFloat) -> some View {
        let layer = layout[item]
        if layer.visible {
            Text(verbatim: layout.label(item, now: now, count: model.todaySteps))
                .font(.system(size: side * CGFloat(layer.size), weight: .semibold)).monospacedDigit()
                .fixedSize().foregroundStyle(layer.color)
                .position(x: side * CGFloat(layer.x), y: side * CGFloat(layer.y))
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let side: CGFloat = min(geometry.size.width, geometry.size.height)
            let interval: TimeInterval = layout.seconds && layout.time.visible ? 1 : 60
            ZStack {
                PhotoMinuteMarks().stroke(Color(white: 0.8), lineWidth: side * (3.0 / 320.0))
                GalleryEdgeOverlay(model: model, fields: edges, side: side, colors: layout.edgeColors, editEdge: editEdge)
                TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: interval)) { tick in
                    ZStack {
                        ForEach(order) { item in label(item, at: tick.date, side: side) }
                    }
                }.allowsHitTesting(false)
            }
        }
    }
}

struct PhotoLayoutEditor: View {
    @Binding var layout: PhotoFaceLayout
    @Binding var edges: [String]
    let photo: Data?
    @ObservedObject var model: WatchLinkModel
    @State private var selectedEdge = 0
    @State private var choosingEdge = false
    @State private var selected = PhotoFaceLayout.Item.time
    @State private var initialSize: Double?
    @State private var dragOrigin: CGPoint?
    @Environment(\.dismiss) private var dismiss
    private var layer: Binding<PhotoFaceLayout.Layer> {
        Binding(get: { layout[selected] }, set: { layout[selected] = $0 })
    }
    private func chooseEdge(_ index: Int) {
        selectedEdge = index
        choosingEdge = true
    }

    private var outerFields: some View {
        Section("外圈資訊") {
            ForEach(FaceDraft.edgeNames.indices, id: \.self) { index in
                let name = FaceDraft.edgeNames[index]
                let key = edges[index]
                Button { chooseEdge(index) } label: {
                    LabeledContent(name, value: FaceDraft.edgeOptions.first { $0.0 == key }?.1 ?? "不顯示")
                }
                if key != "none" {
                    ColorPicker(name + "外圈顏色", selection: Binding(get: {
                        layout.edgeColors[index].map { Color(photoRGB: $0) } ?? GalleryEdgeOverlay.edgeColor(key)
                    }, set: { color in
                        if let rgb = color.photoRGB { layout.edgeColors[index] = rgb }
                    }), supportsOpacity: false)
                    if layout.edgeColors[index] != nil {
                        Button("恢復" + name + "預設色") { layout.edgeColors[index] = nil }
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    GeometryReader { g in
                        let side = min(g.size.width, g.size.height)
                        ZStack {
                            Circle().fill(.black)
                            if let photo, let image = UIImage(data: photo) {
                                Image(uiImage: image).resizable().scaledToFill().opacity(0.75)
                            }
                            PhotoFaceOverlay(layout: layout, model: model, edges: edges, editEdge: chooseEdge)
                            ForEach(PhotoFaceLayout.Item.allCases) { item in
                                let value = layout[item]
                                if value.visible {
                                    Text(verbatim: layout.label(item, now: .now, count: model.todaySteps))
                                        .font(.system(size: side * value.size, weight: .semibold)).monospacedDigit()
                                        .foregroundStyle(.clear).padding(3)
                                        .overlay { if selected == item { RoundedRectangle(cornerRadius: 4).stroke(.white, style: StrokeStyle(dash: [3])) } }
                                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                        .onTapGesture { selected = item }
                                        .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("photoCanvas"))
                                            .onChanged { drag in
                                                selected = item
                                                let origin = dragOrigin ?? CGPoint(x: value.x, y: value.y)
                                                dragOrigin = origin
                                                layout[item].x = min(1, max(0, origin.x + drag.translation.width / side))
                                                layout[item].y = min(1, max(0, origin.y + drag.translation.height / side))
                                            }.onEnded { _ in dragOrigin = nil })
                                        .position(x: side * value.x, y: side * value.y)
                                }
                            }
                        }.frame(width: side, height: side).clipShape(Circle()).coordinateSpace(name: "photoCanvas")
                            .simultaneousGesture(MagnifyGesture().onChanged { pinch in
                                let base = initialSize ?? layout[selected].size
                                initialSize = base
                                layout[selected].size = min(0.32, max(0.035, base * pinch.magnification))
                            }.onEnded { _ in initialSize = nil })
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }.aspectRatio(1, contentMode: .fit)
                } footer: { Text("拖曳文字調位置，雙指縮放可調整選取文字的大小。") }
                Section {
                    Picker("編輯項目", selection: $selected) {
                        ForEach(PhotoFaceLayout.Item.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented)
                    if selected == .time {
                        Picker("時間格式", selection: $layout.hour24) {
                            Text("12 小時").tag(false); Text("24 小時").tag(true)
                        }
                        Button {
                            layout.seconds.toggle()
                        } label: {
                            LabeledContent("秒數", value: layout.seconds ? "顯示" : "隱藏")
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier(layout.seconds ? "photo-seconds-visible" : "photo-seconds-hidden")
                    }
                    Toggle("顯示" + selected.title, isOn: layer.visible)
                    ColorPicker("文字顏色", selection: Binding(get: { layout[selected].color },
                                                            set: { layout[selected].setColor($0) }), supportsOpacity: false)
                    LabeledContent("大小") { Slider(value: layer.size, in: 0.035...0.32) }
                    LabeledContent("水平位置") { Slider(value: layer.x, in: 0...1) }
                    LabeledContent("垂直位置") { Slider(value: layer.y, in: 0...1) }

                }
                outerFields
            }.confirmationDialog(FaceDraft.edgeNames[selectedEdge] + "外圈資訊", isPresented: $choosingEdge, titleVisibility: .visible) {
                ForEach(FaceDraft.edgeOptions, id: \.0) { option in
                    Button(option.1) { edges[selectedEdge] = option.0 }
                }
            }.navigationTitle("照片錶盤編輯器").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

import SwiftUI

@main
struct TonneauApp: App {
    var body: some Scene {
        WindowGroup { Dial() }
    }
}

private struct Dial: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var dim
    private let art = ["plate", "train", "balance", "cage", "minute", "hour", "cap"]
    private let previewOrigin = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: dim ? 60 : 1.0 / 60.0, paused: phase == .background)) { timeline in
            Canvas { context, size in
                let scale = min(size.width / 360, size.height / 440)
                context.translateBy(x: (size.width - 360 * scale) / 2, y: (size.height - 440 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                let time = timeline.date.timeIntervalSince1970
                let calendar = Calendar.current
                let clock = calendar.dateComponents([.hour, .minute, .second], from: timeline.date)
                var seconds = Double((clock.hour ?? 0) % 12 * 3600 + (clock.minute ?? 0) * 60 + (clock.second ?? 0))
                seconds += time - floor(time)
                if ProcessInfo.processInfo.arguments.contains("--demo-time") {
                    seconds = 36630 + timeline.date.timeIntervalSince(previewOrigin)
                }
                func layer(_ index: Int, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ angle: Double = 0) {
                    var c = context
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .degrees(angle))
                    if let symbol = c.resolveSymbol(id: index) {
                        c.draw(symbol, in: CGRect(x: -w/2, y: -h/2, width: w, height: h))
                    }
                }
                layer(0, 180, 220, 360, 440)
                let turn = dim ? 0 : seconds.truncatingRemainder(dividingBy: 60) * 6
                layer(1, 127, 170, 80, 80, -turn * 2)
                layer(1, 232, 172, 62, 62, turn * 3)
                let oscillation = dim ? 0 : 48 * sin(2 * .pi * 3 * seconds)
                layer(2, 180, 299, 102, 102, turn + oscillation)
                layer(3, 180, 299, 116, 116, turn)
                layer(5, 180, 213, 176, 176, seconds / 120)
                layer(4, 180, 213, 236, 236, seconds / 10)
                layer(6, 180, 213, 18, 18)
            } symbols: {
                ForEach(Array(art.enumerated()), id: \.offset) { index, name in
                    Image(decorative: name).resizable().tag(index)
                }
            }
        }.background(.black).ignoresSafeArea()
    }
}

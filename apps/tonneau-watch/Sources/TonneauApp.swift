import SpriteKit
import SwiftUI

@main
struct TonneauApp: App {
    var body: some Scene {
        WindowGroup { Dial() }
    }
}

private struct Dial: View {
    @State private var movement = Movement(size: CGSize(width: 360, height: 440))
    @Environment(\.isLuminanceReduced) private var dim
    @Environment(\.scenePhase) private var phase

    var body: some View {
        SpriteView(scene: movement, isPaused: phase == .background, preferredFramesPerSecond: dim ? 1 : 60)
            .onChange(of: dim) { _, reduced in movement.reduced = reduced }
            .ignoresSafeArea()
    }
}

private final class Movement: SKScene {
    private let left = SKSpriteNode(imageNamed: "train")
    private let right = SKSpriteNode(imageNamed: "train")
    private let balance = SKSpriteNode(imageNamed: "balance")
    private let cage = SKSpriteNode(imageNamed: "cage")
    private let hour = SKSpriteNode(imageNamed: "hour")
    private let minute = SKSpriteNode(imageNamed: "minute")
    private let epoch = Date()
    private let demo = ProcessInfo.processInfo.arguments.contains("--demo-time")
    private var previousSecond = Int.min
    private var whole = 0
    var reduced = false

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .aspectFit
        backgroundColor = .black
        func add(_ node: SKSpriteNode, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            node.position = CGPoint(x: x, y: 440-y)
            node.size = CGSize(width: w, height: h)
            node.zPosition = CGFloat(children.count)
            addChild(node)
        }
        add(SKSpriteNode(imageNamed: "plate"), 180, 220, 360, 440)
        add(left, 127, 170, 80, 80)
        add(right, 232, 172, 62, 62)
        add(balance, 180, 299, 102, 102)
        add(cage, 180, 299, 116, 116)
        add(hour, 180, 213, 176, 176)
        add(minute, 180, 213, 236, 236)
        add(SKSpriteNode(imageNamed: "cap"), 180, 213, 18, 18)
    }

    required init?(coder: NSCoder) { fatalError("No scene archive is used") }

    override func update(_ currentTime: TimeInterval) {
        let now = Date()
        let t = now.timeIntervalSince1970
        if Int(t) != previousSecond {
            let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
            let hours = (parts.hour ?? 0) % 12
            let minutes = parts.minute ?? 0
            whole = hours * 3600 + minutes * 60 + (parts.second ?? 0)
            previousSecond = Int(t)
        }
        let seconds = demo ? 36630 + now.timeIntervalSince(epoch) : Double(whole) + (t - floor(t))
        let rotation = reduced ? 0 : -seconds.truncatingRemainder(dividingBy: 60) * .pi / 30
        left.zRotation = -2 * rotation
        right.zRotation = 3 * rotation
        cage.zRotation = rotation
        balance.zRotation = rotation - (reduced ? 0 : 48 * .pi / 180 * sin(6 * .pi * seconds))
        hour.zRotation = -seconds * .pi / 21600
        minute.zRotation = -seconds * .pi / 1800
        #if targetEnvironment(simulator)
        if demo { noteFrame(at: currentTime) }
        #endif
    }

    #if targetEnvironment(simulator)
    private var lastReport: TimeInterval?
    private var frames = 0
    private func noteFrame(at time: TimeInterval) {
        guard let start = lastReport else { lastReport = time; return }
        frames += 1
        if time - start >= 2 {
            let path = URL.documentsDirectory.appending(path: "cadence.txt")
            let row = "\(frames) updates in \(time-start) seconds; reduced=\(reduced)\n"
            if !FileManager.default.fileExists(atPath: path.path) {
                FileManager.default.createFile(atPath: path.path, contents: nil)
            }
            if let file = try? FileHandle(forWritingTo: path) {
                file.seekToEndOfFile()
                file.write(Data(row.utf8))
                try? file.close()
            }
            lastReport = time
            frames = 0
        }
    }
    #endif
}

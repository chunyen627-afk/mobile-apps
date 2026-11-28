import Foundation
import Speech
import UIKit

/// 把手錶送來的錄音（AAC／m4a）轉成文字。手錶只負責錄音，辨識在 iPhone 上做。
final class VoiceTranscriber {

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-TW"))
    private var task: SFSpeechRecognitionTask?

    static var authorized: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }

    static func requestAccess(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async { done(status == .authorized) }
        }
    }

    /// 完成時在主執行緒呼叫：成功給文字，失敗給要顯示在手錶上的原因。
    func transcribe(_ audio: Data, completion: @escaping (_ text: String?, _ problem: String?) -> Void) {
        guard Self.authorized else {
            completion(nil, "請先在 iPhone 工具箱允許語音辨識")
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            completion(nil, "iPhone 目前無法辨識語音")
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("watch-voice-\(UUID().uuidString).m4a")
        do {
            try audio.write(to: url)
        } catch {
            completion(nil, "iPhone 無法儲存錄音")
            return
        }
        // 手機多半在口袋裡：向系統多要一點背景時間把辨識做完
        var background = UIBackgroundTaskIdentifier.invalid
        let endBackground = {
            if background != .invalid {
                UIApplication.shared.endBackgroundTask(background)
                background = .invalid
            }
        }
        background = UIApplication.shared.beginBackgroundTask(withName: "watch-voice") { endBackground() }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        var finished = false
        task?.cancel()
        task = recognizer.recognitionTask(with: request) { result, error in
            DispatchQueue.main.async {
                guard !finished else { return }
                let text = result?.bestTranscription.formattedString ?? ""
                if let result, result.isFinal {
                    finished = true
                } else if error != nil {
                    finished = true
                } else {
                    return
                }
                try? FileManager.default.removeItem(at: url)
                endBackground()
                if text.isEmpty {
                    completion(nil, "沒聽清楚，請再說一次")
                } else {
                    completion(text, nil)
                }
            }
        }
    }
}

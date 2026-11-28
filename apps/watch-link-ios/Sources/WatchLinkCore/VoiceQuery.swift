import Foundation

/// 把語音說的目的地整理成搜尋字詞，並判斷是不是要「離我最近的那一間」。純文字處理，可單元測試。
public enum VoiceQuery {
    private static let leading = ["幫我找", "找一下", "找"]
    private static let nearWords = ["離我最近的", "離我最近", "最近的", "附近的", "最近", "附近"]
    /// 只說類別時，預設就是找最近的。
    private static let categories: Set<String> = [
        "加油站", "餐廳", "便利商店", "超商", "停車場", "機車停車場", "廁所", "公廁", "藥局", "醫院", "診所",
        "咖啡廳", "咖啡店", "早餐店", "小吃", "飲料店", "提款機", "ATM", "機車行", "充電站", "換電站", "超市", "郵局", "銀行", "警察局",
    ]

    public static func parse(_ heard: String) -> (query: String, nearest: Bool) {
        let original = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = original
        for prefix in leading where text.hasPrefix(prefix) && text.count > prefix.count {
            text.removeFirst(prefix.count)
            break
        }
        var nearest = false
        for word in nearWords {
            if let range = text.range(of: word) {
                text.removeSubrange(range)
                nearest = true
                break
            }
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return (original, false) }
        if !nearest { nearest = categories.contains(text) }
        return (text, nearest)
    }
}

/// 一句話的意思：結束導航，或前往某處。
public enum VoiceRequest: Equatable {
    case stop
    case go(String)
}

extension VoiceQuery {
    private static let stopWords = ["結束導航", "停止導航", "取消導航", "不用導航", "關閉導航"]
    private static let goPrefixes = ["幫我導航到", "幫我導航去", "導航到", "導航去", "帶我去", "帶我到",
                                     "我要去", "我要到", "我想去", "我想到", "去", "到"]

    /// 去掉句子頭尾的標點與「導航到」這類開頭。聽不出內容時回傳 nil。
    public static func request(_ heard: String) -> VoiceRequest? {
        var text = heard.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        if text.isEmpty { return nil }
        if stopWords.contains(where: { text.contains($0) }) { return .stop }
        for prefix in goPrefixes where text.hasPrefix(prefix) && text.count > prefix.count {
            text.removeFirst(prefix.count)
            break
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : .go(text)
    }
}

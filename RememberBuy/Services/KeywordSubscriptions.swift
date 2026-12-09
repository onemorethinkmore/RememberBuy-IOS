import Foundation

/// v74 關鍵字特價訂閱（由 Android v54.31 移植）：訂閱關鍵字（例如
/// 奶粉／尿片／咖啡），今日特價一有配對就置頂高亮，背景查價時
/// 出通知。關鍵字同去重簽名只存本地（UserDefaults），唔入 Firestore。

enum KeywordSubscriptionStore {
    private static let keywordsKey = "rb_keyword_subscriptions_v1"

    static func loadKeywords() -> [String] {
        UserDefaults.standard.stringArray(forKey: keywordsKey) ?? []
    }

    static func saveKeywords(_ keywords: [String]) {
        UserDefaults.standard.set(keywords, forKey: keywordsKey)
    }

    /// 加入關鍵字：最少 2 個字、去空白、重複（不分大小寫）唔加。
    /// 回傳更新後清單；唔合資格就回傳原清單。
    @discardableResult
    static func addKeyword(_ raw: String) -> [String] {
        let keyword = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var keywords = loadKeywords()
        guard keyword.count >= 2,
              !keywords.contains(where: { $0.lowercased() == keyword.lowercased() }) else {
            return keywords
        }
        keywords.append(keyword)
        saveKeywords(keywords)
        return keywords
    }

    @discardableResult
    static func removeKeyword(_ keyword: String) -> [String] {
        var keywords = loadKeywords()
        keywords.removeAll { $0.lowercased() == keyword.lowercased() }
        saveKeywords(keywords)
        return keywords
    }
}

enum KeywordSpecialsMatcher {
    struct Match {
        let keyword: String
        let special: TodaySpecial

        /// 去重簽名：關鍵字＋超市＋商品編號＋優惠＋價錢；
        /// 價錢或者優惠變咗會再通知（同 Android 一致）。
        var signature: String {
            let priceKey = special.price.map { String(format: "%.2f", $0) } ?? ""
            return [keyword.lowercased(), special.chain.rawValue, special.itemCode,
                    special.offerText.trimmingCharacters(in: .whitespacesAndNewlines), priceKey]
                .map { $0.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ") }
                .joined(separator: "|")
        }
    }

    static func matches(keyword: String, special: TodaySpecial) -> Bool {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard term.count >= 2 else { return false }
        return special.displayName.lowercased().contains(term) || special.searchText.contains(term)
    }

    /// 每件特價只配第一個合適關鍵字（同 Android 一致）。
    static func matchAll(keywords: [String], specials: [TodaySpecial]) -> [Match] {
        let valid = keywords.filter { $0.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 }
        guard !valid.isEmpty, !specials.isEmpty else { return [] }
        return specials.compactMap { special in
            valid.first { matches(keyword: $0, special: special) }
                .map { Match(keyword: $0, special: special) }
        }
    }

    /// 每個關鍵字今日有幾多件配對特價（訂閱頁 chips 顯示用）。
    static func matchCounts(keywords: [String], specials: [TodaySpecial]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for keyword in keywords {
            counts[keyword] = specials.filter { matches(keyword: keyword, special: $0) }.count
        }
        return counts
    }
}

/// 已通知關鍵字特價簽名嘅本地去重儲存：14 日清理，上限 500 條。
enum KeywordSpecialsNotificationStore {
    private static let defaultsKey = "rb_keyword_specials_notified_v1"
    private static let maxAge: TimeInterval = 14 * 24 * 3600
    private static let maxCount = 500

    static func loadSignatures(now: Date = Date()) -> [String: TimeInterval] {
        let raw = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Double] ?? [:]
        let cutoff = now.timeIntervalSince1970 - maxAge
        return raw.filter { $0.value >= cutoff }
    }

    static func saveSignatures(_ signatures: [String: TimeInterval]) {
        var pruned = signatures
        if pruned.count > maxCount {
            let sorted = pruned.sorted { $0.value > $1.value }
            pruned = Dictionary(uniqueKeysWithValues: Array(sorted.prefix(maxCount)))
        }
        UserDefaults.standard.set(pruned, forKey: defaultsKey)
    }
}

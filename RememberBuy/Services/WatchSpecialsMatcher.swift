import Foundation

/// v70 關注貨品有特價即通知（由 Android v54.24 移植）：
/// 將價格追蹤（只限 notifyOnPromo）同今日特價配對。
/// 配對規則同 Android 一致：itemCode 相同（非空、不分大小寫），
/// 或者關注嘅搜尋詞／商品名（最少 2 個字）出現喺特價嘅
/// 顯示名／搜尋文字入面。同一件特價只配第一件合適嘅關注貨。
enum WatchSpecialsMatcher {
    struct Match {
        let watch: PriceWatch
        let special: TodaySpecial

        /// 去重簽名：同一關注貨＋同一超市＋同一商品編號＋同一優惠＋同一價錢只通知一次；
        /// 價錢或者優惠內容變咗就係新簽名，會再通知。
        var signature: String {
            let watchKey = [watch.id, watch.itemCode, watch.productName]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? watch.searchKeyword
            let priceKey = special.price.map { String(format: "%.2f", $0) } ?? ""
            return [watchKey, special.chain.rawValue, special.itemCode,
                    special.offerText.trimmingCharacters(in: .whitespacesAndNewlines), priceKey]
                .map { $0.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ") }
                .joined(separator: "|")
        }
    }

    static func matches(watch: PriceWatch, special: TodaySpecial) -> Bool {
        guard watch.notifyOnPromo else { return false }
        let watchCode = (watch.itemCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !watchCode.isEmpty,
           watchCode.caseInsensitiveCompare(special.itemCode.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame {
            return true
        }
        let displayName = special.displayName.lowercased()
        for rawTerm in [watch.searchKeyword, watch.productName] {
            let term = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
            guard term.count >= 2 else { continue }
            let lowered = term.lowercased()
            if displayName.contains(lowered) || special.searchText.contains(lowered) {
                return true
            }
        }
        return false
    }

    static func matchAll(watches: [PriceWatch], specials: [TodaySpecial]) -> [Match] {
        let promoWatches = watches.filter(\.notifyOnPromo)
        guard !promoWatches.isEmpty, !specials.isEmpty else { return [] }
        return specials.compactMap { special in
            promoWatches.first { matches(watch: $0, special: special) }
                .map { Match(watch: $0, special: special) }
        }
    }
}

/// 已通知特價簽名嘅本地去重儲存（唔入 Firestore）：
/// 簽名 → 通知時間，14 日後清理，上限 500 條。
enum WatchSpecialsNotificationStore {
    private static let defaultsKey = "rb_watch_specials_notified_v1"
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

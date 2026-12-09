import Foundation
import BackgroundTasks
import UserNotifications

// 本地價格通知（sideload 版可用，唔使 APNs／付費開發者帳戶）：
// - BGAppRefreshTask 定期喺背景查價（實際時間由 iOS 系統決定）
// - 跌到目標價／較上次跌價／有新優惠時，出本地通知
// - 用 lastAlertSignature 去重，同一個價錢狀態唔會重複通知
enum PriceNotificationService {
    static let taskID = "com.rememberbuy.ios.priceCheck"

    private static let watchesDefaultsKey = "rb_price_watches_v1"
    /// 前景 ViewModel 同背景查價共用同一份儲存，用 lock 串行化讀寫，避免互相覆蓋
    private static let storeLock = NSRecursiveLock()
    private static var watchesFileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rb_price_watches.json")
    }

    // MARK: - Notification permission

    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    // MARK: - Background task

    static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else { return }
            scheduleNextCheck()
            let work = Task {
                await runBackgroundPriceCheck()
                refreshTask.setTaskCompleted(success: !Task.isCancelled)
            }
            refreshTask.expirationHandler = { work.cancel() }
        }
    }

    static func scheduleNextCheck() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        // 最早 6 小時後；實際執行時間由 iOS 決定
        request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    // 背景執行：讀最新儲存查價，只合併更新過嘅項目，唔好成份覆寫前景啱啱改完嘅資料
    static func runBackgroundPriceCheck() async {
        let watches = loadWatches()
        // v74：淨訂閱關鍵字、冇價格追蹤嘅用戶都要做背景檢查
        guard !watches.isEmpty || !KeywordSubscriptionStore.loadKeywords().isEmpty else { return }
        var updatedWatches: [PriceWatch] = []
        var alertedWatchKeys = Set<String>()
        for watch in watches {
            if Task.isCancelled { break }
            let quotes = await SupermarketPriceService.shared.searchPrices(keyword: watch.searchKeyword)
            let (updated, alert) = evaluate(watch, quotes: quotes)
            updatedWatches.append(updated)
            if let alert {
                alertedWatchKeys.insert(updated.id ?? updated.searchKeyword)
                await postNotification(title: alert.title, body: alert.body, identifier: "price-\(updated.id ?? updated.searchKeyword)")
            }
        }
        saveUpdatedWatches(updatedWatches)
        // v70 關注貨品有特價即通知（Android v54.24）：同一次背景查價入面
        // 再對今日特價；已經用舊路徑通知過嘅關注貨唔重複通知。
        if !Task.isCancelled {
            let watchNotifiedSpecialIds = await notifyWatchSpecials(
                watches: updatedWatches,
                alreadyAlertedWatchKeys: alertedWatchKeys
            )
            // v74 關鍵字訂閱通知：同一次已經關注通知過嘅特價唔重複
            if !Task.isCancelled {
                await notifyKeywordSpecials(excludingSpecialIds: watchNotifiedSpecialIds)
            }
            // v76 主頁小工具：背景查價完更新特價快照（配對數唔經通知去重過濾）
            if !Task.isCancelled {
                let specials = await SupermarketPriceService.shared.loadTodaySpecials()
                if !specials.isEmpty {
                    let watchMatches = WatchSpecialsMatcher.matchAll(watches: updatedWatches, specials: specials)
                    let keywordMatches = KeywordSpecialsMatcher.matchAll(
                        keywords: KeywordSubscriptionStore.loadKeywords(),
                        specials: specials
                    )
                    WidgetSnapshotStore.updateSpecials(
                        total: specials.count,
                        watchMatchCount: Set(watchMatches.map(\.special.id)).count,
                        keywordMatchCount: Set(keywordMatches.map(\.special.id)).count
                    )
                }
            }
        }
    }

    /// v70：將關注貨（notifyOnPromo）同今日特價配對，新配對先出通知。
    /// 去重簽名存本地（14 日清理）；冇通知權限就唔標記已通知，
    /// 等用戶開返權限之後仲可以收到。
    /// 回傳今次已經關注通知過嘅特價 id（俾關鍵字通知去重）。
    @discardableResult
    static func notifyWatchSpecials(watches: [PriceWatch], alreadyAlertedWatchKeys: Set<String>) async -> Set<String> {
        let specials = await SupermarketPriceService.shared.loadTodaySpecials()
        let matches = WatchSpecialsMatcher.matchAll(watches: watches, specials: specials)
            .filter { !alreadyAlertedWatchKeys.contains($0.watch.id ?? $0.watch.searchKeyword) }
        guard !matches.isEmpty else { return [] }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional else { return [] }
        var signatures = WatchSpecialsNotificationStore.loadSignatures()
        var changed = false
        var notifiedSpecialIds = Set<String>()
        for (index, match) in matches.enumerated() {
            if Task.isCancelled { break }
            guard signatures[match.signature] == nil else { continue }
            let special = match.special
            let chainName = special.chain == .parknshop ? "百佳" : "惠康"
            let priceText = special.price.map { String(format: "$%.2f", $0) } ?? ""
            let body = [special.displayName, chainName, priceText, special.offerText]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            await postNotification(
                title: "你關注嘅貨品今日有特價！",
                body: body,
                identifier: "watch-special-\(index)-\(special.chain.rawValue)-\(special.itemCode)"
            )
            signatures[match.signature] = Date().timeIntervalSince1970
            changed = true
            notifiedSpecialIds.insert(special.id)
        }
        if changed {
            WatchSpecialsNotificationStore.saveSignatures(signatures)
        }
        return notifiedSpecialIds
    }

    /// v74：訂閱關鍵字同今日特價配對，新配對先出通知。
    /// 去重簽名存本地（14 日清理、上限 500）；冇通知權限唔標記。
    static func notifyKeywordSpecials(excludingSpecialIds: Set<String>) async {
        let keywords = KeywordSubscriptionStore.loadKeywords()
        guard !keywords.isEmpty else { return }
        let specials = await SupermarketPriceService.shared.loadTodaySpecials()
        let matches = KeywordSpecialsMatcher.matchAll(keywords: keywords, specials: specials)
            .filter { !excludingSpecialIds.contains($0.special.id) }
        guard !matches.isEmpty else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional else { return }
        var signatures = KeywordSpecialsNotificationStore.loadSignatures()
        var changed = false
        for (index, match) in matches.enumerated() {
            if Task.isCancelled { break }
            guard signatures[match.signature] == nil else { continue }
            let special = match.special
            let chainName = special.chain == .parknshop ? "百佳" : "惠康"
            let priceText = special.price.map { String(format: "$%.2f", $0) } ?? ""
            let body = ["\(match.keyword)：\(special.displayName)", chainName, priceText, special.offerText]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            await postNotification(
                title: "你訂閱嘅關鍵字今日有特價！",
                body: body,
                identifier: "keyword-special-\(index)-\(special.chain.rawValue)-\(special.itemCode)"
            )
            signatures[match.signature] = Date().timeIntervalSince1970
            changed = true
        }
        if changed {
            KeywordSpecialsNotificationStore.saveSignatures(signatures)
        }
    }

    // MARK: - Alert evaluation (shared by foreground refresh and background check)

    static func evaluate(_ watch: PriceWatch, quotes: [SupermarketProductQuote]) -> (updated: PriceWatch, alert: (title: String, body: String)?) {
        var w = watch
        let wQuote = quotes.first { $0.store.contains("惠康") }
        let pQuote = quotes.first { $0.store.contains("百佳") }
        let lowest = [wQuote?.price, pQuote?.price].compactMap { $0 }.min() ?? quotes.first?.price
        let bestStore: String? = {
            switch (wQuote?.price, pQuote?.price) {
            case let (.some(wp), .some(pp)): return wp <= pp ? "惠康 Wellcome" : "百佳 PARKnSHOP"
            case (.some, .none): return "惠康 Wellcome"
            case (.none, .some): return "百佳 PARKnSHOP"
            case (.none, .none): return quotes.first?.store
            }
        }()
        let offerText = [wQuote?.offerText, pQuote?.offerText].compactMap { $0 }.first { !$0.isEmpty }
        let hasPromo = offerText != nil
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let targetHit = w.notifyOnPriceDrop && w.targetPrice != nil && lowest != nil && lowest! <= w.targetPrice!
        let dropped = w.notifyOnPriceDrop && lowest != nil && w.lastLowestPrice != nil && lowest! < w.lastLowestPrice!
        let promoAlert = w.notifyOnPromo && hasPromo
        let signature = "\(bestStore ?? "")|\(lowest.map { String(format: "%.2f", $0) } ?? "-")|\(offerText ?? "")"

        var alert: (title: String, body: String)? = nil
        if (targetHit || dropped || promoAlert), signature != w.lastAlertSignature {
            let priceText = lowest.map { String(format: "HK$%.2f", $0) } ?? ""
            let summary: String
            if targetHit {
                summary = "\(w.productName) 已跌至 \(priceText)（\(bestStore ?? "")），達到你嘅目標價。"
            } else if dropped {
                let oldText = w.lastLowestPrice.map { String(format: "HK$%.2f", $0) } ?? ""
                summary = "\(w.productName) 跌價：\(oldText) → \(priceText)（\(bestStore ?? "")）。"
            } else {
                summary = "\(w.productName) 有新優惠：\(offerText ?? "")（\(bestStore ?? "") \(priceText)）。"
            }
            alert = (title: "價格追蹤提醒", body: summary)
            w.isUnreadAlert = true
            w.alertSummary = summary
            w.lastAlertSignature = signature
            w.lastAlertedAtMillis = nowMs
        }

        w.lastWellcomePrice = wQuote?.price ?? w.lastWellcomePrice
        w.lastWellcomeOffer = wQuote?.offerText ?? w.lastWellcomeOffer
        w.lastParknshopPrice = pQuote?.price ?? w.lastParknshopPrice
        w.lastParknshopOffer = pQuote?.offerText ?? w.lastParknshopOffer
        w.lastLowestPrice = lowest ?? w.lastLowestPrice
        w.lastBestStore = bestStore ?? w.lastBestStore
        w.hasActivePromo = hasPromo
        w.hasPriceDrop = targetHit || dropped
        w.lastCheckedAtMillis = nowMs
        w.updatedAt = Date()
        // v68 價錢走勢：成功查到價先記錄本地快照（前景刷新同背景查價共用呢度；
        // 查唔到價嗰陣 wQuote/pQuote 係 nil，唔會用舊價扮新數據）
        if let watchId = w.id, wQuote != nil || pQuote != nil {
            PriceHistoryStore.recordSnapshot(
                watchId: watchId,
                wellcomePrice: wQuote?.price,
                parknshopPrice: pQuote?.price,
                lowestPrice: lowest,
                atMillis: nowMs
            )
        }
        return (w, alert)
    }

    // MARK: - Local notification

    static func postNotification(title: String, body: String, identifier: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Persistence（前景 ViewModel 同背景查價共用呢個入口，唔好各自覆寫成份檔案）

    static func loadWatches() -> [PriceWatch] {
        storeLock.lock()
        defer { storeLock.unlock() }
        if let data = try? Data(contentsOf: watchesFileURL),
           let decoded = try? JSONDecoder().decode([PriceWatch].self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: watchesDefaultsKey),
           let decoded = try? JSONDecoder().decode([PriceWatch].self, from: data) {
            return decoded
        }
        return []
    }

    static func saveWatches(_ watches: [PriceWatch]) {
        storeLock.lock()
        defer { storeLock.unlock() }
        if let data = try? JSONEncoder().encode(watches) {
            UserDefaults.standard.set(data, forKey: watchesDefaultsKey)
            try? data.write(to: watchesFileURL, options: .atomic)
        }
    }

    /// 以最新儲存為準做一次修改（前景新增／修改／刪除都經呢度，唔會用舊記憶體資料覆蓋背景更新）
    static func updateWatches(_ transform: (inout [PriceWatch]) -> Void) {
        storeLock.lock()
        defer { storeLock.unlock() }
        var latest = loadWatches()
        transform(&latest)
        saveWatches(latest)
    }

    static func upsertWatch(_ watch: PriceWatch) {
        updateWatches { latest in
            if let id = watch.id, let idx = latest.firstIndex(where: { $0.id == id }) {
                if (latest[idx].updatedAt ?? .distantPast) <= (watch.updatedAt ?? .distantPast) {
                    latest[idx] = watch
                }
            } else if let idx = latest.firstIndex(where: { $0.searchKeyword.lowercased() == watch.searchKeyword.lowercased() }) {
                latest[idx] = watch
            } else {
                latest.insert(watch, at: 0)
            }
        }
    }

    static func deleteWatch(id: String) {
        updateWatches { latest in
            latest.removeAll { $0.id == id }
        }
    }

    /// 只合併查價更新過嘅項目；已經俾前景刪走嘅項目唔會復活，前景較新嘅修改唔會俾背景舊資料覆蓋
    static func saveUpdatedWatches(_ updated: [PriceWatch]) {
        updateWatches { latest in
            for watch in updated {
                guard let id = watch.id, let idx = latest.firstIndex(where: { $0.id == id }) else { continue }
                if (latest[idx].updatedAt ?? .distantPast) <= (watch.updatedAt ?? .distantPast) {
                    latest[idx] = watch
                }
            }
        }
    }

    /// 舊 persist 入口嘅安全版：按 id + updatedAt 合併，唔直接成份覆寫
    static func mergeSaveWatches(_ watches: [PriceWatch]) {
        updateWatches { latest in
            var byId: [String: PriceWatch] = [:]
            for watch in latest {
                if let id = watch.id { byId[id] = watch }
            }
            for watch in watches {
                guard let id = watch.id else { continue }
                if let existing = byId[id] {
                    if (existing.updatedAt ?? .distantPast) <= (watch.updatedAt ?? .distantPast) {
                        byId[id] = watch
                    }
                } else {
                    byId[id] = watch
                }
            }
            var merged: [PriceWatch] = []
            var seen = Set<String>()
            for watch in watches {
                if let id = watch.id, let value = byId[id], !seen.contains(id) {
                    merged.append(value)
                    seen.insert(id)
                }
            }
            for watch in latest {
                if let id = watch.id, !seen.contains(id) {
                    merged.append(watch)
                    seen.insert(id)
                }
            }
            latest = merged
        }
    }
}

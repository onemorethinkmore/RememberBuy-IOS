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
                refreshTask.setTaskCompleted(success: true)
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

    // 背景執行：直接讀寫 price watches 儲存（同 ShoppingViewModel 用同一份檔案）
    static func runBackgroundPriceCheck() async {
        var watches = loadWatches()
        guard !watches.isEmpty else { return }
        for idx in watches.indices {
            if Task.isCancelled { break }
            let quotes = await SupermarketPriceService.shared.searchPrices(keyword: watches[idx].searchKeyword)
            let (updated, alert) = evaluate(watches[idx], quotes: quotes)
            watches[idx] = updated
            if let alert {
                await postNotification(title: alert.title, body: alert.body, identifier: "price-\(updated.id ?? updated.searchKeyword)")
            }
        }
        saveWatches(watches)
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

    // MARK: - Persistence (mirrors ShoppingViewModel dual store)

    private static func loadWatches() -> [PriceWatch] {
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

    private static func saveWatches(_ watches: [PriceWatch]) {
        if let data = try? JSONEncoder().encode(watches) {
            UserDefaults.standard.set(data, forKey: watchesDefaultsKey)
            try? data.write(to: watchesFileURL, options: .atomic)
        }
    }
}

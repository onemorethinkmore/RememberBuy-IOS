import Foundation
import BackgroundTasks
import UserNotifications

/// v87 優惠券到期提醒（由 Android v54.44 移植）：一張優惠券（手動加入）。
/// 只存喺手機（Documents/loyalty_cards/coupons.json），
/// 永遠唔寫 Firestore、唔同步、唔 log。
struct Coupon: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    /// 商戶／品牌，例如：百佳、惠康、萬寧
    var store: String = ""
    var title: String = ""
    /// 到期日（本地午夜毫秒；0 = 未設定）
    var expiryDateMillis: Int64 = 0
    var notes: String = ""
    var used: Bool = false
    var createdAt: Double = Date().timeIntervalSince1970 * 1000
    /// v95 優惠券掃碼（Android v54.58）：條碼／QR 內容同格式，只存本地 JSON。
    /// codeFormat 空白代表未指定，顯示時按內容推斷。
    var codeValue: String = ""
    var codeFormat: String = ""

    enum CodingKeys: String, CodingKey {
        case id, store, title, expiryDateMillis, notes, used, createdAt, codeValue, codeFormat
    }

    init() {}

    /// 舊版 coupons.json 冇 codeValue/codeFormat 都要讀到；合成 Decodable
    /// 對缺 key 會 throw，唔可以只靠 property default。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        store = try c.decodeIfPresent(String.self, forKey: .store) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        expiryDateMillis = try c.decodeIfPresent(Int64.self, forKey: .expiryDateMillis) ?? 0
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        used = try c.decodeIfPresent(Bool.self, forKey: .used) ?? false
        createdAt = try c.decodeIfPresent(Double.self, forKey: .createdAt) ?? Date().timeIntervalSince1970 * 1000
        codeValue = try c.decodeIfPresent(String.self, forKey: .codeValue) ?? ""
        codeFormat = try c.decodeIfPresent(String.self, forKey: .codeFormat) ?? ""
    }

    /// 顯示條碼用格式：有儲存格式就用儲存，冇就按內容推斷
    /// （12/13 位數字 EAN-13，其餘 Code 128；同 LoyaltyBarcode 一致）。
    var barcodeFormat: LoyaltyBarcodeFormat {
        LoyaltyBarcodeFormat(rawValue: codeFormat) ?? LoyaltyBarcode.detectFormat(codeValue)
    }

    var expiryDate: Date? {
        expiryDateMillis > 0 ? Date(timeIntervalSince1970: Double(expiryDateMillis) / 1000) : nil
    }
}

enum CouponStore {
    private static var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("loyalty_cards", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("coupons.json")
    }

    static func load() -> [Coupon] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([Coupon].self, from: data)) ?? []
    }

    static func save(_ coupons: [Coupon]) {
        guard let data = try? JSONEncoder().encode(coupons) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}

/// v87：優惠券到期提醒純邏輯（唔掂 UI／通知，可單元測試）。
/// 提醒時機：到期前 3 日同到期當日各一次（本地通知）。
enum CouponReminders {
    static let kind3Days = "3d"
    static let kindToday = "today"

    /// 本地當日午夜。
    static func startOfDay(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date)
    }

    /// 由今日午夜計，到期日仲有幾多日（負數 = 已經過期）。
    static func daysUntilExpiry(_ coupon: Coupon, now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard let expiry = coupon.expiryDate else { return nil }
        let from = startOfDay(now, calendar: calendar)
        let to = startOfDay(expiry, calendar: calendar)
        return calendar.dateComponents([.day], from: from, to: to).day
    }

    /// 呢張券今刻到期邊種提醒（已用／已過期／冇到期日 → 冇）。
    static func dueKinds(_ coupon: Coupon, now: Date = Date(), calendar: Calendar = .current) -> [String] {
        guard !coupon.used, let days = daysUntilExpiry(coupon, now: now, calendar: calendar) else { return [] }
        switch days {
        case 3: return [kind3Days]
        case 0: return [kindToday]
        default: return []
        }
    }

    static func daysLabel(days: Int?) -> String {
        guard let days else { return "" }
        switch days {
        case ..<0: return "已過期"
        case 0: return "今日到期"
        case 1: return "聽日到期"
        default: return "仲有 \(days) 日到期"
        }
    }
}

/// v87：優惠券到期提醒通知（每日一次背景檢查＋開 App 時即刻檢查，
/// 共用去重記錄）。同一張券同一種提醒唔重複發。
enum CouponReminderService {
    static let taskID = "com.rememberbuy.ios.couponCheck"

    private static let notifiedDefaultsKey = "rb_coupon_notified_v1"
    private static let maxEntries = 500
    private static let retentionDays = 60

    // MARK: - Background task

    static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else { return }
            scheduleNextCheckIfNeeded()
            let work = Task {
                await checkAndNotifyIfNeeded()
                refreshTask.setTaskCompleted(success: !Task.isCancelled)
            }
            refreshTask.expirationHandler = { work.cancel() }
        }
    }

    /// 有未用、未過期嘅券先排每日檢查；冇就唔排，慳電。
    static func scheduleNextCheckIfNeeded() {
        let hasValid = CouponStore.load().contains { coupon in
            !coupon.used
                && (CouponReminders.daysUntilExpiry(coupon) ?? -1) >= 0
        }
        guard hasValid else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 24 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: - Check + notify (background + 開 App 共用)

    /// 即刻檢查所有優惠券，發出今刻到期嘅提醒（去重後）。
    /// 回傳今次實際發出咗幾多張券嘅提醒（0 = 冇嘢要提醒）。
    @discardableResult
    static func checkAndNotifyIfNeeded() async -> Int {
        guard await PriceNotificationService.isAuthorized() else { return 0 }
        let coupons = CouponStore.load()
        guard !coupons.isEmpty else { return 0 }
        var notified = loadNotified()
        let now = Date()
        // 每張券最多一種提醒係今刻到期（3 日前／當日唔會同一日）
        var due: [(coupon: Coupon, kind: String)] = []
        for coupon in coupons {
            guard let kind = CouponReminders.dueKinds(coupon, now: now).first else { continue }
            guard notified["\(coupon.id)|\(kind)"] == nil else { continue }
            due.append((coupon, kind))
        }
        guard !due.isEmpty else { return 0 }
        await postReminderNotification(due: due)
        for (coupon, kind) in due {
            notified["\(coupon.id)|\(kind)"] = now.timeIntervalSince1970
        }
        saveNotified(notified)
        return due.count
    }

    /// 一個通知列出最多 5 張券（同 Android v54.44 一致）。
    private static func postReminderNotification(due: [(coupon: Coupon, kind: String)]) async {
        let hasToday = due.contains { $0.kind == CouponReminders.kindToday }
        let title = hasToday ? "優惠券今日到期" : "優惠券就快到期"
        let lines = due.prefix(5).map { item in
            let days = CouponReminders.daysUntilExpiry(item.coupon)
            let store = item.coupon.store.trimmingCharacters(in: .whitespacesAndNewlines)
            let head = store.isEmpty ? item.coupon.title : "\(store) \(item.coupon.title)"
            return "\(head)（\(CouponReminders.daysLabel(days: days))）"
        }
        await PriceNotificationService.postNotification(
            title: title,
            body: lines.joined(separator: "\n"),
            identifier: "coupon-reminder-\(Int(Date().timeIntervalSince1970))",
            categoryIdentifier: "couponReminder"
        )
    }

    // MARK: - Dedup store

    private static func loadNotified() -> [String: Double] {
        (UserDefaults.standard.dictionary(forKey: notifiedDefaultsKey) as? [String: Double]) ?? [:]
    }

    private static func saveNotified(_ records: [String: Double]) {
        var pruned = records
        let cutoff = Date().timeIntervalSince1970 - Double(retentionDays * 24 * 3600)
        pruned = pruned.filter { $0.value >= cutoff }
        if pruned.count > maxEntries {
            let sorted = pruned.sorted { $0.value > $1.value }
            pruned = Dictionary(uniqueKeysWithValues: Array(sorted.prefix(maxEntries)))
        }
        UserDefaults.standard.set(pruned, forKey: notifiedDefaultsKey)
    }
}

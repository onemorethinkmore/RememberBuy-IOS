import Foundation

/// v69 存貨低水位提醒（由 Android v54.22 移植）：每件存貨嘅提醒水平、
/// 「自動加入購物清單」開關，同埋已經自動加入過嘅低水位 episode 記錄，
/// 全部只存喺手機（Documents/low_stock/settings.json，另有 UserDefaults
/// 鏡像做雙重備份，同 StorageExpiryStore 一致）。
///
/// 點解唔寫入 Firestore：storageItems 嘅 rules 用咗嚴格 allowlist，
/// 唔接受新欄位，所以同到期日一樣只存本地，唔會同步去其他裝置。
struct LowStockSettings: Codable {
    /// storageItemId → 提醒水平（冇設定 = 預設 1）
    var levels: [String: Int] = [:]
    /// 「自動加入購物清單」開關
    var autoAdd: Bool = false
    /// 已經自動加入過、而家仲喺低水位 episode 入面嘅存貨 id；
    /// 數量升返高過提醒水平就會移走，下次再跌先會再自動加入。
    var autoAddedIds: [String] = []

    static let defaultLevel = 1

    func level(for itemId: String?) -> Int {
        guard let itemId, let value = levels[itemId] else { return Self.defaultLevel }
        return min(99, max(0, value))
    }
}

enum LowStockStore {
    private static let defaultsKey = "rb_low_stock_settings_v1"
    private static let storeLock = NSRecursiveLock()

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("low_stock", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }

    static func load() -> LowStockSettings {
        storeLock.lock()
        defer { storeLock.unlock() }
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(LowStockSettings.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(LowStockSettings.self, from: data) {
            return decoded
        }
        return LowStockSettings()
    }

    static func save(_ settings: LowStockSettings) {
        storeLock.lock()
        defer { storeLock.unlock() }
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

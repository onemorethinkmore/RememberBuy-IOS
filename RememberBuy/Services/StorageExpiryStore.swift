import Foundation

/// v68 存貨到期日（由 Android v54.20 移植）：存放商品嘅到期日只存喺手機
/// （Documents/storage_expiry/expiries.json，storageItemId → 到期日毫秒；
/// 另有 UserDefaults 鏡像做雙重備份）。
///
/// 點解唔寫入 Firestore：storageItems 嘅 rules 用咗嚴格 allowlist，
/// create / update 唔接受 expiry 相關欄位，而家唔可以改 rules，
/// 所以到期日只存本地，唔會同步去其他裝置。刪除存放商品時
/// 會一併清走佢嘅本地到期日。
enum StorageExpiryStore {
    private static let defaultsKey = "rb_storage_expiries_v1"
    private static let storeLock = NSRecursiveLock()

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("storage_expiry", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("expiries.json")
    }

    static func loadAll() -> [String: Int64] {
        storeLock.lock()
        defer { storeLock.unlock() }
        return loadUnlocked()
    }

    private static func loadUnlocked() -> [String: Int64] {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: Int64].self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([String: Int64].self, from: data) {
            return decoded
        }
        return [:]
    }

    private static func saveUnlocked(_ all: [String: Int64]) {
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    static func saveExpiry(itemId: String, expiryMillis: Int64) {
        guard !itemId.isEmpty else { return }
        storeLock.lock()
        defer { storeLock.unlock() }
        var all = loadUnlocked()
        all[itemId] = expiryMillis
        saveUnlocked(all)
    }

    static func clearExpiry(itemId: String) {
        guard !itemId.isEmpty else { return }
        storeLock.lock()
        defer { storeLock.unlock() }
        var all = loadUnlocked()
        if all.removeValue(forKey: itemId) != nil {
            saveUnlocked(all)
        }
    }

    /// 由到期日毫秒計仲有幾多日（負數 = 已過期；以日曆日計，同 Android 一致）。
    static func daysUntilExpiry(expiryMillis: Int64, now: Date = Date()) -> Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let expiryDay = cal.startOfDay(for: Date(timeIntervalSince1970: Double(expiryMillis) / 1000))
        return cal.dateComponents([.day], from: today, to: expiryDay).day ?? 0
    }
}

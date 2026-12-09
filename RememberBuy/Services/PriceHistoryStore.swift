import Foundation

/// v68 價錢走勢：追蹤商品嘅價錢歷史快照，只存喺手機
/// （Documents/price_history/history.json，一個 JSON 檔，watchId → 點列；
/// 另有 UserDefaults 鏡像，同價格追蹤儲存一樣做雙重備份）。
/// 唔經 Firestore，唔使改 rules / schema。
///
/// 記錄規則（誠實累積，唔捏造歷史，同 Android v54.20 一致）：
/// - 每次成功查價先記錄；查唔到價（兩間店都冇價）唔記錄。
/// - 每件商品每日最多一個點：同日再查價，價錢有變就更新嗰日個點，
///   價錢冇變就唔郁。
/// - 只保留最近 120 日、每件商品最多 150 個點，舊嘅自動清理。
enum PriceHistoryStore {
    static let maxDays: Int64 = 120
    static let maxPointsPerWatch = 150
    private static let dayMillis: Int64 = 24 * 60 * 60 * 1000
    private static let defaultsKey = "rb_price_history_v1"
    /// v71：消委會 OPW 回填點獨立檔案＋鏡像，唔同本地快照撈亂
    private static let opwDefaultsKey = "rb_price_history_opw_v1"
    /// 前景 ViewModel 同背景查價共用同一份儲存，用 lock 串行化讀寫
    private static let storeLock = NSRecursiveLock()

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("price_history", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    private static var opwFileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("price_history", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history_opw.json")
    }

    /// v71：合併本地快照＋消委會 OPW 回填。同一日有本地點就用本地
    /// （真實查價、優惠均價），回填只補冇本地點嘅日子；120 日／150 點上限不變。
    static func loadAll() -> [String: [PriceHistoryPoint]] {
        storeLock.lock()
        defer { storeLock.unlock() }
        let local = loadUnlocked()
        let opw = loadOpwUnlocked()
        if opw.isEmpty { return local }
        let cutoff = Int64(Date().timeIntervalSince1970 * 1000) - maxDays * dayMillis
        var merged: [String: [PriceHistoryPoint]] = [:]
        for watchId in Set(local.keys).union(opw.keys) {
            var byDay: [String: PriceHistoryPoint] = [:]
            for point in opw[watchId] ?? [] { byDay[dayKey(point.atMillis)] = point }
            for point in local[watchId] ?? [] { byDay[dayKey(point.atMillis)] = point }
            merged[watchId] = Array(byDay.values
                .filter { $0.atMillis >= cutoff }
                .sorted { $0.atMillis < $1.atMillis }
                .suffix(maxPointsPerWatch))
        }
        return merged
    }

    /// v71：本地快照點數（唔計回填），回填觸發判斷用。
    static func localPointCount(watchId: String) -> Int {
        storeLock.lock()
        defer { storeLock.unlock() }
        return loadUnlocked()[watchId]?.count ?? 0
    }

    /// v71：儲存／更新消委會回填點（獨立檔案，唔郁本地 history.json）。
    static func saveOpwPoints(_ pointsByWatch: [String: [PriceHistoryPoint]]) {
        storeLock.lock()
        defer { storeLock.unlock() }
        var all = loadOpwUnlocked()
        let cutoff = Int64(Date().timeIntervalSince1970 * 1000) - maxDays * dayMillis
        for (watchId, points) in pointsByWatch {
            if points.isEmpty {
                all.removeValue(forKey: watchId)
            } else {
                all[watchId] = Array(points
                    .filter { $0.atMillis >= cutoff }
                    .sorted { $0.atMillis < $1.atMillis }
                    .suffix(maxPointsPerWatch))
            }
        }
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: opwDefaultsKey)
            try? data.write(to: opwFileURL, options: .atomic)
        }
    }

    private static func loadOpwUnlocked() -> [String: [PriceHistoryPoint]] {
        if let data = try? Data(contentsOf: opwFileURL),
           let decoded = try? JSONDecoder().decode([String: [PriceHistoryPoint]].self, from: data) {
            return decoded.mapValues { $0.sorted { $0.atMillis < $1.atMillis } }
        }
        if let data = UserDefaults.standard.data(forKey: opwDefaultsKey),
           let decoded = try? JSONDecoder().decode([String: [PriceHistoryPoint]].self, from: data) {
            return decoded.mapValues { $0.sorted { $0.atMillis < $1.atMillis } }
        }
        return [:]
    }

    private static func dayKey(_ millis: Int64) -> String {
        let cal = Calendar.current
        let date = Date(timeIntervalSince1970: Double(millis) / 1000)
        return "\(cal.component(.year, from: date))-\(cal.ordinality(of: .day, in: .year, for: date) ?? 0)"
    }

    private static func loadUnlocked() -> [String: [PriceHistoryPoint]] {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: [PriceHistoryPoint]].self, from: data) {
            return decoded.mapValues { $0.sorted { $0.atMillis < $1.atMillis } }
        }
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([String: [PriceHistoryPoint]].self, from: data) {
            return decoded.mapValues { $0.sorted { $0.atMillis < $1.atMillis } }
        }
        return [:]
    }

    private static func saveUnlocked(_ all: [String: [PriceHistoryPoint]]) {
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    /// 記錄一個快照。回傳 true 表示數據有變（新加／更新咗一個點），
    /// false 表示冇嘢好記（冇價錢／同日價錢冇變）。
    @discardableResult
    static func recordSnapshot(
        watchId: String,
        wellcomePrice: Double?,
        parknshopPrice: Double?,
        lowestPrice: Double?,
        atMillis: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> Bool {
        guard !watchId.isEmpty else { return false }
        guard wellcomePrice != nil || parknshopPrice != nil || lowestPrice != nil else { return false }
        storeLock.lock()
        defer { storeLock.unlock() }
        var all = loadUnlocked()
        let cutoff = atMillis - maxDays * dayMillis
        var kept = (all[watchId] ?? [])
            .filter { $0.atMillis >= cutoff }
            .sorted { $0.atMillis < $1.atMillis }
        let newPoint = PriceHistoryPoint(
            atMillis: atMillis,
            wellcomePrice: wellcomePrice,
            parknshopPrice: parknshopPrice,
            lowestPrice: lowestPrice
        )
        if let sameDayIndex = kept.firstIndex(where: { isSameDay($0.atMillis, atMillis) }) {
            let existing = kept[sameDayIndex]
            if existing.wellcomePrice == wellcomePrice,
               existing.parknshopPrice == parknshopPrice,
               existing.lowestPrice == lowestPrice {
                return false
            }
            kept[sameDayIndex] = newPoint
        } else {
            kept.append(newPoint)
        }
        while kept.count > maxPointsPerWatch {
            kept.removeFirst()
        }
        all[watchId] = kept
        saveUnlocked(all)
        return true
    }

    /// 移除追蹤商品時，一併清走佢嘅歷史。
    static func removeWatch(watchId: String) {
        guard !watchId.isEmpty else { return }
        storeLock.lock()
        defer { storeLock.unlock() }
        var all = loadUnlocked()
        if all.removeValue(forKey: watchId) != nil {
            saveUnlocked(all)
        }
        // v71：回填點一併清走
        var opw = loadOpwUnlocked()
        if opw.removeValue(forKey: watchId) != nil,
           let data = try? JSONEncoder().encode(opw) {
            UserDefaults.standard.set(data, forKey: opwDefaultsKey)
            try? data.write(to: opwFileURL, options: .atomic)
        }
    }

    private static func isSameDay(_ aMillis: Int64, _ bMillis: Int64) -> Bool {
        let cal = Calendar.current
        let a = Date(timeIntervalSince1970: Double(aMillis) / 1000)
        let b = Date(timeIntervalSince1970: Double(bMillis) / 1000)
        return cal.isDate(a, inSameDayAs: b)
    }
}

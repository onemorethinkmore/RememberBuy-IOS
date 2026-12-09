import Foundation
import Compression

/// v71 消委會歷史價回填嘅 UI 狀態（由 Android v54.25 移植）。
enum OpwBackfillUiState {
    case idle
    case needsConsent
    case loading
    case declined
    case done
    case unavailable
}

/// 回填狀態（本地 only）：同意與否、已下載檔案、每件追蹤商品嘅嘗試記錄。
struct OpwBackfillState: Codable {
    var consentGranted: Bool = false
    var consentDeclined: Bool = false
    var archivesDownloaded: [String] = []
    var attemptedAtMillis: [String: Int64] = [:]
    var foundByWatch: [String: Bool] = [:]
}

/// v71：由消委會格價資訊通（OPW，經 DATA.GOV.HK Historical Archive）
/// 回填過去 90 日價錢入價錢走勢圖，同 Android v54.25 一致。
///
/// - 冇 per-item endpoint：下載月度 zip（過去月份）＋逐日 zip（當月），
///   一次過約 9.8MB，逐行掃 CSV，只留低追蹤商品 itemCode 嘅行。
/// - zip 留喺 Caches/opw_history，新加追蹤商品重用，唔使再下載
///   （同 iOS OPW session 快取分開，呢個係持久快取）。
/// - iOS 冇內置 zip 容器讀取，項目亦冇 zip library，所以下面有個
///   最小 zip reader：讀 central directory，stored 直接取，
///   deflate 用 Compression framework 解（COMPRESSION_ZLIB 喺
///   Apple 平台係 raw DEFLATE，正好係 zip entry 嘅格式）。
/// - 回填點存入 PriceHistoryStore 嘅 history_opw.json，同本地快照
///   分開；合併時本地點優先。OPW「價格」係標價（優惠另欄），本地
///   快照係優惠均價，所以做緊優惠嘅日子回填線可能高過本地線——
///   唔 parse 優惠文字計均價，靠本地優先＋來源標示講清楚。
/// - 只限 OPW 覆蓋商品（itemCode 以 P0 開頭、約 2,759 件）；搵唔到
///   或者品牌／貨名對唔上就唔採用，30 日內唔重試。
/// - 失敗靜靜地保留現有圖表，下次開圖再試；部分檔案成功就用成功嗰啲。
enum OpwHistoryBackfill {
    private static let csvURL = "https://online-price-watch.consumer.org.hk/opw/opendata/pricewatch_zh-Hant.csv"
    private static let listURL = "https://app.data.gov.hk/v1/historical-archive/list-file-versions"
    private static let getURL = "https://app.data.gov.hk/v1/historical-archive/get-file"
    private static let backfillDays = 90
    private static let retryAfterMillis: Int64 = 30 * 24 * 60 * 60 * 1000
    static let minLocalPoints = 14

    private static let stateLock = NSLock()
    private static let stateDefaultsKey = "rb_opw_backfill_state_v1"

    private static var stateFileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("price_history", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("opw_state.json")
    }

    private static var cacheDirURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("opw_history", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func loadState() -> OpwBackfillState {
        stateLock.lock()
        defer { stateLock.unlock() }
        return loadStateUnlocked()
    }

    private static func loadStateUnlocked() -> OpwBackfillState {
        if let data = try? Data(contentsOf: stateFileURL),
           let decoded = try? JSONDecoder().decode(OpwBackfillState.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: stateDefaultsKey),
           let decoded = try? JSONDecoder().decode(OpwBackfillState.self, from: data) {
            return decoded
        }
        return OpwBackfillState()
    }

    private static func saveState(_ state: OpwBackfillState) {
        stateLock.lock()
        defer { stateLock.unlock() }
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: stateDefaultsKey)
            try? data.write(to: stateFileURL, options: .atomic)
        }
    }

    static func grantConsent() {
        var state = loadState()
        state.consentGranted = true
        state.consentDeclined = false
        saveState(state)
    }

    static func declineConsent() {
        var state = loadState()
        state.consentDeclined = true
        saveState(state)
    }

    /// 呢件追蹤商品使唔使（再）回填：OPW 編號、本地點數少過 14，
    /// 而且唔係 30 日內已經嘗試過（搵到定搵唔到都計）。
    static func isEligible(watch: PriceWatch, localPointCount: Int) -> Bool {
        guard let code = watch.itemCode, code.hasPrefix("P0") else { return false }
        guard localPointCount < minLocalPoints else { return false }
        guard let watchId = watch.id, !watchId.isEmpty else { return false }
        guard let attemptedAt = loadState().attemptedAtMillis[watchId] else { return true }
        return Int64(Date().timeIntervalSince1970 * 1000) - attemptedAt >= retryAfterMillis
    }

    /// 執行回填：一次過處理所有傳入嘅追蹤商品。回傳 true 表示所有
    /// 需要嘅檔案都拎到（下載或 cache）；false 表示有檔案失敗，今次
    /// 結果可能唔完整，唔會標記已嘗試，下次再試。
    static func run(watches: [PriceWatch]) async -> Bool {
        let targets = watches.filter { watch in
            guard let code = watch.itemCode, code.hasPrefix("P0") else { return false }
            guard let watchId = watch.id, !watchId.isEmpty else { return false }
            return true
        }
        if targets.isEmpty { return true }
        var byCode: [String: [PriceWatch]] = [:]
        for watch in targets {
            if let code = watch.itemCode {
                byCode[code, default: []].append(watch)
            }
        }

        guard let archives = await listArchives(), !archives.isEmpty else { return false }

        var allOk = true
        var downloaded = Set(loadState().archivesDownloaded)
        // watchId -> dayMillis -> [wellcome, parknshop]
        var collected: [String: [Int64: [Double?]]] = [:]
        var identityOk: [String: Bool] = [:]

        for archive in archives {
            guard let zipData = await ensureArchive(archive) else {
                allOk = false
                continue
            }
            downloaded.insert(archive.timestamp)
            if !parseArchive(zipData, archive: archive, byCode: byCode,
                             collected: &collected, identityOk: &identityOk) {
                allOk = false
                // 壞檔唔留喺 cache，下次重新下載
                try? FileManager.default.removeItem(
                    at: cacheDirURL.appendingPathComponent(archive.safeFilename))
            }
        }

        // 儲存回填點（品牌／貨名對唔上嘅商品唔採用）
        var pointsByWatch: [String: [PriceHistoryPoint]] = [:]
        var foundByWatch: [String: Bool] = [:]
        for watch in targets {
            guard let watchId = watch.id else { continue }
            let days = collected[watchId] ?? [:]
            let adopt = identityOk[watchId] == true && !days.isEmpty
            foundByWatch[watchId] = adopt
            pointsByWatch[watchId] = adopt
                ? days.keys.sorted().map { dayMillis in
                    let prices = days[dayMillis] ?? [nil, nil]
                    return PriceHistoryPoint(
                        atMillis: dayMillis,
                        wellcomePrice: prices[0],
                        parknshopPrice: prices[1],
                        lowestPrice: [prices[0], prices[1]].compactMap { $0 }.min()
                    )
                }
                : []
        }
        PriceHistoryStore.saveOpwPoints(pointsByWatch)

        var state = loadState()
        state.archivesDownloaded = Array(downloaded)
        if allOk {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            for watch in targets {
                if let watchId = watch.id {
                    state.attemptedAtMillis[watchId] = now
                }
            }
        }
        for (watchId, found) in foundByWatch {
            state.foundByWatch[watchId] = found
        }
        saveState(state)
        return allOk
    }

    private struct Archive {
        var timestamp: String
        var filename: String
        var period: String
        var safeFilename: String {
            (filename as NSString).lastPathComponent
        }
    }

    /// 問 list-file-versions 拎實際檔案清單，唔 hardcode 月度打包規則。
    private static func listArchives() async -> [Archive]? {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd"
        let cal = Calendar.current
        guard let end = cal.date(byAdding: .day, value: -1, to: Date()),
              let start = cal.date(byAdding: .day, value: -backfillDays, to: Date()) else {
            return nil
        }
        var components = URLComponents(string: listURL)
        components?.queryItems = [
            URLQueryItem(name: "url", value: csvURL),
            URLQueryItem(name: "start", value: fmt.string(from: start)),
            URLQueryItem(name: "end", value: fmt.string(from: end))
        ]
        guard let url = components?.url else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = json["data-files"] as? [[String: Any]] else {
            return nil
        }
        var result: [Archive] = []
        for item in files {
            guard let timestamp = item["timestamp"] as? String, !timestamp.isEmpty,
                  let filename = item["filename"] as? String, !filename.isEmpty else {
                continue
            }
            result.append(Archive(timestamp: timestamp, filename: filename,
                                  period: item["period"] as? String ?? ""))
        }
        return result.sorted { $0.timestamp < $1.timestamp }
    }

    /// Cache 有就重用，冇就下載（先寫 .tmp，成功先 rename）。
    private static func ensureArchive(_ archive: Archive) async -> Data? {
        let target = cacheDirURL.appendingPathComponent(archive.safeFilename)
        if let data = try? Data(contentsOf: target), !data.isEmpty {
            return data
        }
        var components = URLComponents(string: getURL)
        components?.queryItems = [
            URLQueryItem(name: "url", value: csvURL),
            URLQueryItem(name: "time", value: archive.timestamp)
        ]
        guard let url = components?.url else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              !data.isEmpty else {
            return nil
        }
        let tmp = cacheDirURL.appendingPathComponent(archive.safeFilename + ".tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: tmp, to: target)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            // 寫 cache 失敗都照用今次下載到嘅數據
        }
        return data
    }

    private static func parseArchive(
        _ zipData: Data,
        archive: Archive,
        byCode: [String: [PriceWatch]],
        collected: inout [String: [Int64: [Double?]]],
        identityOk: inout [String: Bool]
    ) -> Bool {
        guard let entries = MiniZip.entries(in: zipData) else { return false }
        let cal = Calendar.current
        guard let cutoffDate = cal.date(byAdding: .day, value: -backfillDays, to: Date()) else {
            return false
        }
        let cutoff = Int64(cal.startOfDay(for: cutoffDate).timeIntervalSince1970 * 1000)
        var ok = true
        for entry in entries {
            let name = entry.name
            guard !name.hasSuffix("/"), name.lowercased().hasSuffix(".csv") else { continue }
            guard let dayMillis = dayMillisFromName(name, archive: archive),
                  dayMillis >= cutoff else { continue }
            guard let csvData = MiniZip.extract(entry, from: zipData) else {
                ok = false
                continue
            }
            parseCsv(csvData, dayMillis: dayMillis, byCode: byCode,
                     collected: &collected, identityOk: &identityOk)
        }
        return ok
    }

    /// 檔案名格式：20261208-1103-pricewatch_zh-Hant.csv（前面可能有 URL 前綴路徑）。
    private static func dayMillisFromName(_ entryName: String, archive: Archive) -> Int64? {
        let base = (entryName as NSString).lastPathComponent
        var dateText: String? = nil
        let chars = Array(base)
        if chars.count >= 8 {
            for i in 0...(chars.count - 8) {
                let slice = String(chars[i..<(i + 8)])
                if slice.hasPrefix("20"), slice.allSatisfy({ $0.isNumber }) {
                    dateText = slice
                    break
                }
            }
        }
        if dateText == nil, archive.period == "D" {
            dateText = archive.timestamp
        }
        guard let text = dateText, text.count == 8,
              let year = Int(text.prefix(4)),
              let month = Int(text.dropFirst(4).prefix(2)),
              let day = Int(text.dropFirst(6).prefix(2)) else {
            return nil
        }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        guard let date = Calendar.current.date(from: components) else { return nil }
        return Int64(date.timeIntervalSince1970 * 1000)
    }

    private static func parseCsv(
        _ csvData: Data,
        dayMillis: Int64,
        byCode: [String: [PriceWatch]],
        collected: inout [String: [Int64: [Double?]]],
        identityOk: inout [String: Bool]
    ) {
        let text = String(decoding: csvData, as: UTF8.self)
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine)
            // 快速篩走：冇目標編號嘅行唔使 parse
            guard line.contains(",P0") else { continue }
            let fields = parseCsvLine(line)
            guard fields.count >= 8,
                  let watches = byCode[fields[3].trimmingCharacters(in: .whitespaces)] else {
                continue
            }
            let brand = fields[4].trimmingCharacters(in: .whitespaces)
            let productName = fields[5].trimmingCharacters(in: .whitespaces)
            let chain = fields[6].trimmingCharacters(in: .whitespaces).uppercased()
            guard let price = Double(fields[7].trimmingCharacters(in: .whitespaces)),
                  price > 0, chain == "WELLCOME" || chain == "PARKNSHOP" else {
                continue
            }
            for watch in watches {
                guard let watchId = watch.id else { continue }
                let ok: Bool
                if let existing = identityOk[watchId] {
                    ok = existing
                } else {
                    ok = identityMatches(watch: watch, brand: brand, productName: productName)
                    identityOk[watchId] = ok
                }
                if ok {
                    var days = collected[watchId] ?? [:]
                    var prices = days[dayMillis] ?? [nil, nil]
                    if chain == "WELLCOME" { prices[0] = price } else { prices[1] = price }
                    days[dayMillis] = prices
                    collected[watchId] = days
                }
            }
        }
    }

    /// 核對品牌／貨名：追蹤商品名或搜尋字包含 OPW 品牌或貨名
    /// （或反過來）先採用，防編號重用／配錯商品。
    private static func identityMatches(watch: PriceWatch, brand: String, productName: String) -> Bool {
        func norm(_ s: String) -> String {
            String(s.lowercased().unicodeScalars.filter {
                !CharacterSet.whitespacesAndNewlines.contains($0)
                    && !CharacterSet.punctuationCharacters.contains($0)
            }.map { Character($0) })
        }
        let watchText = norm(watch.productName + watch.searchKeyword)
        if watchText.isEmpty { return true }
        let brandNorm = norm(brand)
        let nameNorm = norm(productName)
        return (brandNorm.count >= 2 && watchText.contains(brandNorm))
            || (nameNorm.count >= 2 && watchText.contains(nameNorm))
            || (nameNorm.count >= 2 && nameNorm.contains(watchText))
    }

    /// 簡單 CSV 行 parser：支援引號包住同 "" 跳脫。
    private static func parseCsvLine(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes, c == "\"", i + 1 < chars.count, chars[i + 1] == "\"" {
                current.append("\"")
                i += 1
            } else if c == "\"" {
                inQuotes.toggle()
            } else if c == ",", !inQuotes {
                fields.append(current)
                current = ""
            } else {
                current.append(c)
            }
            i += 1
        }
        fields.append(current)
        return fields
    }
}

/// 最小 zip reader（v71）：只支援 stored（0）同 deflate（8）entry，
/// 唔支援 zip64／加密——OPW archive 係普通 zip，夠用。
/// deflate 用 Compression framework：COMPRESSION_ZLIB 喺 Apple 平台
/// 解嘅係 raw DEFLATE（RFC 1951，冇 zlib header/trailer），正好係
/// zip entry 嘅壓縮格式。
enum MiniZip {
    struct Entry {
        var name: String
        var method: UInt16
        var compressedSize: Int
        var uncompressedSize: Int
        var localHeaderOffset: Int
    }

    private static func u16(_ bytes: [UInt8], _ offset: Int) -> Int? {
        guard offset >= 0, offset + 2 <= bytes.count else { return nil }
        return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
    }

    private static func u32(_ bytes: [UInt8], _ offset: Int) -> Int? {
        guard offset >= 0, offset + 4 <= bytes.count else { return nil }
        return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            | (Int(bytes[offset + 2]) << 16) | (Int(bytes[offset + 3]) << 24)
    }

    static func entries(in data: Data) -> [Entry]? {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { return nil }
        // 搵 End Of Central Directory（由尾向前掃，comment 最長 64KB）
        var eocd: Int? = nil
        let scanStart = max(0, bytes.count - 22 - 65536)
        var i = bytes.count - 22
        while i >= scanStart {
            if u32(bytes, i) == 0x06054B50 {
                eocd = i
                break
            }
            i -= 1
        }
        guard let eocdOffset = eocd,
              let total = u16(bytes, eocdOffset + 10),
              let cdOffset = u32(bytes, eocdOffset + 16),
              total != 0xFFFF, cdOffset != 0xFFFFFFFF else {
            return nil
        }
        var result: [Entry] = []
        var offset = cdOffset
        for _ in 0..<total {
            guard u32(bytes, offset) == 0x02014B50,
                  let method = u16(bytes, offset + 10),
                  let compSize = u32(bytes, offset + 20),
                  let uncompSize = u32(bytes, offset + 24),
                  let nameLen = u16(bytes, offset + 28),
                  let extraLen = u16(bytes, offset + 30),
                  let commentLen = u16(bytes, offset + 32),
                  let localOffset = u32(bytes, offset + 42),
                  compSize != 0xFFFFFFFF, uncompSize != 0xFFFFFFFF,
                  localOffset != 0xFFFFFFFF,
                  offset + 46 + nameLen <= bytes.count else {
                return nil
            }
            let nameBytes = Array(bytes[(offset + 46)..<(offset + 46 + nameLen)])
            let name = String(decoding: nameBytes, as: UTF8.self)
            result.append(Entry(
                name: name,
                method: UInt16(method),
                compressedSize: compSize,
                uncompressedSize: uncompSize,
                localHeaderOffset: localOffset
            ))
            offset += 46 + nameLen + extraLen + commentLen
        }
        return result
    }

    static func extract(_ entry: Entry, from data: Data) -> Data? {
        let bytes = [UInt8](data)
        let offset = entry.localHeaderOffset
        guard u32(bytes, offset) == 0x04034B50,
              let nameLen = u16(bytes, offset + 26),
              let extraLen = u16(bytes, offset + 28) else {
            return nil
        }
        let dataStart = offset + 30 + nameLen + extraLen
        let dataEnd = dataStart + entry.compressedSize
        guard dataStart >= 0, dataEnd <= bytes.count, entry.compressedSize >= 0 else {
            return nil
        }
        let compressed = Array(bytes[dataStart..<dataEnd])
        switch entry.method {
        case 0:
            return Data(compressed)
        case 8:
            guard entry.uncompressedSize > 0 else { return Data() }
            var output = [UInt8](repeating: 0, count: entry.uncompressedSize)
            let written = output.withUnsafeMutableBufferPointer { dst -> Int in
                compressed.withUnsafeBufferPointer { src -> Int in
                    guard let dstBase = dst.baseAddress, let srcBase = src.baseAddress else {
                        return 0
                    }
                    return compression_decode_buffer(
                        dstBase, entry.uncompressedSize,
                        srcBase, entry.compressedSize,
                        nil, COMPRESSION_ZLIB
                    )
                }
            }
            guard written == entry.uncompressedSize else { return nil }
            return Data(output)
        default:
            return nil
        }
    }
}

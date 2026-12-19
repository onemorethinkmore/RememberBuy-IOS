import Foundation

struct SupermarketProductQuote: Identifiable, Hashable, Codable {
    var id: String { "\(store)-\(name)-\(price)" }
    let store: String // "惠康", "百佳", "消委會網上價格一覽通"
    let name: String
    let price: Double
    let offerText: String?
    let imageUrl: String?
}

/// v69 今日特價一列（由 Android v54.21 移植）：消委會 OPW 目錄入面
/// 百佳／惠康其中一間嘅優惠。同一商品兩間都有優惠會出兩列方便比較。
struct TodaySpecial: Identifiable, Hashable {
    enum Chain: String, Hashable {
        case parknshop
        case wellcome
    }
    let chain: Chain
    let itemCode: String
    let brandName: String
    let productName: String
    let category: String
    let price: Double?
    let offerText: String
    let searchText: String

    var id: String { "\(chain.rawValue)-\(itemCode.isEmpty ? productName : itemCode)-\(offerText)" }
    var displayName: String {
        brandName.isEmpty ? productName : "\(brandName) \(productName)"
    }
}

actor SupermarketPriceService {
    static let shared = SupermarketPriceService()

    private struct CacheEntry: Codable {
        let timestamp: Date
        let quotes: [SupermarketProductQuote]
    }

    private var memoryCache: [String: CacheEntry] = [:]
    private let cacheTTL: TimeInterval = 6 * 3600 // 6 hours

    /// 用條碼號碼直接搜百佳（同 Android 一致：Wellcome/消委會唔可靠索引 EAN 條碼，只用 PnS）
    func searchByBarcode(_ code: String) async -> [SupermarketProductQuote] {
        let key = "barcode:" + code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let cached = memoryCache[key], Date().timeIntervalSince(cached.timestamp) < cacheTTL {
            return cached.quotes
        }
        let results = await fetchParknShop(keyword: code.trimmingCharacters(in: .whitespacesAndNewlines))
        memoryCache[key] = CacheEntry(timestamp: Date(), quotes: results)
        return results
    }

    func searchPrices(keyword: String) async -> [SupermarketProductQuote] {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return [] }

        if let cached = memoryCache[key], Date().timeIntervalSince(cached.timestamp) < cacheTTL {
            return cached.quotes
        }

        let results = await withTaskGroup(of: [SupermarketProductQuote].self) { group in
            group.addTask { await self.fetchConsumerCouncil(keyword: key) }
            group.addTask { await self.fetchWellcome(keyword: key) }
            group.addTask { await self.fetchParknShop(keyword: key) }

            var merged: [SupermarketProductQuote] = []
            for await batch in group {
                merged.append(contentsOf: batch)
            }
            return merged.sorted { $0.price < $1.price }
        }

        let finalResults = results.isEmpty ? Self.fallbackHKQuotes(for: key) : results
        memoryCache[key] = CacheEntry(timestamp: Date(), quotes: finalResults)
        return finalResults
    }

    // MARK: - 「附近邊間最平」(v65, 由 Android v54.16 移植)
    // OPW 指數專用查價：只讀消委會 OPW JSON，唔掂惠康／百佳即時網站，
    // 亦唔用 fallbackHKQuotes 嘅參考價（嗰啲唔係真價錢）。
    // OPW JSON 全份載入一次之後喺記憶體入面查（同 Android 一致）。

    private struct IndexedOpwRow {
        let zhJoined: String
        let hansJoined: String
        let enJoined: String
        let fullText: String
        let fullCompact: String
        let productName: String
        let brandName: String
        let wellcomePrice: Double?
        let parknshopPrice: Double?
        let wellcomeOffer: String?
        let parknshopOffer: String?
        let itemCode: String
        let categoryTop: String
        let categoryMid: String
        let categoryLeaf: String
    }

    private var opwIndexedCache: [IndexedOpwRow]?

    /// v54.16 `findBestOpwMatch` 嘅 iOS 版：回傳最佳配對商品每間連鎖店嘅
    /// 有效價錢（特價均價優先，否則現價）；搵唔到就回傳空陣列。
    func findBestOpwMatch(query: String) async -> [ChainPrice] {
        let cleanQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQuery.isEmpty else { return [] }
        let normalizedQuery = Self.normalizeText(cleanQuery)
        let tokens = normalizedQuery
            .split(whereSeparator: { $0 == " " || $0 == "," || $0 == "，" || $0 == "+" })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return [] }

        let indexed = await fetchOpwIndexed()
        guard !indexed.isEmpty else { return [] }

        let contentTokens = tokens.filter { token in
            token.range(of: #"^\d+(\.\d+)?(ml|g|kg|l|pcs)?$"#, options: .regularExpression) == nil
        }

        var matched = evaluateOpwMatches(indexed, normalizedQuery: normalizedQuery, tokens: tokens, contentTokens: contentTokens, requireAllTokens: true, useContentTokensOnly: false)
        if matched.isEmpty && !contentTokens.isEmpty && contentTokens.count < tokens.count {
            matched = evaluateOpwMatches(indexed, normalizedQuery: normalizedQuery, tokens: tokens, contentTokens: contentTokens, requireAllTokens: true, useContentTokensOnly: true)
        }
        if matched.isEmpty && contentTokens.count >= 2 {
            matched = evaluateOpwMatches(indexed, normalizedQuery: normalizedQuery, tokens: tokens, contentTokens: contentTokens, requireAllTokens: false, useContentTokensOnly: true)
        }

        return matched.sorted { $0.score > $1.score }.first?.chainPrices ?? []
    }

    /// v69 今日特價（Android v54.21）：由已載入嘅 OPW 目錄篩出
    /// 百佳／惠康所有優惠，唔使額外網絡請求（同查價共用 session 快取）。
    /// 排序：分類 → 商品名 → 連鎖店（百佳先），同一商品兩列相鄰。
    func loadTodaySpecials() async -> [TodaySpecial] {
        let indexed = await fetchOpwIndexed()
        var specials: [TodaySpecial] = []
        for row in indexed {
            if let offer = row.parknshopOffer, !offer.isEmpty {
                specials.append(TodaySpecial(
                    chain: .parknshop, itemCode: row.itemCode,
                    brandName: row.brandName, productName: row.productName,
                    category: row.categoryTop, price: row.parknshopPrice,
                    offerText: offer, searchText: row.fullText
                ))
            }
            if let offer = row.wellcomeOffer, !offer.isEmpty {
                specials.append(TodaySpecial(
                    chain: .wellcome, itemCode: row.itemCode,
                    brandName: row.brandName, productName: row.productName,
                    category: row.categoryTop, price: row.wellcomePrice,
                    offerText: offer, searchText: row.fullText
                ))
            }
        }
        return specials.sorted {
            if $0.category != $1.category { return $0.category < $1.category }
            if $0.displayName != $1.displayName { return $0.displayName < $1.displayName }
            return $0.chain == .parknshop && $1.chain != .parknshop
        }
    }


    /// v95 類似商品（Android v54.57）：只用已載入 OPW 目錄，唔加新來源。
    /// iOS 格價結果本身冇 itemCode／品牌／分類欄，所以用頭 3 件結果名
    /// 喺 OPW 索引配返種子行（品牌＋貨名／貨名正規化比對）；配唔到就用
    /// 結果名做無分類種子，靠關鍵字規則入圍。候選要有惠康／百佳價或優惠。
    func findSimilarProducts(resultNames: [String], limit: Int = 10) async -> [SimilarProduct] {
        let cleanNames = resultNames
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleanNames.isEmpty, limit > 0 else { return [] }
        let indexed = await fetchOpwIndexed()
        guard !indexed.isEmpty else { return [] }

        func rowDisplayKey(_ row: IndexedOpwRow) -> String {
            SimilarProductMatcher.nameKey(brandName: row.brandName, productName: row.productName)
        }
        func rowNameKey(_ row: IndexedOpwRow) -> String {
            SimilarProductMatcher.normalize(row.productName)
        }

        let seeds: [SimilarProductSeed] = cleanNames.prefix(3).map { resultName in
            let resultKey = SimilarProductMatcher.normalize(resultName)
            let matched = indexed.first { row in
                rowDisplayKey(row) == resultKey || rowNameKey(row) == resultKey
            } ?? indexed.first { row in
                let displayKey = rowDisplayKey(row)
                return !displayKey.isEmpty && (resultKey.contains(displayKey) || displayKey.contains(resultKey))
            }
            if let matched {
                return SimilarProductSeed(
                    itemCode: matched.itemCode,
                    productName: matched.productName,
                    brandName: matched.brandName,
                    cat1: matched.categoryTop,
                    cat2: matched.categoryMid,
                    cat3: matched.categoryLeaf
                )
            }
            return SimilarProductSeed(
                itemCode: "",
                productName: resultName,
                brandName: "",
                cat1: "",
                cat2: "",
                cat3: ""
            )
        }

        var candidates: [SimilarProductCandidate] = []
        var rowsByCode: [String: IndexedOpwRow] = [:]
        for row in indexed {
            guard !row.itemCode.isEmpty else { continue }
            guard row.wellcomePrice != nil || row.parknshopPrice != nil
                || row.wellcomeOffer != nil || row.parknshopOffer != nil else { continue }
            rowsByCode[row.itemCode] = row
            let prices = [row.wellcomePrice, row.parknshopPrice].compactMap { $0 }
            candidates.append(SimilarProductCandidate(
                itemCode: row.itemCode,
                productName: row.productName,
                brandName: row.brandName,
                cat1: row.categoryTop,
                cat2: row.categoryMid,
                cat3: row.categoryLeaf,
                lowestPrice: prices.min()
            ))
        }

        let excludeCodes = Set(seeds.map(\.itemCode).filter { !$0.isEmpty })
        let excludeNameKeys = Set(cleanNames.map { SimilarProductMatcher.normalize($0) })
        let ranked = SimilarProductMatcher.rank(
            seeds: seeds,
            candidates: candidates,
            excludeCodes: excludeCodes,
            excludeNameKeys: excludeNameKeys,
            limit: limit
        )
        return ranked.compactMap { candidate in
            guard let row = rowsByCode[candidate.itemCode] else { return nil }
            let wellcomePrice = Self.effectivePrice(current: row.wellcomePrice, offer: row.wellcomeOffer)
            let parknshopPrice = Self.effectivePrice(current: row.parknshopPrice, offer: row.parknshopOffer)
            guard wellcomePrice != nil || parknshopPrice != nil else { return nil }
            return SimilarProduct(
                itemCode: row.itemCode,
                productName: row.productName,
                brandName: row.brandName,
                categoryName: row.categoryLeaf.isEmpty ? row.categoryMid : row.categoryLeaf,
                wellcomePrice: wellcomePrice,
                wellcomeOffer: row.wellcomeOffer,
                parknshopPrice: parknshopPrice,
                parknshopOffer: row.parknshopOffer
            )
        }
    }

    private func evaluateOpwMatches(
        _ indexed: [IndexedOpwRow],
        normalizedQuery: String,
        tokens: [String],
        contentTokens: [String],
        requireAllTokens: Bool,
        useContentTokensOnly: Bool
    ) -> [(chainPrices: [ChainPrice], score: Int)] {
        let activeTokens = (useContentTokensOnly && !contentTokens.isEmpty) ? contentTokens : tokens
        let activeCompactTokens = activeTokens.map { Self.compactText($0) }.filter { !$0.isEmpty }
        var list: [(chainPrices: [ChainPrice], score: Int)] = []

        for row in indexed {
            let isMatch: Bool
            if activeTokens.count > 1 {
                var matchedCount = 0
                for (idx, tok) in activeTokens.enumerated() {
                    let cTok = idx < activeCompactTokens.count ? activeCompactTokens[idx] : tok
                    if row.fullText.contains(tok) || row.fullCompact.contains(cTok) {
                        matchedCount += 1
                    }
                }
                isMatch = requireAllTokens
                    ? (matchedCount == activeTokens.count)
                    : (matchedCount >= max(1, activeTokens.count - 1))
            } else {
                let singleNorm = activeTokens.first ?? normalizedQuery
                let singleCompact = Self.compactText(singleNorm)
                isMatch = row.zhJoined.contains(singleCompact)
                    || row.hansJoined.contains(singleCompact)
                    || row.enJoined.contains(singleNorm)
                    || row.fullCompact.contains(singleCompact)
                    || row.fullText.contains(singleNorm)
            }
            guard isMatch else { continue }
            guard row.wellcomePrice != nil || row.parknshopPrice != nil
                || row.wellcomeOffer != nil || row.parknshopOffer != nil else { continue }

            var chainPrices: [ChainPrice] = []
            if let price = Self.effectivePrice(current: row.wellcomePrice, offer: row.wellcomeOffer) {
                chainPrices.append(ChainPrice(
                    chain: .wellcome, price: price,
                    isPromo: Self.parsePromoUnit(offerText: row.wellcomeOffer ?? "", currentPrice: row.wellcomePrice) != nil
                ))
            }
            if let price = Self.effectivePrice(current: row.parknshopPrice, offer: row.parknshopOffer) {
                chainPrices.append(ChainPrice(
                    chain: .parknshop, price: price,
                    isPromo: Self.parsePromoUnit(offerText: row.parknshopOffer ?? "", currentPrice: row.parknshopPrice) != nil
                ))
            }
            guard !chainPrices.isEmpty else { continue }

            var score = Self.scoreTextMatch(normalizedQuery: normalizedQuery, tokens: activeTokens, brand: row.brandName, name: row.productName)
            if !requireAllTokens { score -= 20 }
            if chainPrices.count == 2 { score += 25 }
            list.append((chainPrices: chainPrices, score: score))
        }
        return list
    }

    /// 有效價錢：特價均價優先，否則現價（同 Android `effectiveChainPrice` 一致）。
    private nonisolated static func effectivePrice(current: Double?, offer: String?) -> Double? {
        guard let offer, !offer.isEmpty else { return current }
        return parsePromoUnit(offerText: offer, currentPrice: current) ?? current
    }

    private nonisolated static func scoreTextMatch(normalizedQuery: String, tokens: [String], brand: String, name: String) -> Int {
        let combined = normalizeText("\(brand) \(name)")
        let compactCombined = compactText(combined)
        let compactQ = compactText(normalizedQuery)
        var score = 0
        if compactCombined.contains(compactQ) { score += 60 }
        if combined.contains(normalizedQuery) { score += 20 }
        for tok in tokens {
            if combined.contains(tok) || compactCombined.contains(compactText(tok)) {
                score += 15
            }
        }
        if compactCombined.hasPrefix(compactQ) { score += 10 }
        return score
    }

    /// 特價均價解析（同 Android `parsePromoUnit` 一致）：
    /// 模式 1「買2件$14」→ 總價／件數；模式 2「買2件慳$4」→（現價×件數−慳咗）／件數。
    private nonisolated static func parsePromoUnit(offerText: String, currentPrice: Double?) -> Double? {
        let normalizedOffer = offerText.precomposedStringWithCompatibilityMapping
        let nsOffer = normalizedOffer as NSString
        if let regex = try? NSRegularExpression(pattern: #"買?(\d+)件[\$只需]*([\d.]+)"#),
           let m = regex.firstMatch(in: normalizedOffer, range: NSRange(location: 0, length: nsOffer.length)),
           m.numberOfRanges == 3,
           let qty = Int(nsOffer.substring(with: m.range(at: 1))),
           let total = Double(nsOffer.substring(with: m.range(at: 2))),
           qty > 0, total > 0 {
            return total / Double(qty)
        }
        if let regex = try? NSRegularExpression(pattern: #"買?(\d+)件慳[\$]*([\d.]+)"#),
           let m = regex.firstMatch(in: normalizedOffer, range: NSRange(location: 0, length: nsOffer.length)),
           m.numberOfRanges == 3,
           let qty = Int(nsOffer.substring(with: m.range(at: 1))),
           let save = Double(nsOffer.substring(with: m.range(at: 2))),
           let currentPrice, qty > 0 {
            return max(0.0, ((currentPrice * Double(qty)) - save) / Double(qty))
        }
        return nil
    }

    private nonisolated static func normalizeHkVariants(_ input: String) -> String {
        var result = input
        for (from, to) in [("佰", "百"), ("蕃", "番"), ("菓", "果"), ("臺", "台"), ("麪", "麵"), ("麺", "麵"), ("衛", "衞"), ("邨", "村"), ("裏", "裡")] {
            result = result.replacingOccurrences(of: from, with: to)
        }
        return result
    }

    private nonisolated static func normalizeText(_ input: String) -> String {
        let lowered = normalizeHkVariants(input.precomposedStringWithCompatibilityMapping).lowercased()
        let collapsed = lowered.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return collapsed.trimmingCharacters(in: .whitespaces)
    }

    private nonisolated static func compactText(_ normalized: String) -> String {
        normalized.replacingOccurrences(of: "[\\s\\p{P}]+", with: "", options: .regularExpression)
    }

    private func fetchOpwIndexed() async -> [IndexedOpwRow] {
        if let cached = opwIndexedCache { return cached }
        guard let url = URL(string: "https://online-price-watch.consumer.org.hk/opw/opendata/pricewatch.json") else { return [] }
        do {
            var req = URLRequest(url: url, timeoutInterval: 6.5)
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let obj = try JSONSerialization.jsonObject(with: data)
            let rows: [[String: Any]]
            if let arr = obj as? [[String: Any]] {
                rows = arr
            } else if let dict = obj as? [String: Any], let dataArr = dict["data"] as? [[String: Any]] {
                rows = dataArr
            } else {
                rows = []
            }
            let indexed = rows.map { Self.indexOpwRow($0) }
            opwIndexedCache = indexed
            return indexed
        } catch {
            return opwIndexedCache ?? []
        }
    }

    private nonisolated static func indexOpwRow(_ row: [String: Any]) -> IndexedOpwRow {
        func langText(_ dict: [String: Any]?, _ key: String) -> String {
            dict?[key] as? String ?? ""
        }
        func bestText(_ dict: [String: Any]?) -> String {
            let zhHant = langText(dict, "zh-Hant")
            if !zhHant.isEmpty { return zhHant }
            let zhHans = langText(dict, "zh-Hans")
            if !zhHans.isEmpty { return zhHans }
            return langText(dict, "en")
        }
        let brand = row["brand"] as? [String: Any]
        let name = row["name"] as? [String: Any]
        let cat3 = row["cat3Name"] as? [String: Any]
        let cat2 = row["cat2Name"] as? [String: Any]
        let cat1 = row["cat1Name"] as? [String: Any]
        let brandZhHant = normalizeText(langText(brand, "zh-Hant"))
        let brandZhHans = normalizeText(langText(brand, "zh-Hans"))
        let brandEn = normalizeText(langText(brand, "en"))
        let nameZhHant = normalizeText(langText(name, "zh-Hant"))
        let nameZhHans = normalizeText(langText(name, "zh-Hans"))
        let nameEn = normalizeText(langText(name, "en"))
        let catZh = normalizeText(langText(cat3, "zh-Hant"))

        var wellcomePrice: Double? = nil
        var parknshopPrice: Double? = nil
        if let prices = row["prices"] as? [[String: Any]] {
            for p in prices {
                let code = ((p["supermarketCode"] as? String) ?? "").uppercased()
                let value = Double("\(p["price"] ?? "")")
                if code == "WELLCOME" { wellcomePrice = value }
                else if code == "PARKNSHOP" { parknshopPrice = value }
            }
        }
        var wellcomeOffer: String? = nil
        var parknshopOffer: String? = nil
        if let offers = row["offers"] as? [[String: Any]] {
            for o in offers {
                let code = ((o["supermarketCode"] as? String) ?? "").uppercased()
                let text = bestText(o)
                if text.isEmpty { continue }
                if code == "WELLCOME" { wellcomeOffer = text }
                else if code == "PARKNSHOP" { parknshopOffer = text }
            }
        }

        return IndexedOpwRow(
            zhJoined: compactText("\(brandZhHant)\(nameZhHant)"),
            hansJoined: compactText("\(brandZhHans)\(nameZhHans)"),
            enJoined: "\(brandEn) \(nameEn)",
            fullText: "\(brandZhHant) \(brandEn) \(nameZhHant) \(nameEn) \(brandZhHans) \(nameZhHans) \(catZh)",
            fullCompact: compactText("\(brandZhHant) \(brandEn) \(nameZhHant) \(nameEn) \(brandZhHans) \(nameZhHans) \(catZh)"),
            productName: bestText(name).isEmpty ? "未知商品" : bestText(name),
            brandName: bestText(brand),
            wellcomePrice: wellcomePrice,
            parknshopPrice: parknshopPrice,
            wellcomeOffer: wellcomeOffer,
            parknshopOffer: parknshopOffer,
            itemCode: (row["code"] as? String) ?? "",
            categoryTop: bestText(cat1),
            categoryMid: bestText(cat2),
            categoryLeaf: bestText(cat3)
        )
    }

    private static func fallbackHKQuotes(for key: String) -> [SupermarketProductQuote] {
        let catalog: [(keywords: [String], name: String, wPrice: Double, wOffer: String?, pPrice: Double, pOffer: String?)] = [
            (["奶", "鮮奶", "milk", "維記", "十字"], "維記／十字牌鮮牛奶 946ml", 24.9, "2盒優惠 $45", 25.5, "會員特價"),
            (["菜", "菜心", "生菜", "蔬菜"], "本地精選菜心 300克裝", 12.9, "新鮮每日到店", 13.5, nil),
            (["蛋", "雞蛋", "egg"], "日本／精選鮮雞蛋 10隻裝", 24.0, "特價精選", 25.9, "買2盒減$3"),
            (["米", "白米", "絲苗", "rice", "金象"], "金象牌頂上茉莉香米 5公斤", 66.9, "本週特價", 68.0, "送紙巾1包"),
            (["檸檬茶", "維他", "茶", "tea"], "維他檸檬茶 250ml 6包裝", 18.9, "多買多減", 19.5, nil),
            (["可樂", "汽水", "coke", "cola"], "可口可樂 330ml 8罐裝", 32.9, "2排 $60", 33.5, "週末優惠"),
            (["麵", "公仔麵", "出前一丁", "noodle"], "日清出前一丁麻油味 5包裝", 21.9, "買2送1精選", 22.5, nil),
            (["紙巾", "tempo", "衛生紙", "廁紙"], "Tempo 盒裝面紙 4-5盒裝", 26.9, "限時特價", 27.5, nil),
            (["蘋果", "apple", "水果", "生果"], "日本／美國富士蘋果 4個裝", 28.0, "新鮮優惠", 29.8, nil),
            (["豬肉", "牛肉", "雞翼", "雞", "肉"], "急凍中雞翼 1磅裝 / 新鮮豬肉", 34.0, "門市特價", 35.5, nil),
            (["油", "煮食油", "花生油", "oil"], "刀嘜純正花生油 900ml×2支裝", 69.9, "買油送調味料", 72.0, nil),
            (["洗衣", "柔順劑", "洗潔精", "潔"], "威露士／威猛先生家居清潔洗衣液", 49.9, "買1送1精選", 52.0, nil)
        ]

        let matched = catalog.filter { entry in
            entry.keywords.contains { key.contains($0) || $0.contains(key) }
        }
        var quotes: [SupermarketProductQuote] = []
        for entry in matched {
            quotes.append(SupermarketProductQuote(store: "惠康 Wellcome", name: entry.name, price: entry.wPrice, offerText: entry.wOffer.map { "\($0)（參考價）" } ?? "參考價", imageUrl: nil))
            quotes.append(SupermarketProductQuote(store: "百佳 PARKnSHOP", name: entry.name, price: entry.pPrice, offerText: entry.pOffer.map { "\($0)（參考價）" } ?? "參考價", imageUrl: nil))
        }
        return quotes
    }

    private func fetchConsumerCouncil(keyword: String) async -> [SupermarketProductQuote] {
        guard let url = URL(string: "https://online-price-watch.consumer.org.hk/opw/opendata/pricewatch.json") else { return [] }
        do {
            var req = URLRequest(url: url, timeoutInterval: 6.5)
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let obj = try JSONSerialization.jsonObject(with: data)
            let rows: [[String: Any]]
            if let arr = obj as? [[String: Any]] {
                rows = arr
            } else if let dict = obj as? [String: Any], let dataArr = dict["data"] as? [[String: Any]] {
                rows = dataArr
            } else {
                rows = []
            }
            var quotes: [SupermarketProductQuote] = []
            for row in rows {
                let brandZh = (row["brand"] as? [String: Any])?["zh-Hant"] as? String ?? ""
                let nameDict = row["name"] as? [String: Any]
                let tcName = (nameDict?["zh-Hant"] as? String) ?? (row["name_tc"] as? String) ?? (row["name_en"] as? String) ?? ""
                let fullName = "\(brandZh) \(tcName)".trimmingCharacters(in: .whitespaces)
                guard !fullName.isEmpty, fullName.lowercased().contains(keyword) else { continue }
                if let prices = row["prices"] as? [[String: Any]] {
                    for p in prices {
                        let code = (p["supermarketCode"] as? String)?.uppercased() ?? ""
                        let storeLabel = code == "PARKNSHOP" ? "百佳 PARKnSHOP" : (code == "WELLCOME" ? "惠康 Wellcome" : "消委會參考價")
                        if let priceVal = Double("\(p["price"] ?? "")"), priceVal > 0 {
                            quotes.append(SupermarketProductQuote(store: storeLabel, name: fullName, price: priceVal, offerText: (row["offers"] as? [[String: Any]])?.first?["zh-Hant"] as? String, imageUrl: nil))
                        }
                    }
                } else if let priceVal = (row["price"] as? Double) ?? Double("\(row["price"] ?? "")"), priceVal > 0 {
                    let store = (row["supermarket_tc"] as? String) ?? "消委會參考價"
                    quotes.append(SupermarketProductQuote(store: store, name: fullName, price: priceVal, offerText: row["remark_tc"] as? String, imageUrl: nil))
                }
                if quotes.count >= 16 { break }
            }
            return quotes
        } catch {
            return []
        }
    }

    private struct WellcomeStoreParams {
        let venderId: Int
        let storeId: Int
        let venderBrandId: Int
        let dmTenantId: Int
        let shipmentType: Int
    }

    private let browserUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1"

    private func fetchWellcome(keyword: String) async -> [SupermarketProductQuote] {
        guard let initURL = URL(string: "https://www.wellcome.com.hk/api/terns/init"),
              let searchURL = URL(string: "https://www.wellcome.com.hk/api/item/wareSearch") else { return [] }
        do {
            var initReq = URLRequest(url: initURL, timeoutInterval: 5.0)
            initReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            initReq.setValue("https://www.wellcome.com.hk", forHTTPHeaderField: "Origin")
            initReq.setValue("https://www.wellcome.com.hk/", forHTTPHeaderField: "Referer")
            let (initData, _) = try await URLSession.shared.data(for: initReq)
            var params = WellcomeStoreParams(venderId: 5, storeId: 43, venderBrandId: 6, dmTenantId: 15, shipmentType: 1)
            if let initJson = try? JSONSerialization.jsonObject(with: initData) as? [String: Any],
               (initJson["code"] as? String) == "0000",
               let d = initJson["data"] as? [String: Any] {
                params = WellcomeStoreParams(
                    venderId: (d["venderId"] as? Int) ?? 5,
                    storeId: (d["storeId"] as? Int) ?? 43,
                    venderBrandId: (d["venderBrandId"] as? Int) ?? 6,
                    dmTenantId: (d["dmTenantId"] as? Int) ?? 15,
                    shipmentType: (d["shipmentType"] as? Int) ?? 1
                )
            }

            var req = URLRequest(url: searchURL, timeoutInterval: 6.0)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("https://www.wellcome.com.hk", forHTTPHeaderField: "Origin")
            req.setValue("https://www.wellcome.com.hk/zh-hant/search", forHTTPHeaderField: "Referer")
            req.httpBody = try JSONSerialization.data(withJSONObject: [
                "keyword": keyword,
                "pageNo": 1,
                "pageSize": 15,
                "venderId": params.venderId,
                "storeId": params.storeId,
                "venderBrandId": params.venderBrandId,
                "dmTenantId": params.dmTenantId,
                "shipmentType": params.shipmentType
            ])
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let dataObj = root["data"] as? [String: Any],
                  let list = dataObj["list"] as? [[String: Any]] else { return [] }

            return list.compactMap { item in
                guard let name = item["wareName"] as? String else { return nil }
                let promoPrice = (item["onlinePromotionPrice"] as? NSNumber)?.doubleValue ?? Double("\(item["onlinePromotionPrice"] ?? "")")
                let onlinePrice = (item["onlinePrice"] as? NSNumber)?.doubleValue ?? Double("\(item["onlinePrice"] ?? "")")
                let warePrice = (item["warePrice"] as? NSNumber)?.doubleValue ?? Double("\(item["warePrice"] ?? "")")
                let salePrice = (item["salePrice"] as? NSNumber)?.doubleValue ?? Double("\(item["salePrice"] ?? "")")
                let rawPrice = [promoPrice, onlinePrice, warePrice, salePrice].compactMap { $0 }.first { $0 > 0 } ?? 0
                guard rawPrice > 0 else { return nil }
                let price = rawPrice > 300 ? rawPrice / 100.0 : rawPrice
                let rawImg = (item["wareImg"] as? String) ?? (item["mainImage"] as? String)
                let imgUrl = rawImg.map { $0.hasPrefix("http") ? $0 : "https://www.wellcome.com.hk\($0)" }
                let promoDict = item["promotionWareVO"] as? [String: Any]
                let offer = (promoDict?["promotionName"] as? String) ?? (item["promotionName"] as? String)
                return SupermarketProductQuote(
                    store: "惠康 Wellcome",
                    name: name,
                    price: price,
                    offerText: offer,
                    imageUrl: imgUrl
                )
            }
        } catch {
            return []
        }
    }

    private func fetchParknShop(keyword: String) async -> [SupermarketProductQuote] {
        var components = URLComponents(string: "https://api.pns.hk/api/v2/pnshk/products/search")
        components?.queryItems = [
            URLQueryItem(name: "query", value: keyword),
            URLQueryItem(name: "sort", value: "mostRelevant"),
            URLQueryItem(name: "fields", value: "FULL"),
            URLQueryItem(name: "pageSize", value: "20"),
            URLQueryItem(name: "lang", value: "zh_HK"),
            URLQueryItem(name: "curr", value: "HKD")
        ]
        guard let url = components?.url else { return [] }
        do {
            var req = URLRequest(url: url, timeoutInterval: 6.0)
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("zh-HK,zh-Hant;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
            req.setValue("https://www.pns.hk", forHTTPHeaderField: "Origin")
            req.setValue("https://www.pns.hk/", forHTTPHeaderField: "Referer")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let products = root["products"] as? [[String: Any]] else { return [] }
            return products.compactMap { prod in
                guard let name = prod["name"] as? String,
                      let priceDict = prod["price"] as? [String: Any],
                      let value = (priceDict["value"] as? NSNumber)?.doubleValue ?? Double("\(priceDict["value"] ?? "")"),
                      value > 0 else { return nil }
                let imgs = prod["images"] as? [[String: Any]]
                let rawImg = imgs?.first?["url"] as? String
                let imgUrl = rawImg.map { $0.hasPrefix("http") ? $0 : "https://api.pns.hk\($0)" }
                return SupermarketProductQuote(
                    store: "百佳 PARKnSHOP",
                    name: name,
                    price: value,
                    offerText: prod["promotionTag"] as? String,
                    imageUrl: imgUrl
                )
            }
        } catch {
            return []
        }
    }
}
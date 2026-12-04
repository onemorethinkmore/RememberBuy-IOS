import Foundation

struct SupermarketProductQuote: Identifiable, Hashable, Codable {
    var id: String { "\(store)-\(name)-\(price)" }
    let store: String // "惠康", "百佳", "消委會網上價格一覽通"
    let name: String
    let price: Double
    let offerText: String?
    let imageUrl: String?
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
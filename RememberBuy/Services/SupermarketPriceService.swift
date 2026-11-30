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

        memoryCache[key] = CacheEntry(timestamp: Date(), quotes: results)
        return results
    }

    private func fetchConsumerCouncil(keyword: String) async -> [SupermarketProductQuote] {
        guard let url = URL(string: "https://online-price-watch.consumer.org.hk/opw/opendata/pricewatch.json") else { return [] }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            return json.compactMap { row -> SupermarketProductQuote? in
                let name = (row["name_tc"] as? String) ?? (row["name_en"] as? String) ?? ""
                guard name.lowercased().contains(keyword) else { return nil }
                let priceVal = (row["price"] as? Double) ?? Double(row["price"] as? String ?? "") ?? 0
                guard priceVal > 0 else { return nil }
                let store = (row["supermarket_tc"] as? String) ?? "消委會參考價"
                return SupermarketProductQuote(store: store, name: name, price: priceVal, offerText: row["remark_tc"] as? String, imageUrl: nil)
            }.prefix(12).map { $0 }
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
            var initReq = URLRequest(url: initURL)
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

            var req = URLRequest(url: searchURL)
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
                let price = (item["salePrice"] as? Double) ?? (item["marketPrice"] as? Double) ?? 0
                guard price > 0 else { return nil }
                let rawImg = item["mainImage"] as? String
                let imgUrl = rawImg.map { $0.hasPrefix("http") ? $0 : "https://www.wellcome.com.hk\($0)" }
                return SupermarketProductQuote(
                    store: "惠康 Wellcome",
                    name: name,
                    price: price,
                    offerText: item["promotionName"] as? String,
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
            var req = URLRequest(url: url)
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
                      let value = priceDict["value"] as? Double else { return nil }
                return SupermarketProductQuote(
                    store: "百佳 PARKnSHOP",
                    name: name,
                    price: value,
                    offerText: prod["promotionTag"] as? String,
                    imageUrl: nil
                )
            }
        } catch {
            return []
        }
    }
}
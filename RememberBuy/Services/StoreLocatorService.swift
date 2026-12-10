import Foundation
import CoreLocation
import MapKit
import UIKit
import Observation

enum StoreBrand: String, Codable, CaseIterable {
    case parknshop = "百佳"
    case wellcome = "惠康"
    // v73 地圖五間商店（同 Android v54.27 一致；格價／最平／特價仍然只計百佳惠康）
    case bestmart360 = "優品360"
    case store759 = "759阿信屋"
    case jhc = "真好城"
    case dsGroceries = "大生"
    case kaiBo = "佳宝"
    // v84 地圖三間藥房（同 Android v54.41 一致；格價／最平仍然只計百佳惠康）
    case mannning = "萬寧"
    case watsons = "屈臣氏"
    case lungFung = "龍豐"

    /// 地圖標記單字（同 Android 一致）
    var pinGlyph: String {
        switch self {
        case .parknshop: return "百"
        case .wellcome: return "惠"
        case .bestmart360: return "優"
        case .store759: return "7"
        case .jhc: return "真"
        case .dsGroceries: return "大"
        case .kaiBo: return "佳"
        case .mannning: return "萬"
        case .watsons: return "屈"
        case .lungFung: return "龍"
        }
    }

    var pinGlyphEnglish: String {
        switch self {
        case .parknshop: return "P"
        case .wellcome: return "W"
        case .bestmart360: return "B"
        case .store759: return "7"
        case .jhc: return "J"
        case .dsGroceries: return "D"
        case .kaiBo: return "K"
        case .mannning: return "M"
        // 屈臣氏英文 "W" 已經係惠康，所以用「屈」字避免混淆（同 Android 一致）
        case .watsons: return "屈"
        case .lungFung: return "L"
        }
    }
}

struct SupermarketStore: Identifiable, Hashable {
    let id: String
    let brand: StoreBrand
    let name: String
    let district: String
    let address: String
    let coordinate: CLLocationCoordinate2D
    var openingHours: String?
    var phone: String?

    static func == (lhs: SupermarketStore, rhs: SupermarketStore) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// v65：分店表磁碟快取（v74 起 `hk_supermarket_stores_v5.json`，同 Android v54.30 一致）用。
/// 用 extension 加 Codable，等 memberwise init 唔受影響；經緯度分開存（CLLocationCoordinate2D 本身唔係 Codable）。
extension SupermarketStore: Codable {
    enum CodingKeys: String, CodingKey {
        case id, brand, name, district, address, latitude, longitude, openingHours, phone
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        brand = try container.decode(StoreBrand.self, forKey: .brand)
        name = try container.decode(String.self, forKey: .name)
        district = try container.decode(String.self, forKey: .district)
        address = try container.decode(String.self, forKey: .address)
        let latitude = try container.decode(Double.self, forKey: .latitude)
        let longitude = try container.decode(Double.self, forKey: .longitude)
        coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        openingHours = try container.decodeIfPresent(String.self, forKey: .openingHours)
        phone = try container.decodeIfPresent(String.self, forKey: .phone)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(brand, forKey: .brand)
        try container.encode(name, forKey: .name)
        try container.encode(district, forKey: .district)
        try container.encode(address, forKey: .address)
        try container.encode(coordinate.latitude, forKey: .latitude)
        try container.encode(coordinate.longitude, forKey: .longitude)
        try container.encodeIfPresent(openingHours, forKey: .openingHours)
        try container.encodeIfPresent(phone, forKey: .phone)
    }
}

@MainActor
@Observable
final class StoreLocatorService: NSObject, CLLocationManagerDelegate {
    var stores: [SupermarketStore] = []
    var userLocation: CLLocation?
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var locationError: String?
    var isLoading = false
    /// v74：即時數據齊十間先算完整；唔齊下次開地圖再拉（快照補底顯示）
    private var storeDataComplete = false
    var isLocating = false

    private let locationManager = CLLocationManager()

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 20
        self.authorizationStatus = locationManager.authorizationStatus
        self.stores = Self.baselineHKStores
    }

    func requestLocation() {
        let status = locationManager.authorizationStatus
        authorizationStatus = status
        locationError = nil

        guard Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil else {
            isLocating = false
            locationError = "Info.plist 缺少定位權限說明（NSLocationWhenInUseUsageDescription），請重新執行 XcodeGen 產生專案。"
            return
        }

        switch status {
        case .notDetermined:
            isLocating = true
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            isLocating = true
            locationManager.startUpdatingLocation()
            locationManager.requestLocation()
        case .denied, .restricted:
            isLocating = false
            locationError = "定位權限未開啟，請前往「設定 > 隱私權與安全性 > 定位服務」開啟位置權限。"
        @unknown default:
            isLocating = false
        }
    }

    func stopUpdatingLocation() {
        locationManager.stopUpdatingLocation()
        isLocating = false
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.locationError = nil
                self.isLocating = true
                self.locationManager.startUpdatingLocation()
                self.locationManager.requestLocation()
            } else if status == .denied || status == .restricted {
                self.isLocating = false
                self.locationError = "定位權限未開啟，目前顯示預設分店排序。"
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last(where: { $0.horizontalAccuracy >= 0 }) ?? locations.last else { return }
        Task { @MainActor in
            self.userLocation = latest
            self.locationError = nil
            self.isLocating = false
            if latest.horizontalAccuracy <= 100 {
                self.locationManager.stopUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let clError = error as? CLError
        let code = clError?.code
        let message = error.localizedDescription
        Task { @MainActor in
            // kCLErrorLocationUnknown 表示 GPS／Wi-Fi 仍在搜尋訊號，交由 startUpdatingLocation 繼續等待即可
            if code == .locationUnknown {
                return
            }
            self.isLocating = false
            if code == .denied {
                self.locationError = "定位權限被拒絕，請前往「設定 > 記住買 > 位置」開啟定位。"
            } else {
                self.locationError = "無法取得目前位置：\(message)"
            }
        }
    }

    func distanceMeters(to store: SupermarketStore) -> CLLocationDistance? {
        guard let userLocation else { return nil }
        return userLocation.distance(from: CLLocation(latitude: store.coordinate.latitude, longitude: store.coordinate.longitude))
    }

    // MARK: - 分店表磁碟快取 (v65; v74 bump v5 棄用俾唔齊數據污染嘅 v4，同 Android v54.30 一致)
    // 只有齊十間嘅完整數據先有 7 日快取；唔齊只留記憶體，下次開地圖再試。
    private static let storeCacheFileName = "hk_supermarket_stores_v5.json"
    private static let storeCacheTTL: TimeInterval = 7 * 24 * 3600

    private nonisolated static func storeCacheURL() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(storeCacheFileName)
    }

    private nonisolated static func readCachedStores(ignoreExpiry: Bool) -> [SupermarketStore]? {
        guard let url = storeCacheURL(),
              let data = try? Data(contentsOf: url) else { return nil }
        if !ignoreExpiry {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let modified = attrs[.modificationDate] as? Date,
                  Date().timeIntervalSince(modified) < storeCacheTTL else { return nil }
        }
        return try? JSONDecoder().decode([SupermarketStore].self, from: data)
    }

    private nonisolated static func writeCachedStores(_ stores: [SupermarketStore]) {
        guard let url = storeCacheURL(),
              let data = try? JSONEncoder().encode(stores) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func loadAllHKBranches(forceRefresh: Bool = false) async {
        if stores.isEmpty {
            self.stores = Self.baselineHKStores
        }
        guard forceRefresh || !storeDataComplete else { return }
        // 另一邊已經喺度載入緊（例如 VM 同地圖對話框同時叫）：唔好重覆拉網絡
        guard !isLoading else { return }

        // 先用 7 日內嘅磁碟快取（唔使每次冷啟動都拉網絡；同 Android 一致）。
        // v74：快取唔齊十間就唔用，照拉網絡（唔好俾唔齊數據鎖死 7 日）。
        if !forceRefresh, let cached = Self.readCachedStores(ignoreExpiry: false),
           Self.isCompleteStoreSet(cached) {
            self.stores = Self.withFallbackTopUp(cached)
            storeDataComplete = true
            return
        }

        isLoading = true
        defer { isLoading = false }

        // v73：官方來源先合併、OSM 最後補充（同 Android 一致），所以按次序等齊再合併
        async let pnsBatch = Self.fetchParknShopStores()
        async let wellcomeBatch = Self.fetchWellcomeGroupStores(isMarketPlace: false)
        async let marketPlaceBatch = Self.fetchWellcomeGroupStores(isMarketPlace: true)
        async let jhcBatch = Self.fetchJhcStores()
        async let bestMartBatch = Self.fetchBestMartStores()
        async let dsBatch = Self.fetchDsGroceriesStores()
        async let overpassBatch = Self.fetchOverpassHKStores()
        // v74：759/佳宝細查詢同主查詢並行（主查詢太大經常超時，細查詢先有機會答到）
        async let overpass759KaiBoBatch = Self.fetchOverpass759KaiBoStores()
        // v84：藥房細查詢同主查詢並行（同 Android v54.41 一致）
        async let overpassPharmacyBatch = Self.fetchOverpassPharmacyStores()
        let batches = await [pnsBatch, wellcomeBatch, marketPlaceBatch, jhcBatch, bestMartBatch, dsBatch, overpassBatch, overpass759KaiBoBatch, overpassPharmacyBatch]

        let loaded: [SupermarketStore] = {
            var combined = Self.baselineHKStores
            for batch in batches {
                for item in batch {
                    if let existingIndex = combined.firstIndex(where: { Self.isSameBranch($0, item) }) {
                        if combined[existingIndex].phone == nil, let phone = item.phone, !phone.isEmpty {
                            combined[existingIndex].phone = phone
                        }
                        if combined[existingIndex].openingHours == nil, let hours = item.openingHours, !hours.isEmpty {
                            combined[existingIndex].openingHours = hours
                        }
                    } else if !combined.contains(where: { $0.id == item.id }) {
                        combined.append(item)
                    }
                }
            }
            return combined
        }()

        // v74 快取誠實：完整程度用補快照之前嘅即時數據判斷；
        // 齊十間先寫 7 日快取，唔齊只留記憶體，下次開地圖再試。
        let isComplete = Self.isCompleteStoreSet(loaded)
        storeDataComplete = isComplete
        if loaded.count > Self.baselineHKStores.count {
            self.stores = Self.withFallbackTopUp(loaded)
            if isComplete {
                Self.writeCachedStores(loaded)
            }
        } else if let stale = Self.readCachedStores(ignoreExpiry: true), !stale.isEmpty {
            // 拉唔到新資料：用過期快取頂住（好過得返 100 間 baseline）
            self.stores = Self.withFallbackTopUp(stale)
        } else {
            self.stores = Self.withFallbackTopUp(loaded)
        }
    }

    /// v74：齊唔齊（每間最少一間分店）。
    /// v84：十間齊唔齊（每間最少一間分店；StoreBrand.allCases 已包括三間藥房）。
    private nonisolated static func isCompleteStoreSet(_ stores: [SupermarketStore]) -> Bool {
        let brands = Set(stores.map(\.brand))
        return StoreBrand.allCases.allSatisfy { brands.contains($0) }
    }

    /// v74：759/佳宝即時數據唔夠（<10 / <5 間）就用打包快照補齊
    /// （即時優先、isSameBranch 去重）；即時數據健康就原樣用。
    /// v84：藥房一樣（萬寧 <20／屈臣氏 <10／龍豐 <5 間就用藥房快照補齊，同 Android v54.41 一致）。
    private nonisolated static func withFallbackTopUp(_ stores: [SupermarketStore]) -> [SupermarketStore] {
        let count759 = stores.filter { $0.brand == .store759 }.count
        let countKaiBo = stores.filter { $0.brand == .kaiBo }.count
        let countMannings = stores.filter { $0.brand == .mannning }.count
        let countWatsons = stores.filter { $0.brand == .watsons }.count
        let countLungFung = stores.filter { $0.brand == .lungFung }.count
        guard count759 < 10 || countKaiBo < 5 || countMannings < 20 || countWatsons < 10 || countLungFung < 5 else { return stores }
        var result = stores
        for snapshot in OsmFallback759KaiBo.stores {
            if snapshot.brand == .store759 && count759 >= 10 { continue }
            if snapshot.brand == .kaiBo && countKaiBo >= 5 { continue }
            if result.contains(where: { isSameBranch($0, snapshot) }) { continue }
            result.append(SupermarketStore(
                id: snapshot.id,
                brand: snapshot.brand,
                name: snapshot.name,
                district: snapshot.district.isEmpty
                    ? inferHKDistrict(lat: snapshot.coordinate.latitude, lng: snapshot.coordinate.longitude)
                    : snapshot.district,
                address: snapshot.address,
                coordinate: snapshot.coordinate,
                openingHours: snapshot.openingHours,
                phone: snapshot.phone
            ))
        }
        // v84 藥房快照（同上面 759/佳宝一樣：即時優先、去重）
        for snapshot in OsmFallbackPharmacy.stores {
            if snapshot.brand == .mannning && countMannings >= 20 { continue }
            if snapshot.brand == .watsons && countWatsons >= 10 { continue }
            if snapshot.brand == .lungFung && countLungFung >= 5 { continue }
            if result.contains(where: { isSameBranch($0, snapshot) }) { continue }
            result.append(SupermarketStore(
                id: snapshot.id,
                brand: snapshot.brand,
                name: snapshot.name,
                district: snapshot.district.isEmpty
                    ? inferHKDistrict(lat: snapshot.coordinate.latitude, lng: snapshot.coordinate.longitude)
                    : snapshot.district,
                address: snapshot.address,
                coordinate: snapshot.coordinate,
                openingHours: snapshot.openingHours,
                phone: snapshot.phone
            ))
        }
        return result
    }

    private nonisolated static func haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let earthRadius = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180.0) * cos(lat2 * .pi / 180.0) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(sqrt(a))
    }

    /// 淨係得品牌名、冇分店名嘅通用名（例如 OSM 淨係寫「惠康」）：同 Android `isGenericStoreName` 一致。
    private nonisolated static func isGenericStoreName(_ name: String) -> Bool {
        let clean = name.lowercased()
            .replacingOccurrences(of: "超級市場", with: "")
            .replacingOccurrences(of: "百佳", with: "")
            .replacingOccurrences(of: "惠康", with: "")
            .replacingOccurrences(of: "parknshop", with: "")
            .replacingOccurrences(of: "wellcome", with: "")
            .replacingOccurrences(of: "market place", with: "")
            .replacingOccurrences(of: "優品360", with: "")
            .replacingOccurrences(of: "best mart 360", with: "")
            .replacingOccurrences(of: "759阿信屋", with: "")
            .replacingOccurrences(of: "759", with: "")
            .replacingOccurrences(of: "真好城", with: "")
            .replacingOccurrences(of: "大生生活超市", with: "")
            .replacingOccurrences(of: "佳宝食品", with: "")
            .replacingOccurrences(of: "佳寶食品", with: "")
            .replacingOccurrences(of: "萬寧", with: "")
            .replacingOccurrences(of: "mannings", with: "")
            .replacingOccurrences(of: "屈臣氏", with: "")
            .replacingOccurrences(of: "watsons", with: "")
            .replacingOccurrences(of: "龍豐", with: "")
            .replacingOccurrences(of: "lung fung", with: "")
            .trimmingCharacters(in: .whitespaces)
        return clean.isEmpty
    }

    /// 兩間分店係咪可能同一間（同 Android v54.12 `sameBranchLikely` 一致）：
    /// 其中一邊係通用名，或者名互相包含，或者其中一邊個名包含對方嘅地區名。
    /// iOS 冇 Android 嘅 subDistrict 欄位，用 district 代替。
    private nonisolated static func sameBranchLikely(_ a: SupermarketStore, _ b: SupermarketStore) -> Bool {
        if isGenericStoreName(a.name) || isGenericStoreName(b.name) { return true }
        if !b.district.isEmpty && a.name.contains(b.district) { return true }
        if !a.district.isEmpty && b.name.contains(a.district) { return true }
        let na = a.name.lowercased()
        let nb = b.name.lowercased()
        return !na.isEmpty && !nb.isEmpty && (na.contains(nb) || nb.contains(na))
    }

    /// v65：同 Android v54.12 嘅去重邏輯一致 — 35 米內都要名相似先合併
    ///（同一商場可以有兩間同品牌分店，例如 TASTE + PARKnSHOP，唔可以齋靠距離合併）；
    /// 90 米內只合併名相似嘅（Android 只限跨來源； iOS 唔記來源，一律用名相似把關）。
    private nonisolated static func isSameBranch(_ a: SupermarketStore, _ b: SupermarketStore) -> Bool {
        if a.id == b.id { return true }
        guard a.brand == b.brand else { return false }
        let dist = haversineMeters(lat1: a.coordinate.latitude, lon1: a.coordinate.longitude, lat2: b.coordinate.latitude, lon2: b.coordinate.longitude)
        if dist <= 35.0 { return sameBranchLikely(a, b) }
        if dist <= 90.0 { return sameBranchLikely(a, b) }
        return false
    }

    private nonisolated static func fetchOverpassHKStores() async -> [SupermarketStore] {
        await fetchOverpassStores(ql: overpassMainQuery)
    }

    /// v74：759/佳宝專用細查詢，同主查詢並行，成功機會高好多。
    private nonisolated static func fetchOverpass759KaiBoStores() async -> [SupermarketStore] {
        await fetchOverpassStores(ql: #"[out:json][timeout:60];(nwr[shop][name~"759|阿信屋|佳宝食品|佳寶食品|Kai Bo",i](22.15,113.82,22.58,114.45);nwr[shop][brand~"759|阿信屋|佳宝食品|佳寶食品|Kai Bo",i](22.15,113.82,22.58,114.45););out center tags;"#)
    }

    /// v84：藥房專用細查詢（同 Android v54.41 `OVERPASS_PHARMACY_QUERY` 一致），同主查詢並行。
    private nonisolated static func fetchOverpassPharmacyStores() async -> [SupermarketStore] {
        await fetchOverpassStores(ql: #"[out:json][timeout:60];(nwr[shop][name~"萬寧|Mannings|屈臣氏|Watsons|龍豐|Lung Fung",i](22.15,113.82,22.58,114.45);nwr[shop][brand~"萬寧|Mannings|屈臣氏|Watsons|龍豐|Lung Fung",i](22.15,113.82,22.58,114.45););out center tags;"#)
    }

    // v73：五間新商店 shop tag 不一（例如真好城唔係 supermarket），新條款接受任何 shop=*，再由 classifyBrand 精確篩
    private nonisolated static var overpassMainQuery: String {
        #"[out:json][timeout:60];(nwr[shop~"supermarket|convenience|department_store|greengrocer"][name~"Wellcome|惠康|Market Place|PARKnSHOP|百佳|TASTE|FUSION|International|food le parc|3hreesixty",i](22.15,113.82,22.58,114.45);nwr[shop~"supermarket|convenience|department_store|greengrocer"][brand~"Wellcome|惠康|Market Place|PARKnSHOP|百佳|TASTE|FUSION|International|food le parc|3hreesixty",i](22.15,113.82,22.58,114.45);nwr[shop][name~"優品360|Best Mart 360|759|阿信屋|真好城|大生生活超市|DS Groceries|佳宝食品|佳寶食品|Kai Bo",i](22.15,113.82,22.58,114.45);nwr[shop][brand~"優品360|Best Mart 360|759|阿信屋|真好城|大生生活超市|DS Groceries|佳宝食品|佳寶食品|Kai Bo",i](22.15,113.82,22.58,114.45););out center tags;"#
    }

    private nonisolated static func fetchOverpassStores(ql: String) async -> [SupermarketStore] {
        let mirrors = [
            "https://overpass-api.de/api/interpreter",
            "https://overpass.kumi.systems/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
        ]
        for endpoint in mirrors {
            guard let url = URL(string: endpoint) else { continue }
            // v74：Overpass 經常排隊，俾足 60 秒（快照補底，唔會冇顯示）
            var req = URLRequest(url: url, timeoutInterval: 60.0)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("RememberBuyHK/1.1 (iOS; Supermarket Store Locator)", forHTTPHeaderField: "User-Agent")
            req.httpBody = ("data=" + (ql.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")).data(using: .utf8)

            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    continue
                }
                guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let elements = root["elements"] as? [[String: Any]],
                      !elements.isEmpty else { continue }

                var seenIDs = Set<String>()
                return elements.compactMap { el in
                    let tags = el["tags"] as? [String: Any] ?? [:]
                    guard let name = (tags["name:zh-Hant"] as? String) ?? (tags["name:zh"] as? String) ?? (tags["name"] as? String) else { return nil }
                    let center = el["center"] as? [String: Any]
                    guard let lat = (el["lat"] as? Double) ?? (center?["lat"] as? Double),
                          let lng = (el["lon"] as? Double) ?? (center?["lon"] as? Double),
                          isInHKBounds(lat: lat, lng: lng) else { return nil }

                    let brandTag = (tags["brand"] as? String) ?? ""
                    guard let brand = classifyBrand(name: name + " " + brandTag) else { return nil }

                    let osmID: String
                    if let rawID = el["id"] as? Int64 {
                        osmID = "osm-\(rawID)"
                    } else if let rawID = el["id"] as? Int {
                        osmID = "osm-\(rawID)"
                    } else {
                        osmID = "osm-\(String(format: "%.5f-%.5f", lat, lng))"
                    }
                    guard seenIDs.insert(osmID).inserted else { return nil }

                    let rawDistrict = (tags["addr:district"] as? String) ?? (tags["addr:suburb"] as? String)
                    let district = (rawDistrict?.isEmpty == false ? rawDistrict! : inferHKDistrict(lat: lat, lng: lng))
                    let street = (tags["addr:street"] as? String) ?? ""
                    let housenumber = (tags["addr:housenumber"] as? String) ?? ""
                    let addr = "\(district) \(street)\(housenumber)".trimmingCharacters(in: .whitespaces)

                    return SupermarketStore(
                        id: osmID,
                        brand: brand,
                        name: name,
                        district: district,
                        address: addr.isEmpty ? name : addr,
                        coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                        openingHours: tags["opening_hours"] as? String,
                        phone: (tags["phone"] as? String) ?? (tags["contact:phone"] as? String)
                    )
                }
            } catch {
                continue
            }
        }
        return []
    }

    private nonisolated static func classifyBrand(name: String) -> StoreBrand? {
        let lower = name.lowercased()
        // v73 false positives：佳寶美容治療中心唔係佳宝超市，永遠唔分類
        if lower.contains("美容") || lower.contains("beauty") { return nil }
        // v73 五間新商店名冇歧義，要贏過下面通用 substring
        if lower.contains("優品360") || lower.contains("優品 360") || lower.contains("best mart 360") { return .bestmart360 }
        if lower.contains("759") || lower.contains("阿信屋") { return .store759 }
        if lower.contains("真好城") || lower.contains("jhc") { return .jhc }
        // 齋「大生」唔夠（例如大生肉食公司係另一門生意），要全名
        if lower.contains("大生生活超市") || lower.contains("大生超市") || lower.contains("ds groceries") { return .dsGroceries }
        if lower.contains("佳宝食品") || lower.contains("佳寶食品") || lower.contains("kai bo") { return .kaiBo }
        // v84：藥房（地圖專用）。萬寧／屈臣氏／龍豐名夠明確，喺通用規則之前檢查（同 Android 一致）。
        if lower.contains("萬寧") || lower.contains("mannings") { return .mannning }
        if lower.contains("屈臣氏") || lower.contains("watsons") { return .watsons }
        if lower.contains("龍豐") || lower.contains("lung fung") { return .lungFung }
        let pnsKeywords = ["百佳", "parknshop", "taste", "fusion", "food le parc", "great food hall", "international by parknshop", "international", "新鮮生活"]
        if pnsKeywords.contains(where: { lower.contains($0) }) || lower == "great" || lower.hasPrefix("great ") {
            return .parknshop
        }
        let wellcomeKeywords = ["惠康", "wellcome", "market place", "3hreesixty", "oliver's", "olivers", "jasons"]
        if wellcomeKeywords.contains(where: { lower.contains($0) }) {
            return .wellcome
        }
        return nil
    }

    private nonisolated static func inferHKDistrict(lat: Double, lng: Double) -> String {
        if lat >= 22.48 { return "北區" }
        if lat >= 22.42 && lng < 114.07 { return "元朗區" }
        if lat >= 22.36 && lng < 114.02 { return "屯門區" }
        if lat >= 22.43 && lng >= 114.13 { return "大埔區" }
        if lat >= 22.36 && lng >= 114.17 && lng < 114.25 { return "沙田區" }
        if lat >= 22.29 && lng >= 114.25 { return "西貢區" }
        if lat >= 22.34 && lng >= 114.08 && lng < 114.14 { return "荃灣區" }
        if lng < 114.07 { return "離島區" }
        if lat >= 22.30 && lat < 22.35 {
            if lng < 114.165 { return "深水埗區" }
            if lng < 114.182 { return "油尖旺區" }
            if lng < 114.205 { return "九龍城區" }
            return "觀塘區"
        }
        if lat < 22.30 {
            if lat < 22.26 { return "南區" }
            if lng < 114.168 { return "中西區" }
            if lng < 114.192 { return "灣仔區" }
            return "東區"
        }
        return "香港"
    }

    private static let baselineHKStores: [SupermarketStore] = [
        // 北區（上水 / 粉嶺）
        .init(id: "hk-1", brand: .parknshop, name: "百佳超級市場（上水廣場）", district: "北區 上水", address: "新界上水龍琛路39號上水廣場4樓", coordinate: .init(latitude: 22.5028, longitude: 114.1281), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-2", brand: .wellcome, name: "惠康超級市場（上水名都）", district: "北區 上水", address: "新界上水智昌路9號上水名都商場2樓", coordinate: .init(latitude: 22.5015, longitude: 114.1304), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-3", brand: .parknshop, name: "TASTE by PARKnSHOP（粉嶺名都）", district: "北區 粉嶺", address: "新界粉嶺車站路18號粉嶺名都廣場2樓", coordinate: .init(latitude: 22.4922, longitude: 114.1394), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-39", brand: .wellcome, name: "惠康超級市場（上水彩園廣場）", district: "北區 上水", address: "新界上水彩園邨彩園廣場3樓", coordinate: .init(latitude: 22.5008, longitude: 114.1257), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-40", brand: .parknshop, name: "百佳超級市場（上水天平邨）", district: "北區 上水", address: "新界上水天平邨天平商場地下", coordinate: .init(latitude: 22.5042, longitude: 114.1342), openingHours: "08:00-22:00", phone: nil),
        .init(id: "hk-41", brand: .wellcome, name: "惠康超級市場（粉嶺花都廣場）", district: "北區 粉嶺", address: "新界粉嶺百和路88號花都廣場地下", coordinate: .init(latitude: 22.4856, longitude: 114.1407), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-42", brand: .parknshop, name: "百佳超級市場（粉嶺碧湖花園）", district: "北區 粉嶺", address: "新界粉嶺一鳴路15號碧湖商場地下", coordinate: .init(latitude: 22.4871, longitude: 114.1453), openingHours: "08:00-22:00", phone: nil),
        // 元朗 / 天水圍
        .init(id: "hk-4", brand: .wellcome, name: "惠康超級市場（天水圍銀座）", district: "元朗區 天水圍", address: "新界天水圍天恩路12-18號+WOO嘉湖", coordinate: .init(latitude: 22.4576, longitude: 114.0036), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-5", brand: .parknshop, name: "百佳超級市場（天瑞商場）", district: "元朗區 天水圍", address: "新界天水圍天瑞邨天瑞商場1樓", coordinate: .init(latitude: 22.4547, longitude: 113.9987), openingHours: "08:00-22:00", phone: nil),
        .init(id: "hk-43", brand: .wellcome, name: "惠康超級市場（天澤商場）", district: "元朗區 天水圍", address: "新界天水圍天瑞路77號天澤商場2樓", coordinate: .init(latitude: 22.4673, longitude: 113.9982), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-44", brand: .parknshop, name: "TASTE（天水圍 T Town）", district: "元朗區 天水圍", address: "新界天水圍天華路30-33號T Town South 1樓", coordinate: .init(latitude: 22.4619, longitude: 113.9977), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-45", brand: .wellcome, name: "惠康超級市場（天耀廣場）", district: "元朗區 天水圍", address: "新界天水圍天湖路2號天耀廣場地下", coordinate: .init(latitude: 22.4501, longitude: 114.0029), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-6", brand: .parknshop, name: "TASTE（元朗千色匯）", district: "元朗區 元朗", address: "新界元朗教育路1號千色匯B1層", coordinate: .init(latitude: 22.4437, longitude: 114.0273), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-7", brand: .wellcome, name: "惠康超級市場（元朗形點 YOHO）", district: "元朗區 元朗", address: "新界元朗朗日路9號形點I期", coordinate: .init(latitude: 22.4454, longitude: 114.0358), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-46", brand: .parknshop, name: "百佳超級市場（元朗廣場）", district: "元朗區 元朗", address: "新界元朗青山公路249-251號元朗廣場B1", coordinate: .init(latitude: 22.4451, longitude: 114.0235), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-47", brand: .wellcome, name: "惠康超級市場（元朗大馬路）", district: "元朗區 元朗", address: "新界元朗青山公路123號地下", coordinate: .init(latitude: 22.4446, longitude: 114.0289), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-48", brand: .parknshop, name: "百佳超級市場（洪水橋洪福商場）", district: "元朗區 洪水橋", address: "新界洪水橋洪福邨洪福商場地下", coordinate: .init(latitude: 22.4337, longitude: 113.9970), openingHours: "08:00-22:00", phone: nil),
        // 屯門
        .init(id: "hk-8", brand: .parknshop, name: "TASTE（屯門市廣場）", district: "屯門區 屯門", address: "新界屯門屯順街1號屯門市廣場2期2樓", coordinate: .init(latitude: 22.3929, longitude: 113.9765), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-9", brand: .wellcome, name: "惠康超級市場（屯門時代廣場）", district: "屯門區 屯門", address: "新界屯門屯合街2號時代廣場南翼", coordinate: .init(latitude: 22.3910, longitude: 113.9752), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-49", brand: .parknshop, name: "百佳超級市場（屯門 V city）", district: "屯門區 屯門", address: "新界屯門鄉事會路83號V city MTR層", coordinate: .init(latitude: 22.3949, longitude: 113.9735), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-50", brand: .wellcome, name: "惠康超級市場（屯門良景廣場）", district: "屯門區 屯門", address: "新界屯門田景路31號良景廣場3樓", coordinate: .init(latitude: 22.4066, longitude: 113.9639), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-51", brand: .parknshop, name: "百佳超級市場（屯門蝴蝶廣場）", district: "屯門區 屯門", address: "新界屯門湖翠路1號蝴蝶廣場L2", coordinate: .init(latitude: 22.3759, longitude: 113.9620), openingHours: "08:00-22:00", phone: nil),
        .init(id: "hk-52", brand: .wellcome, name: "惠康超級市場（屯門海趣坊）", district: "屯門區 屯門", address: "新界屯門湖翠路168-236號海趣坊", coordinate: .init(latitude: 22.3718, longitude: 113.9665), openingHours: "08:00-22:30", phone: nil),
        // 大埔
        .init(id: "hk-10", brand: .parknshop, name: "百佳超級市場（大埔超級城）", district: "大埔區 大埔", address: "新界大埔安邦路9號大埔超級城C區", coordinate: .init(latitude: 22.4513, longitude: 114.1695), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-11", brand: .wellcome, name: "惠康超級市場（大埔太和廣場）", district: "大埔區 大埔", address: "新界大埔太和路12號太和廣場東翼", coordinate: .init(latitude: 22.4508, longitude: 114.1610), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-53", brand: .wellcome, name: "惠康超級市場（大埔新達廣場）", district: "大埔區 大埔", address: "新界大埔南運路9號新達廣場1樓", coordinate: .init(latitude: 22.4449, longitude: 114.1698), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-54", brand: .parknshop, name: "百佳超級市場（大埔富善商場）", district: "大埔區 大埔", address: "新界大埔安埔路12號富善商場1樓", coordinate: .init(latitude: 22.4547, longitude: 114.1753), openingHours: "08:00-22:00", phone: nil),
        // 沙田 / 大圍 / 馬鞍山
        .init(id: "hk-12", brand: .parknshop, name: "TASTE（沙田好運中心）", district: "沙田區 沙田", address: "新界沙田橫壆街1-15號好運中心3樓", coordinate: .init(latitude: 22.3827, longitude: 114.1904), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-13", brand: .wellcome, name: "惠康超級市場（沙田新城市廣場）", district: "沙田區 沙田", address: "新界沙田沙田正街18號新城市廣場", coordinate: .init(latitude: 22.3814, longitude: 114.1883), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-55", brand: .parknshop, name: "百佳超級市場（沙田第一城）", district: "沙田區 沙田", address: "新界沙田銀城街1-2號置富第一城", coordinate: .init(latitude: 22.3870, longitude: 114.2036), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-56", brand: .wellcome, name: "惠康超級市場（沙田瀝源廣場）", district: "沙田區 沙田", address: "新界沙田瀝源街6號瀝源廣場2樓", coordinate: .init(latitude: 22.3849, longitude: 114.1912), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-57", brand: .wellcome, name: "惠康超級市場（大圍金禧花園）", district: "沙田區 大圍", address: "新界大圍積輝街2-12號金禧商場", coordinate: .init(latitude: 22.3742, longitude: 114.1778), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-58", brand: .parknshop, name: "TASTE（大圍圍方 The Wai）", district: "沙田區 大圍", address: "新界大圍車公廟路18號圍方B2", coordinate: .init(latitude: 22.3728, longitude: 114.1790), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-14", brand: .parknshop, name: "百佳超級市場（馬鞍山廣場）", district: "沙田區 馬鞍山", address: "新界馬鞍山西沙路608號馬鞍山廣場3樓", coordinate: .init(latitude: 22.4244, longitude: 114.2319), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-15", brand: .wellcome, name: "惠康超級市場（新港城中心）", district: "沙田區 馬鞍山", address: "新界馬鞍山鞍祿街18號MOSTown 2樓", coordinate: .init(latitude: 22.4242, longitude: 114.2334), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-59", brand: .parknshop, name: "百佳超級市場（馬鞍山頌安商場）", district: "沙田區 馬鞍山", address: "新界馬鞍山西沙路632號頌安商場1樓", coordinate: .init(latitude: 22.4202, longitude: 114.2266), openingHours: "08:00-22:00", phone: nil),
        // 將軍澳 / 西貢
        .init(id: "hk-16", brand: .parknshop, name: "百佳超級市場（將軍澳廣場）", district: "西貢區 將軍澳", address: "新界將軍澳唐德街1號將軍澳廣場2樓", coordinate: .init(latitude: 22.3081, longitude: 114.2624), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-17", brand: .wellcome, name: "惠康超級市場（寶琳新都城中心）", district: "西貢區 將軍澳", address: "新界將軍澳欣景路8號新都城中心二期", coordinate: .init(latitude: 22.3228, longitude: 114.2582), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-60", brand: .parknshop, name: "TASTE（坑口東港城）", district: "西貢區 將軍澳", address: "新界將軍澳重華路8號東港城2樓", coordinate: .init(latitude: 22.3167, longitude: 114.2647), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-61", brand: .wellcome, name: "惠康超級市場（將軍澳 TKO Spot）", district: "西貢區 將軍澳", address: "新界將軍澳唐明街2號TKO Spot 2樓", coordinate: .init(latitude: 22.3106, longitude: 114.2584), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-62", brand: .parknshop, name: "FRESH / 百佳（日出康城 The LOHAS）", district: "西貢區 將軍澳", address: "新界將軍澳康城路1號The LOHAS康城2樓", coordinate: .init(latitude: 22.2957, longitude: 114.2704), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-63", brand: .wellcome, name: "惠康超級市場（西貢親民街）", district: "西貢區 西貢", address: "新界西貢親民街16號西貢花園地下", coordinate: .init(latitude: 22.3822, longitude: 114.2720), openingHours: "07:30-22:30", phone: nil),
        // 荃灣 / 葵青
        .init(id: "hk-18", brand: .parknshop, name: "TASTE（荃灣綠楊坊）", district: "荃灣區 荃灣", address: "新界荃灣蕙荃路22-66號綠楊坊1樓", coordinate: .init(latitude: 22.3736, longitude: 114.1190), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-19", brand: .wellcome, name: "惠康超級市場（荃灣千色匯）", district: "荃灣區 荃灣", address: "新界荃灣眾安街68號荃灣千色匯I期", coordinate: .init(latitude: 22.3712, longitude: 114.1180), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-64", brand: .parknshop, name: "百佳超級市場（荃灣愉景新城）", district: "荃灣區 荃灣", address: "新界荃灣青山公路398號愉景新城1樓", coordinate: .init(latitude: 22.3766, longitude: 114.1120), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-65", brand: .wellcome, name: "惠康超級市場（荃灣海之戀商場）", district: "荃灣區 荃灣", address: "新界荃灣大河道100號海之戀商場", coordinate: .init(latitude: 22.3683, longitude: 114.1103), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-66", brand: .parknshop, name: "百佳超級市場（葵芳新都會廣場）", district: "葵青區 葵芳", address: "新界葵芳興芳路223號新都會廣場4樓", coordinate: .init(latitude: 22.3574, longitude: 114.1268), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-67", brand: .wellcome, name: "惠康超級市場（葵涌廣場）", district: "葵青區 葵芳", address: "新界葵芳葵富路7-11號葵涌廣場1樓", coordinate: .init(latitude: 22.3583, longitude: 114.1277), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-68", brand: .parknshop, name: "TASTE（青衣城）", district: "葵青區 青衣", address: "新界青衣青敬路33號青衣城3樓", coordinate: .init(latitude: 22.3586, longitude: 114.1074), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-69", brand: .wellcome, name: "惠康超級市場（青衣長發廣場）", district: "葵青區 青衣", address: "新界青衣担杆山路6號長發廣場2樓", coordinate: .init(latitude: 22.3626, longitude: 114.1029), openingHours: "07:30-23:00", phone: nil),
        // 油尖旺（旺角 / 太子 / 油麻地 / 佐敦 / 尖沙咀）
        .init(id: "hk-20", brand: .parknshop, name: "百佳超級市場（旺角朗豪坊）", district: "油尖旺區 旺角", address: "九龍旺角亞皆老街8號朗豪坊地庫2層", coordinate: .init(latitude: 22.3182, longitude: 114.1686), openingHours: "08:30-23:00", phone: nil),
        .init(id: "hk-21", brand: .wellcome, name: "惠康超級市場（旺角彌敦道）", district: "油尖旺區 旺角", address: "九龍旺角彌敦道628號瓊華中心地庫", coordinate: .init(latitude: 22.3175, longitude: 114.1695), openingHours: "08:00-23:30", phone: nil),
        .init(id: "hk-70", brand: .parknshop, name: "百佳超級市場（旺角新世紀廣場 MOKO）", district: "油尖旺區 旺角", address: "九龍旺角太子道西193號MOKO新世紀廣場", coordinate: .init(latitude: 22.3229, longitude: 114.1726), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-71", brand: .wellcome, name: "惠康超級市場（太子始創中心）", district: "油尖旺區 太子", address: "九龍旺角彌敦道750號始創中心地庫", coordinate: .init(latitude: 22.3228, longitude: 114.1685), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-72", brand: .wellcome, name: "惠康超級市場（油麻地彌敦道）", district: "油尖旺區 油麻地", address: "九龍油麻地彌敦道494-496號地下", coordinate: .init(latitude: 22.3121, longitude: 114.1707), openingHours: "24 小時營業", phone: nil),
        .init(id: "hk-73", brand: .parknshop, name: "百佳超級市場（佐敦德成街）", district: "油尖旺區 佐敦", address: "九龍佐敦彌敦道221號同昇大廈地庫", coordinate: .init(latitude: 22.3046, longitude: 114.1717), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-38", brand: .parknshop, name: "TASTE（尖沙咀 iSQUARE 國際廣場）", district: "油尖旺區 尖沙咀", address: "九龍尖沙咀彌敦道63號iSQUARE國際廣場LG層", coordinate: .init(latitude: 22.2966, longitude: 114.1720), openingHours: "08:30-22:30", phone: nil),
        .init(id: "hk-74", brand: .wellcome, name: "Market Place（尖沙咀 K11 Art Mall）", district: "油尖旺區 尖沙咀", address: "九龍尖沙咀河內道18號K11購物藝術館B2", coordinate: .init(latitude: 22.2977, longitude: 114.1742), openingHours: "08:30-22:30", phone: nil),
        .init(id: "hk-75", brand: .wellcome, name: "惠康超級市場（尖沙咀加連威老道）", district: "油尖旺區 尖沙咀", address: "九龍尖沙咀加連威老道96號希爾頓大廈", coordinate: .init(latitude: 22.3005, longitude: 114.1770), openingHours: "07:30-23:00", phone: nil),
        // 深水埗 / 長沙灣 / 荔枝角 / 美孚
        .init(id: "hk-22", brand: .parknshop, name: "TASTE（深水埗 V Walk）", district: "深水埗區 深水埗", address: "九龍深水埗深旺道28號V Walk 2樓", coordinate: .init(latitude: 22.3266, longitude: 114.1538), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-23", brand: .wellcome, name: "惠康超級市場（深水埗西九龍中心）", district: "深水埗區 深水埗", address: "九龍深水埗欽州街37K號西九龍中心", coordinate: .init(latitude: 22.3312, longitude: 114.1597), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-76", brand: .parknshop, name: "百佳超級市場（長沙灣麗閣商場）", district: "深水埗區 長沙灣", address: "九龍長沙灣東京街12號麗閣商場1樓", coordinate: .init(latitude: 22.3335, longitude: 114.1563), openingHours: "08:00-22:00", phone: nil),
        .init(id: "hk-77", brand: .wellcome, name: "惠康超級市場（荔枝角昇悅居）", district: "深水埗區 荔枝角", address: "九龍荔枝角荔枝角道833號昇悅商場1樓", coordinate: .init(latitude: 22.3365, longitude: 114.1476), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-78", brand: .parknshop, name: "百佳超級市場（美孚新邨）", district: "深水埗區 美孚", address: "九龍美孚新邨百老匯街61-65號", coordinate: .init(latitude: 22.3374, longitude: 114.1394), openingHours: "08:00-22:30", phone: nil),
        // 九龍城 / 紅磡 / 黃大仙
        .init(id: "hk-79", brand: .parknshop, name: "TASTE（紅磡黃埔花園）", district: "九龍城區 紅磡", address: "九龍紅磡黃埔花園聚寶坊地庫B1", coordinate: .init(latitude: 22.3046, longitude: 114.1897), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-80", brand: .wellcome, name: "惠康超級市場（紅磡湖光街）", district: "九龍城區 紅磡", address: "九龍紅磡湖光街1-7號聯成大廈地下", coordinate: .init(latitude: 22.3075, longitude: 114.1869), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-81", brand: .parknshop, name: "百佳超級市場（九龍城廣場）", district: "九龍城區 九龍城", address: "九龍九龍城賈炳達道128號九龍城廣場B1", coordinate: .init(latitude: 22.3310, longitude: 114.1887), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-82", brand: .wellcome, name: "惠康超級市場（土瓜灣馬頭圍道）", district: "九龍城區 土瓜灣", address: "九龍土瓜灣馬頭圍道222號地下", coordinate: .init(latitude: 22.3170, longitude: 114.1881), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-83", brand: .parknshop, name: "百佳超級市場（樂富廣場）", district: "黃大仙區 樂富", address: "九龍樂富聯合道198號樂富廣場3樓", coordinate: .init(latitude: 22.3379, longitude: 114.1872), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-84", brand: .wellcome, name: "惠康超級市場（黃大仙中心北館）", district: "黃大仙區 黃大仙", address: "九龍黃大仙龍翔道136號黃大仙中心北館", coordinate: .init(latitude: 22.3422, longitude: 114.1943), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-85", brand: .parknshop, name: "TASTE（鑽石山荷里活廣場）", district: "黃大仙區 鑽石山", address: "九龍鑽石山龍蟠街3號荷里活廣場4樓", coordinate: .init(latitude: 22.3407, longitude: 114.2020), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-86", brand: .wellcome, name: "惠康超級市場（慈雲山中心）", district: "黃大仙區 慈雲山", address: "九龍慈雲山毓華街23號慈雲山中心3樓", coordinate: .init(latitude: 22.3478, longitude: 114.2007), openingHours: "07:30-23:00", phone: nil),
        // 觀塘 / 九龍灣 / 藍田 / 油塘
        .init(id: "hk-24", brand: .parknshop, name: "TASTE（九龍灣淘大商場）", district: "觀塘區 九龍灣", address: "九龍九龍灣牛頭角道77號淘大商場3期", coordinate: .init(latitude: 22.3247, longitude: 114.2162), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-25", brand: .wellcome, name: "惠康超級市場（九龍灣德福廣場）", district: "觀塘區 九龍灣", address: "九龍九龍灣偉業街33號德福廣場2期", coordinate: .init(latitude: 22.3227, longitude: 114.2134), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-87", brand: .parknshop, name: "FUSION（九龍灣 MegaBox）", district: "觀塘區 九龍灣", address: "九龍九龍灣宏照道38號MegaBox L1", coordinate: .init(latitude: 22.3199, longitude: 114.2087), openingHours: "09:00-22:30", phone: nil),
        .init(id: "hk-26", brand: .parknshop, name: "FUSION（觀塘 apm）", district: "觀塘區 觀塘", address: "九龍觀塘觀塘道418號創紀之城五期 apm", coordinate: .init(latitude: 22.3122, longitude: 114.2252), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-27", brand: .wellcome, name: "惠康超級市場（觀塘裕民坊）", district: "觀塘區 觀塘", address: "九龍觀塘協和街33號裕民坊YM2", coordinate: .init(latitude: 22.3131, longitude: 114.2266), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-88", brand: .parknshop, name: "百佳超級市場（藍田麗港城）", district: "觀塘區 藍田", address: "九龍藍田茶果嶺道88號麗港城商場B1", coordinate: .init(latitude: 22.3065, longitude: 114.2292), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-89", brand: .wellcome, name: "惠康超級市場（油塘大本型）", district: "觀塘區 油塘", address: "九龍油塘高超道38號大本型G樓", coordinate: .init(latitude: 22.2957, longitude: 114.2377), openingHours: "07:30-23:00", phone: nil),
        // 港島（堅尼地城 / 西營盤 / 中環 / 灣仔 / 銅鑼灣 / 北角 / 太古 / 柴灣 / 香港仔）
        .init(id: "hk-90", brand: .wellcome, name: "惠康超級市場（堅尼地城西環）", district: "中西區 堅尼地城", address: "香港堅尼地城卑路乍街8號西寶城B1", coordinate: .init(latitude: 22.2862, longitude: 114.1355), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-91", brand: .parknshop, name: "TASTE（堅尼地城寶翠園）", district: "中西區 堅尼地城", address: "香港西環薄扶林道89號寶翠園商場L2", coordinate: .init(latitude: 22.2858, longitude: 114.1362), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-92", brand: .wellcome, name: "惠康超級市場（西營盤正街）", district: "中西區 西營盤", address: "香港西營盤德輔道西246號東慈商業中心", coordinate: .init(latitude: 22.2874, longitude: 114.1422), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-32", brand: .parknshop, name: "FUSION（中環長江中心）", district: "中西區 中環", address: "香港中環皇后大道中2號長江集團中心B2", coordinate: .init(latitude: 22.2797, longitude: 114.1605), openingHours: "08:00-22:00", phone: nil),
        .init(id: "hk-33", brand: .wellcome, name: "Market Place by Jasons（中環威靈頓街）", district: "中西區 中環", address: "香港中環威靈頓街97號威利大廈地庫", coordinate: .init(latitude: 22.2830, longitude: 114.1544), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-93", brand: .parknshop, name: "GREAT（金鐘太古廣場）", district: "中西區 金鐘", address: "香港金鐘道88號太古廣場LG1", coordinate: .init(latitude: 22.2775, longitude: 114.1654), openingHours: "09:00-22:00", phone: nil),
        .init(id: "hk-30", brand: .parknshop, name: "FUSION（灣仔合和中心）", district: "灣仔區 灣仔", address: "香港灣仔皇后大道東183號合和中心", coordinate: .init(latitude: 22.2747, longitude: 114.1717), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-31", brand: .wellcome, name: "惠康超級市場（灣仔軒尼詩道）", district: "灣仔區 灣仔", address: "香港灣仔軒尼詩道288號英皇集團中心", coordinate: .init(latitude: 22.2777, longitude: 114.1782), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-28", brand: .wellcome, name: "惠康超級市場（銅鑼灣記利佐治街）", district: "灣仔區 銅鑼灣", address: "香港銅鑼灣記利佐治街25-29號百德大廈地庫", coordinate: .init(latitude: 22.2804, longitude: 114.1856), openingHours: "24 小時營業", phone: nil),
        .init(id: "hk-29", brand: .parknshop, name: "FUSION（銅鑼灣禮頓中心）", district: "灣仔區 銅鑼灣", address: "香港銅鑼灣禮頓道77號禮頓中心地庫", coordinate: .init(latitude: 22.2775, longitude: 114.1835), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-94", brand: .wellcome, name: "Market Place（銅鑼灣時代廣場）", district: "灣仔區 銅鑼灣", address: "香港銅鑼灣勿地臣街1號時代廣場B1", coordinate: .init(latitude: 22.2783, longitude: 114.1823), openingHours: "09:00-22:30", phone: nil),
        .init(id: "hk-34", brand: .parknshop, name: "百佳超級市場（北角和富中心）", district: "東區 北角", address: "香港北角和富道21-53號和富中心地庫", coordinate: .init(latitude: 22.2929, longitude: 114.1982), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-35", brand: .wellcome, name: "惠康超級市場（北角健威坊）", district: "東區 北角", address: "香港北角英皇道560號健威坊低層", coordinate: .init(latitude: 22.2916, longitude: 114.2036), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-95", brand: .wellcome, name: "惠康超級市場（鰂魚涌康怡廣場）", district: "東區 太古", address: "香港鰂魚涌康山道1號康怡廣場M1", coordinate: .init(latitude: 22.2845, longitude: 114.2164), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-96", brand: .parknshop, name: "TASTE（太古城中心）", district: "東區 太古", address: "香港太古城太古城道18號太古城中心", coordinate: .init(latitude: 22.2862, longitude: 114.2175), openingHours: "08:30-22:30", phone: nil),
        .init(id: "hk-97", brand: .wellcome, name: "惠康超級市場（筲箕灣愛東商場）", district: "東區 筲箕灣", address: "香港筲箕灣愛賢街18號愛東商場1樓", coordinate: .init(latitude: 22.2797, longitude: 114.2279), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-98", brand: .parknshop, name: "百佳超級市場（柴灣新翠商場）", district: "東區 柴灣", address: "香港柴灣柴灣道233號新翠商場4樓", coordinate: .init(latitude: 22.2646, longitude: 114.2367), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-99", brand: .wellcome, name: "惠康超級市場（小西灣藍灣廣場）", district: "東區 柴灣", address: "香港小西灣小西灣道28號藍灣廣場1樓", coordinate: .init(latitude: 22.2662, longitude: 114.2498), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-100", brand: .parknshop, name: "百佳超級市場（香港仔中心）", district: "南區 香港仔", address: "香港仔南寧街6-12號香港仔中心4期", coordinate: .init(latitude: 22.2484, longitude: 114.1558), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-101", brand: .wellcome, name: "惠康超級市場（鴨脷洲利東商場）", district: "南區 鴨脷洲", address: "香港鴨脷洲利東邨利東商場1期", coordinate: .init(latitude: 22.2415, longitude: 114.1563), openingHours: "07:30-22:30", phone: nil),
        .init(id: "hk-102", brand: .parknshop, name: "TASTE（赤柱廣場）", district: "南區 赤柱", address: "香港赤柱佳美道23號赤柱廣場2樓", coordinate: .init(latitude: 22.2189, longitude: 114.2102), openingHours: "08:30-22:00", phone: nil),
        // 離島（東涌 / 愉景灣 / 馬灣）
        .init(id: "hk-36", brand: .parknshop, name: "TASTE（東涌東薈城）", district: "離島區 東涌", address: "大嶼山東涌達東路20號東薈城名店倉B1", coordinate: .init(latitude: 22.2896, longitude: 113.9410), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-37", brand: .wellcome, name: "惠康超級市場（東涌逸東商場）", district: "離島區 東涌", address: "大嶼山東涌逸東街8號逸東商場地下", coordinate: .init(latitude: 22.2818, longitude: 113.9362), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-103", brand: .wellcome, name: "Market Place（愉景灣廣場）", district: "離島區 愉景灣", address: "大嶼山愉景灣愉景廣場C座地下", coordinate: .init(latitude: 22.2974, longitude: 114.0173), openingHours: "08:00-22:00", phone: nil),
        .init(id: "hk-104", brand: .parknshop, name: "百佳超級市場（馬灣珀麗灣）", district: "荃灣區 馬灣", address: "新界馬灣珀麗路8號珀麗灣商場", coordinate: .init(latitude: 22.3502, longitude: 114.0609), openingHours: "08:00-22:00", phone: nil)
    ]

    // MARK: - v73 五間商店官方數據（同 Android v54.27 一致）

    private nonisolated static func anyDouble(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private nonisolated static func anyString(_ value: Any?) -> String {
        if let text = value as? String { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private nonisolated static func buildBranchTitle(baseName: String, branch: String) -> String {
        if branch.isEmpty { return baseName }
        if baseName.lowercased().contains(branch.lowercased()) { return baseName }
        return "\(baseName) (\(branch))"
    }

    private nonisolated static func browserRequest(url: URL, referer: String) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: 18.0)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        return req
    }

    /// 真好城 JHC 官方 JSON API：Data.shopLists，coordinatex=lat、coordinatey=lng。
    /// shoptype 仍然用舊名「日本城」；姊妹格式（日記士多／生活提案／多來買）唔係真好城。
    private nonisolated static func fetchJhcStores() async -> [SupermarketStore] {
        guard let url = URL(string: "https://www.jhceshop.com/homeApi/Others/GetShopList") else { return [] }
        do {
            var req = browserRequest(url: url, referer: "https://www.jhceshop.com/hk_tc/stores")
            req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { return [] }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let dataDict = root["Data"] as? [String: Any],
                  let shopLists = dataDict["shopLists"] as? [[String: Any]] else { return [] }
            return shopLists.compactMap { item in
                guard anyString(item["shoptype"]) == "日本城",
                      let lat = anyDouble(item["coordinatex"]),
                      let lng = anyDouble(item["coordinatey"]),
                      isInHKBounds(lat: lat, lng: lng) else { return nil }
                let branch = anyString(item["shopname"])
                guard !branch.isEmpty else { return nil }
                let address = anyString(item["shopaddress"])
                let districtRaw = anyString(item["district"])
                let shopCode = anyString(item["shop"])
                let hours = anyString(item["opening_hours1"])
                let phone = anyString(item["shoptel"])
                return SupermarketStore(
                    id: "jhc-\(shopCode.isEmpty ? branch : shopCode)",
                    brand: .jhc,
                    name: buildBranchTitle(baseName: "真好城", branch: branch),
                    district: districtRaw.isEmpty ? inferHKDistrict(lat: lat, lng: lng) : districtRaw,
                    address: address.isEmpty ? branch : address,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    openingHours: hours.isEmpty ? nil : hours,
                    phone: phone.isEmpty ? nil : phone
                )
            }
        } catch {
            return []
        }
    }

    /// 優品360 官方分店 JSON（locator 頁自己用嘅 endpoint）；回應格式未喺真機驗證，
    /// 防禦性 parse（lat/lng 可字串可數字），失敗就靠 OSM 補。
    private nonisolated static func fetchBestMartStores() async -> [SupermarketStore] {
        guard let url = URL(string: "https://www.bestmart360.com/index.php?route=information/sale_address/getList") else { return [] }
        do {
            var req = browserRequest(url: url, referer: "https://www.bestmart360.com/storenetwork")
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            req.setValue("https://www.bestmart360.com", forHTTPHeaderField: "Origin")
            req.httpBody = "region_id=all&sale_address_category=all&frozen=&brand=Best%20Mart%20360&search_sale_address=".data(using: .utf8)
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { return [] }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let lists = root["sale_address_lists"] as? [[String: Any]] else { return [] }
            return lists.enumerated().compactMap { index, item in
                guard let lat = anyDouble(item["lat"]),
                      let lng = anyDouble(item["lng"]),
                      isInHKBounds(lat: lat, lng: lng) else { return nil }
                let title = anyString(item["title"])
                guard !title.isEmpty else { return nil }
                let address = anyString(item["content"])
                let hours = anyString(item["business_hours"])
                let phone = anyString(item["telephone"])
                return SupermarketStore(
                    id: "bm360-\(index)-\(title)",
                    brand: .bestmart360,
                    name: buildBranchTitle(baseName: "優品360", branch: title),
                    district: inferHKDistrict(lat: lat, lng: lng),
                    address: address.isEmpty ? title : address,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    openingHours: hours.isEmpty ? nil : hours,
                    phone: phone.isEmpty ? nil : phone
                )
            }
        } catch {
            return []
        }
    }

    /// 大生官方 locator HTML：data-post-id 卡片（名／地址 headings）join data-markers JSON（id -> lat/lng）。
    /// 頁面形狀變到認唔出就返空，靠 OSM。
    private nonisolated static func fetchDsGroceriesStores() async -> [SupermarketStore] {
        guard let url = URL(string: "https://www.dsgroceries.com/location/") else { return [] }
        do {
            var req = browserRequest(url: url, referer: "https://www.dsgroceries.com/")
            req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            req.setValue("zh-HK,zh-Hant;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { return [] }
            let html = String(decoding: data, as: UTF8.self)
            return parseDsGroceriesHtml(html)
        } catch {
            return []
        }
    }

    private nonisolated static func regexGroups(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsText = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)).map { match in
            (0..<match.numberOfRanges).map { i in
                let range = match.range(at: i)
                return range.location == NSNotFound ? "" : nsText.substring(with: range)
            }
        }
    }

    private nonisolated static func parseDsGroceriesHtml(_ html: String) -> [SupermarketStore] {
        guard !html.isEmpty,
              let markersRaw = regexGroups(#"data-markers="([^"]+)""#, in: html).first?[1] else { return [] }
        let markersJson = markersRaw
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
        guard let markersData = markersJson.data(using: .utf8),
              let markers = (try? JSONSerialization.jsonObject(with: markersData)) as? [[String: Any]] else { return [] }
        var coordsById: [Int64: (lat: Double, lng: Double)] = [:]
        for marker in markers {
            guard let idDouble = anyDouble(marker["id"]),
                  let latLang = marker["latLang"] as? [String: Any],
                  let lat = anyDouble(latLang["lat"]),
                  let lng = anyDouble(latLang["lng"]) else { continue }
            coordsById[Int64(idDouble)] = (lat, lng)
        }
        guard coordsById.count >= 40 else { return [] }

        // 卡片起點位置（用 NSString range 切 chunk，同 regex 位置一致）
        let nsHtml = html as NSString
        guard let cardRegex = try? NSRegularExpression(pattern: #"data-post-id="(\d+)""#) else { return [] }
        let cardMatches = cardRegex.matches(in: html, range: NSRange(location: 0, length: nsHtml.length))
        var parsed: [SupermarketStore] = []
        for (index, match) in cardMatches.enumerated() {
            let idRange = match.range(at: 1)
            guard idRange.location != NSNotFound,
                  let postId = Int64(nsHtml.substring(with: idRange)),
                  let coord = coordsById[postId],
                  isInHKBounds(lat: coord.lat, lng: coord.lng) else { continue }
            let start = match.range.location
            let nextStart = index + 1 < cardMatches.count ? cardMatches[index + 1].range.location : nsHtml.length
            let end = min(nextStart, start + 12000, nsHtml.length)
            guard end > start else { continue }
            let chunk = nsHtml.substring(with: NSRange(location: start, length: end - start))
            let headings = regexGroups(#"elementor-heading-title[^>]*>([^<]+)</h2>"#, in: chunk)
                .map { $0[1].trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard let name = headings.first else { continue }
            let address = headings.count > 1 ? headings[1] : ""
            let plainText = chunk.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            let hours = regexGroups(#"\d{1,2}:\d{2}\s*-\s*\d{1,2}:\d{2}"#, in: plainText).first?[0]
                .replacingOccurrences(of: " ", with: "") ?? ""
            let phone = regexGroups(#"\d{4}\s?\d{4}"#, in: plainText).first?[0]
                .trimmingCharacters(in: .whitespaces) ?? ""
            parsed.append(SupermarketStore(
                id: "ds-\(postId)",
                brand: .dsGroceries,
                name: buildBranchTitle(baseName: "大生生活超市", branch: name),
                district: inferHKDistrict(lat: coord.lat, lng: coord.lng),
                address: address.isEmpty ? name : address,
                coordinate: CLLocationCoordinate2D(latitude: coord.lat, longitude: coord.lng),
                openingHours: hours.isEmpty ? nil : hours,
                phone: phone.isEmpty ? nil : phone
            ))
        }
        return parsed.count >= 40 ? parsed : []
    }

    private nonisolated static func fetchParknShopStores() async -> [SupermarketStore] {
        guard let url = URL(string: "https://api.pns.hk/api/v2/pnshk/stores?fields=FULL&pageSize=1000&lang=zh_HK") else { return [] }
        do {
            var req = URLRequest(url: url, timeoutInterval: 15.0)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
            req.setValue("zh-HK,zh-Hant;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
            req.setValue("https://www.pns.hk", forHTTPHeaderField: "Origin")
            req.setValue("https://www.pns.hk/", forHTTPHeaderField: "Referer")
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return []
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = root["stores"] as? [[String: Any]] else { return [] }

            var seenIDs = Set<String>()
            return list.compactMap { item in
                guard let name = (item["displayName"] as? String) ?? (item["name"] as? String),
                      let geo = item["geoPoint"] as? [String: Any],
                      let lat = (geo["latitude"] as? NSNumber)?.doubleValue ?? Double("\(geo["latitude"] ?? "")"),
                      let lng = (geo["longitude"] as? NSNumber)?.doubleValue ?? Double("\(geo["longitude"] ?? "")"),
                      isInHKBounds(lat: lat, lng: lng) else { return nil }

                let storeID = "pns-\(name)-\(String(format: "%.5f,%.5f", lat, lng))"
                guard seenIDs.insert(storeID).inserted else { return nil }

                let addressDict = item["address"] as? [String: Any]
                var addr = addressDict?["formattedAddress"] as? String ?? ""
                if addr.isEmpty {
                    let line1 = (addressDict?["line1"] as? String) ?? ""
                    let line2 = (addressDict?["line2"] as? String) ?? ""
                    addr = [line1, line2].filter { !$0.isEmpty }.joined(separator: " ")
                }
                let rawDistrict = (addressDict?["district"] as? String) ?? (addressDict?["town"] as? String)
                let district = (rawDistrict?.isEmpty == false ? rawDistrict! : inferHKDistrict(lat: lat, lng: lng))

                var hours: String? = nil
                if let opening = item["openingHours"] as? [String: Any],
                   let weekList = opening["weekDayOpeningList"] as? [[String: Any]],
                   let first = weekList.first {
                    let open = ((first["openingTime"] as? [String: Any])?["formattedHour"] as? String) ?? ""
                    let close = ((first["closingTime"] as? [String: Any])?["formattedHour"] as? String) ?? ""
                    if !open.isEmpty && !close.isEmpty {
                        hours = "\(open) - \(close)"
                    }
                }
                if hours == nil, let content = item["storeContent"] as? String, content.contains(":") {
                    hours = content
                }

                return SupermarketStore(
                    id: storeID,
                    brand: .parknshop,
                    name: name,
                    district: district,
                    address: addr,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    openingHours: hours,
                    phone: addressDict?["phone"] as? String
                )
            }
        } catch {
            return []
        }
    }

    private nonisolated static func isInHKBounds(lat: Double, lng: Double) -> Bool {
        (22.10...22.62).contains(lat) && (113.78...114.50).contains(lng)
    }

    private nonisolated static func fetchWellcomeGroupStores(isMarketPlace: Bool) async -> [SupermarketStore] {
        let origin = isMarketPlace ? "https://www.marketplacehk.com" : "https://www.wellcome.com.hk"
        let domainFlag = isMarketPlace ? "marketplace" : "wellcome"
        guard let initURL = URL(string: "\(origin)/api/terns/init"),
              let storesURL = URL(string: "\(origin)/api/index/storeLocator/location") else { return [] }

        // 1) 先 call init 攞 venderId / venderBrandId / dmTenantId（攞唔到就用 Android 版嘅預設值）
        var venderId = 5
        var venderBrandId = isMarketPlace ? 5 : 6
        var dmTenantId = isMarketPlace ? 0 : 15
        do {
            var initReq = URLRequest(url: initURL, timeoutInterval: 10.0)
            initReq.httpMethod = "POST"
            initReq.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            initReq.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
            initReq.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            initReq.setValue(domainFlag, forHTTPHeaderField: "domain-flag")
            initReq.setValue(origin, forHTTPHeaderField: "Origin")
            initReq.setValue("\(origin)/", forHTTPHeaderField: "Referer")
            initReq.httpBody = #"{"param":{},"comm":{}}"#.data(using: .utf8)
            let (initData, initResponse) = try await URLSession.shared.data(for: initReq)
            if let http = initResponse as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: initData) as? [String: Any],
               let dataDict = root["data"] as? [String: Any] {
                if let v = (dataDict["venderId"] as? NSNumber)?.intValue { venderId = v }
                if let v = (dataDict["venderBrandId"] as? NSNumber)?.intValue { venderBrandId = v }
                if let v = (dataDict["dmTenantId"] as? NSNumber)?.intValue { dmTenantId = v }
            }
        } catch {
            // init 失敗就用預設值繼續
        }

        // 2) POST 攞分店清單
        do {
            var req = URLRequest(url: storesURL, timeoutInterval: 15.0)
            req.httpMethod = "POST"
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
            req.setValue("zh-HK,zh-Hant;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.setValue(domainFlag, forHTTPHeaderField: "domain-flag")
            req.setValue(origin, forHTTPHeaderField: "Origin")
            req.setValue("\(origin)/zh-hant/store_locator", forHTTPHeaderField: "Referer")
            let payload = "{\"param\":{\"venderBrandId\":\(venderBrandId)},\"comm\":{\"venderId\":\(venderId),\"venderBrandId\":\(venderBrandId),\"dmTenantId\":\(dmTenantId)}}"
            req.httpBody = payload.data(using: .utf8)
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return []
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = root["data"] as? [[String: Any]] else { return [] }

            var seenIDs = Set<String>()
            return list.compactMap { item in
                guard let rawName = (item["storeName"] as? String) ?? (item["name"] as? String),
                      let lat = (item["latitude"] as? NSNumber)?.doubleValue ?? Double("\(item["latitude"] ?? "")") ?? Double("\(item["lat"] ?? "")"),
                      let lng = (item["longitude"] as? NSNumber)?.doubleValue ?? Double("\(item["longitude"] ?? "")") ?? Double("\(item["lng"] ?? "")"),
                      isInHKBounds(lat: lat, lng: lng) else { return nil }

                let prefix = isMarketPlace ? "Market Place" : "惠康超級市場"
                let name: String
                if rawName.contains("惠康") || rawName.localizedCaseInsensitiveContains("Market Place") || rawName.localizedCaseInsensitiveContains("3hreesixty") {
                    name = rawName
                } else {
                    name = "\(prefix)（\(rawName)）"
                }

                let storeID = (isMarketPlace ? "mp-" : "wlc-") + "\(rawName)-\(String(format: "%.5f,%.5f", lat, lng))"
                guard seenIDs.insert(storeID).inserted else { return nil }

                let rawDistrict = item["district"] as? String
                let district = (rawDistrict?.isEmpty == false ? rawDistrict! : inferHKDistrict(lat: lat, lng: lng))

                return SupermarketStore(
                    id: storeID,
                    brand: .wellcome,
                    name: name,
                    district: district,
                    address: (item["storeAddress"] as? String) ?? (item["address"] as? String) ?? "",
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    openingHours: item["openingHours"] as? String,
                    phone: (item["tel"] as? String) ?? (item["phone"] as? String)
                )
            }
        } catch {
            return []
        }
    }

    static func openInExternalMaps(store: SupermarketStore) {
        let lat = store.coordinate.latitude
        let lng = store.coordinate.longitude
        let encodedName = store.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "\(lat),\(lng)"

        if let googleURL = URL(string: "comgooglemaps://?q=\(encodedName)&center=\(lat),\(lng)&zoom=17"),
           UIApplication.shared.canOpenURL(googleURL) {
            UIApplication.shared.open(googleURL)
            return
        }

        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: store.coordinate))
        mapItem.name = store.name
        mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}

import Foundation
import CoreLocation
import MapKit
import UIKit
import Observation

enum StoreBrand: String, Codable {
    case parknshop = "百佳"
    case wellcome = "惠康"
}

struct SupermarketStore: Identifiable, Hashable {
    let id: String
    let brand: StoreBrand
    let name: String
    let district: String
    let address: String
    let coordinate: CLLocationCoordinate2D
    let openingHours: String?
    let phone: String?

    static func == (lhs: SupermarketStore, rhs: SupermarketStore) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@Observable
final class StoreLocatorService: NSObject, CLLocationManagerDelegate {
    var stores: [SupermarketStore] = []
    var userLocation: CLLocation?
    var isLoading = false

    private let locationManager = CLLocationManager()

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        self.stores = Self.baselineHKStores
    }

    func requestLocation() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        userLocation = locations.last
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { }

    func distanceMeters(to store: SupermarketStore) -> CLLocationDistance? {
        guard let userLocation else { return nil }
        return userLocation.distance(from: CLLocation(latitude: store.coordinate.latitude, longitude: store.coordinate.longitude))
    }

    func loadAllHKBranches(forceRefresh: Bool = false) async {
        if stores.isEmpty {
            await MainActor.run { self.stores = Self.baselineHKStores }
        }
        guard forceRefresh || stores.count <= Self.baselineHKStores.count else { return }
        await MainActor.run { isLoading = true }
        defer { Task { @MainActor in self.isLoading = false } }

        let loaded = await withTaskGroup(of: [SupermarketStore].self) { group in
            group.addTask { await self.fetchParknShopStores() }
            group.addTask { await self.fetchWellcomeStores(endpoint: "https://www.wellcome.com.hk/api/index/storeLocator/location") }
            group.addTask { await self.fetchWellcomeStores(endpoint: "https://www.marketplacehk.com/api/index/storeLocator/location") }
            group.addTask { await self.fetchOverpassHKStores() }

            var combined = Self.baselineHKStores
            for await batch in group {
                for item in batch {
                    let isDup = combined.contains {
                        abs($0.coordinate.latitude - item.coordinate.latitude) < 0.0008 &&
                        abs($0.coordinate.longitude - item.coordinate.longitude) < 0.0008 &&
                        $0.brand == item.brand
                    }
                    if !isDup { combined.append(item) }
                }
            }
            return combined
        }

        await MainActor.run {
            self.stores = loaded
        }
    }

    private func fetchOverpassHKStores() async -> [SupermarketStore] {
        guard let url = URL(string: "https://overpass-api.de/api/interpreter") else { return [] }
        let ql = #"[out:json][timeout:10];(node[shop=supermarket][name~"百佳|PARKnSHOP|TASTE|FUSION|惠康|Wellcome|Market Place",i](22.15,113.83,22.56,114.44);way[shop=supermarket][name~"百佳|PARKnSHOP|TASTE|FUSION|惠康|Wellcome|Market Place",i](22.15,113.83,22.56,114.44););out center 180;"#
        var req = URLRequest(url: url, timeoutInterval: 8.0)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("RememberBuy-iOS/1.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = ("data=" + (ql.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")).data(using: .utf8)
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let elements = root["elements"] as? [[String: Any]] else { return [] }
            return elements.compactMap { el in
                let tags = el["tags"] as? [String: Any] ?? [:]
                guard let name = (tags["name:zh"] as? String) ?? (tags["name"] as? String) else { return nil }
                let center = el["center"] as? [String: Any]
                guard let lat = (el["lat"] as? Double) ?? (center?["lat"] as? Double),
                      let lng = (el["lon"] as? Double) ?? (center?["lon"] as? Double) else { return nil }
                let lower = name.lowercased()
                let isPns = lower.contains("百佳") || lower.contains("parknshop") || lower.contains("taste") || lower.contains("fusion")
                let brand: StoreBrand = isPns ? .parknshop : .wellcome
                let district = (tags["addr:district"] as? String) ?? (tags["addr:suburb"] as? String) ?? "香港"
                let street = (tags["addr:street"] as? String) ?? ""
                let housenumber = (tags["addr:housenumber"] as? String) ?? ""
                let addr = "\(district) \(street)\(housenumber)".trimmingCharacters(in: .whitespaces)
                return SupermarketStore(
                    id: "osm-\(el["id"] ?? UUID().uuidString)",
                    brand: brand,
                    name: name,
                    district: district,
                    address: addr.isEmpty ? name : addr,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    openingHours: tags["opening_hours"] as? String,
                    phone: tags["phone"] as? String
                )
            }
        } catch {
            return []
        }
    }

    private static let baselineHKStores: [SupermarketStore] = [
        .init(id: "hk-1", brand: .parknshop, name: "百佳超級市場（上水廣場）", district: "北區 上水", address: "新界上水龍琛路39號上水廣場4樓", coordinate: .init(latitude: 22.5028, longitude: 114.1281), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-2", brand: .wellcome, name: "惠康超級市場（上水名都）", district: "北區 上水", address: "新界上水智昌路9號上水名都商場2樓", coordinate: .init(latitude: 22.5015, longitude: 114.1304), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-3", brand: .parknshop, name: "TASTE by PARKnSHOP（粉嶺名都）", district: "北區 粉嶺", address: "新界粉嶺車站路18號粉嶺名都廣場2樓", coordinate: .init(latitude: 22.4922, longitude: 114.1394), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-4", brand: .wellcome, name: "惠康超級市場（天水圍銀座）", district: "元朗區 天水圍", address: "新界天水圍天恩路12-18號+WOO嘉湖", coordinate: .init(latitude: 22.4576, longitude: 114.0036), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-5", brand: .parknshop, name: "百佳超級市場（天瑞商場）", district: "元朗區 天水圍", address: "新界天水圍天瑞邨天瑞商場1樓", coordinate: .init(latitude: 22.4547, longitude: 113.9987), openingHours: "08:00-22:00", phone: nil),
        .init(id: "hk-6", brand: .parknshop, name: "TASTE（元朗千色匯）", district: "元朗區 元朗", address: "新界元朗教育路1號千色匯B1層", coordinate: .init(latitude: 22.4437, longitude: 114.0273), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-7", brand: .wellcome, name: "惠康超級市場（元朗形點 YOHO）", district: "元朗區 元朗", address: "新界元朗朗日路9號形點I期", coordinate: .init(latitude: 22.4454, longitude: 114.0358), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-8", brand: .parknshop, name: "TASTE（屯門市廣場）", district: "屯門區 屯門", address: "新界屯門屯順街1號屯門市廣場2期2樓", coordinate: .init(latitude: 22.3929, longitude: 113.9765), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-9", brand: .wellcome, name: "惠康超級市場（屯門時代廣場）", district: "屯門區 屯門", address: "新界屯門屯合街2號時代廣場南翼", coordinate: .init(latitude: 22.3910, longitude: 113.9752), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-10", brand: .parknshop, name: "百佳超級市場（大埔超級城）", district: "大埔區 大埔", address: "新界大埔安邦路9號大埔超級城C區", coordinate: .init(latitude: 22.4513, longitude: 114.1695), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-11", brand: .wellcome, name: "惠康超級市場（大埔太和廣場）", district: "大埔區 大埔", address: "新界大埔太和路12號太和廣場東翼", coordinate: .init(latitude: 22.4508, longitude: 114.1610), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-12", brand: .parknshop, name: "TASTE（沙田好運中心）", district: "沙田區 沙田", address: "新界沙田橫壆街1-15號好運中心3樓", coordinate: .init(latitude: 22.3827, longitude: 114.1904), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-13", brand: .wellcome, name: "惠康超級市場（沙田新城市廣場）", district: "沙田區 沙田", address: "新界沙田沙田正街18號新城市廣場", coordinate: .init(latitude: 22.3814, longitude: 114.1883), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-14", brand: .parknshop, name: "百佳超級市場（馬鞍山廣場）", district: "沙田區 馬鞍山", address: "新界馬鞍山西沙路608號馬鞍山廣場3樓", coordinate: .init(latitude: 22.4244, longitude: 114.2319), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-15", brand: .wellcome, name: "惠康超級市場（新港城中心）", district: "沙田區 馬鞍山", address: "新界馬鞍山鞍祿街18號MOSTown 2樓", coordinate: .init(latitude: 22.4242, longitude: 114.2334), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-16", brand: .parknshop, name: "百佳超級市場（將軍澳廣場）", district: "西貢區 將軍澳", address: "新界將軍澳唐德街1號將軍澳廣場2樓", coordinate: .init(latitude: 22.3081, longitude: 114.2624), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-17", brand: .wellcome, name: "惠康超級市場（PopCorn / 寶琳）", district: "西貢區 將軍澳", address: "新界將軍澳欣景路8號新都城中心二期", coordinate: .init(latitude: 22.3228, longitude: 114.2582), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-18", brand: .parknshop, name: "TASTE（荃灣綠楊坊）", district: "荃灣區 荃灣", address: "新界荃灣蕙荃路22-66號綠楊坊1樓", coordinate: .init(latitude: 22.3736, longitude: 114.1190), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-19", brand: .wellcome, name: "惠康超級市場（荃灣千色匯）", district: "荃灣區 荃灣", address: "新界荃灣眾安街68號荃灣千色匯I期", coordinate: .init(latitude: 22.3712, longitude: 114.1180), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-20", brand: .parknshop, name: "百佳超級市場（旺角朗豪坊）", district: "油尖旺區 旺角", address: "九龍旺角亞皆老街8號朗豪坊地庫2層", coordinate: .init(latitude: 22.3182, longitude: 114.1686), openingHours: "08:30-23:00", phone: nil),
        .init(id: "hk-21", brand: .wellcome, name: "惠康超級市場（旺角彌敦道）", district: "油尖旺區 旺角", address: "九龍旺角彌敦道628號瓊華中心地庫", coordinate: .init(latitude: 22.3175, longitude: 114.1695), openingHours: "08:00-23:30", phone: nil),
        .init(id: "hk-22", brand: .parknshop, name: "TASTE（深水埗 V Walk）", district: "深水埗區 深水埗", address: "九龍深水埗深旺道28號V Walk 2樓", coordinate: .init(latitude: 22.3266, longitude: 114.1538), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-23", brand: .wellcome, name: "惠康超級市場（深水埗西九龍中心）", district: "深水埗區 深水埗", address: "九龍深水埗欽州街37K號西九龍中心", coordinate: .init(latitude: 22.3312, longitude: 114.1597), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-24", brand: .parknshop, name: "TASTE（九龍灣淘大商場）", district: "觀塘區 九龍灣", address: "九龍九龍灣牛頭角道77號淘大商場3期", coordinate: .init(latitude: 22.3247, longitude: 114.2162), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-25", brand: .wellcome, name: "惠康超級市場（九龍灣德福廣場）", district: "觀塘區 九龍灣", address: "九龍九龍灣偉業街33號德福廣場2期", coordinate: .init(latitude: 22.3227, longitude: 114.2134), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-26", brand: .parknshop, name: "FUSION（觀塘 apm）", district: "觀塘區 觀塘", address: "九龍觀塘觀塘道418號創紀之城五期 apm", coordinate: .init(latitude: 22.3122, longitude: 114.2252), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-27", brand: .wellcome, name: "惠康超級市場（觀塘裕民坊）", district: "觀塘區 觀塘", address: "九龍觀塘協和街33號裕民坊YM2", coordinate: .init(latitude: 22.3131, longitude: 114.2266), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-28", brand: .wellcome, name: "惠康超級市場（銅鑼灣記利佐治街）", district: "灣仔區 銅鑼灣", address: "香港銅鑼灣記利佐治街25-29號百德大廈地庫", coordinate: .init(latitude: 22.2804, longitude: 114.1856), openingHours: "24 小時營業", phone: nil),
        .init(id: "hk-29", brand: .parknshop, name: "FUSION（銅鑼灣禮頓中心）", district: "灣仔區 銅鑼灣", address: "香港銅鑼灣禮頓道77號禮頓中心地庫", coordinate: .init(latitude: 22.2775, longitude: 114.1835), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-30", brand: .parknshop, name: "FUSION（灣仔合和中心）", district: "灣仔區 灣仔", address: "香港灣仔皇后大道東183號合和中心", coordinate: .init(latitude: 22.2747, longitude: 114.1717), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-31", brand: .wellcome, name: "惠康超級市場（灣仔軒尼詩道）", district: "灣仔區 灣仔", address: "香港灣仔軒尼詩道288號英皇集團中心", coordinate: .init(latitude: 22.2777, longitude: 114.1782), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-32", brand: .parknshop, name: "FUSION（中環長江中心）", district: "中西區 中環", address: "香港中環皇后大道中2號長江集團中心B2", coordinate: .init(latitude: 22.2797, longitude: 114.1605), openingHours: "08:00-22:00", phone: nil),
        .init(id: "hk-33", brand: .wellcome, name: "Market Place by Jasons（中環威靈頓街）", district: "中西區 中環", address: "香港中環威靈頓街97號威利大廈地庫", coordinate: .init(latitude: 22.2830, longitude: 114.1544), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-34", brand: .parknshop, name: "百佳超級市場（北角和富中心）", district: "東區 北角", address: "香港北角和富道21-53號和富中心地庫", coordinate: .init(latitude: 22.2929, longitude: 114.1982), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-35", brand: .wellcome, name: "惠康超級市場（北角健威坊）", district: "東區 北角", address: "香港北角英皇道560號健威坊低層", coordinate: .init(latitude: 22.2916, longitude: 114.2036), openingHours: "08:00-23:00", phone: nil),
        .init(id: "hk-36", brand: .parknshop, name: "TASTE（東涌東薈城）", district: "離島區 東涌", address: "大嶼山東涌達東路20號東薈城名店倉B1", coordinate: .init(latitude: 22.2896, longitude: 113.9410), openingHours: "08:00-22:30", phone: nil),
        .init(id: "hk-37", brand: .wellcome, name: "惠康超級市場（東涌逸東商場）", district: "離島區 東涌", address: "大嶼山東涌逸東街8號逸東商場地下", coordinate: .init(latitude: 22.2818, longitude: 113.9362), openingHours: "07:30-23:00", phone: nil),
        .init(id: "hk-38", brand: .parknshop, name: "TASTE（尖沙咀 K11 / iSQUARE）", district: "油尖旺區 尖沙咀", address: "九龍尖沙咀彌敦道63號iSQUARE國際廣場LG層", coordinate: .init(latitude: 22.2966, longitude: 114.1720), openingHours: "08:30-22:30", phone: nil)
    ]

    private func fetchParknShopStores() async -> [SupermarketStore] {
        guard let url = URL(string: "https://api.pns.hk/api/v2/pnshk/stores?fields=FULL&pageSize=400&lang=zh_HK") else { return [] }
        do {
            var req = URLRequest(url: url, timeoutInterval: 6.0)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = root["stores"] as? [[String: Any]] else { return [] }
            return list.compactMap { item in
                guard let name = item["displayName"] as? String ?? item["name"] as? String,
                      let geo = item["geoPoint"] as? [String: Any],
                      let lat = geo["latitude"] as? Double,
                      let lng = geo["longitude"] as? Double else { return nil }
                let addr = (item["address"] as? [String: Any])?["formattedAddress"] as? String ?? ""
                let district = (item["address"] as? [String: Any])?["town"] as? String ?? "香港"
                return SupermarketStore(
                    id: "pns-\(name)-\(lat)",
                    brand: .parknshop,
                    name: name,
                    district: district,
                    address: addr,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    openingHours: nil,
                    phone: (item["address"] as? [String: Any])?["phone"] as? String
                )
            }
        } catch {
            return []
        }
    }

    private func fetchWellcomeStores(endpoint: String) async -> [SupermarketStore] {
        guard let url = URL(string: endpoint) else { return [] }
        do {
            var req = URLRequest(url: url, timeoutInterval: 6.0)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = root["data"] as? [[String: Any]] else { return [] }
            return list.compactMap { item in
                guard let name = item["storeName"] as? String,
                      let lat = Double("\(item["latitude"] ?? "")"),
                      let lng = Double("\(item["longitude"] ?? "")") else { return nil }
                return SupermarketStore(
                    id: "wlc-\(name)-\(lat)",
                    brand: .wellcome,
                    name: name,
                    district: (item["district"] as? String) ?? "香港",
                    address: (item["address"] as? String) ?? "",
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    openingHours: item["openingHours"] as? String,
                    phone: item["phone"] as? String
                )
            }
        } catch {
            return []
        }
    }

    @MainActor
    static func openInExternalMaps(store: SupermarketStore) {
        let lat = store.coordinate.latitude
        let lng = store.coordinate.longitude
        if let googleURL = URL(string: "comgooglemaps://?q=\(lat),\(lng)&center=\(lat),\(lng)"),
           UIApplication.shared.canOpenURL(googleURL) {
            UIApplication.shared.open(googleURL)
            return
        }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: store.coordinate))
        item.name = store.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}

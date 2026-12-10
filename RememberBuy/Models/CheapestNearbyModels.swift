import Foundation
import CoreLocation

/**
 * 「附近邊間最平」(v65, 由 Android v54.16 `CheapestNearby.kt` 移植)。
 *
 * 價錢只嚟自消委會 OPW 指數（每間連鎖店嘅網上價：惠康／百佳），由
 * `SupermarketPriceService.findBestOpwMatch` 提供。呢度唔寫入 Firestore，
 * 所以唔使改 schema／規則。
 *
 * 價錢係按連鎖店計，唔係按分店計 — 一行顯示分店名＋該連鎖店價錢＋該分店距離，
 * 分店本身永遠冇自己嘅價錢。
 */

struct ChainPrice: Hashable {
    let chain: StoreBrand
    let price: Double
    let isPromo: Bool
}

struct NearbyBranchOption: Hashable {
    let chain: StoreBrand
    let store: SupermarketStore?
    let price: Double
    let distanceMeters: Double?
    let isPromo: Bool
}

struct CheapestNearbyLine: Hashable {
    let chain: StoreBrand
    let price: Double
    let distanceMeters: Double?
    let isPromo: Bool
}

func normalizeCheapestName(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

func chainTitle(_ chain: StoreBrand, english: Bool) -> String {
    switch chain {
    case .parknshop: return english ? "PARKnSHOP" : "百佳"
    case .wellcome: return english ? "Wellcome" : "惠康"
    // v73 地圖五間（格價／最平仍然只計百佳惠康，呢度只係地圖標題）
    case .bestmart360: return english ? "Best Mart 360" : "優品360"
    case .store759: return english ? "759 Store" : "759阿信屋"
    case .jhc: return english ? "JHC" : "真好城"
    case .dsGroceries: return english ? "DS Groceries" : "大生"
    case .kaiBo: return english ? "Kai Bo" : "佳宝"
    // v84 地圖三間藥房（格價／最平仍然只計百佳惠康，呢度只係地圖標題）
    case .mannning: return english ? "Mannings" : "萬寧"
    case .watsons: return english ? "Watsons" : "屈臣氏"
    case .lungFung: return english ? "Lung Fung" : "龍豐"
    }
}

/// "$32"（整數）／"$32.5"（小數去尾零），同 Android `formatShortPrice` 一致。
func formatShortPrice(_ price: Double) -> String {
    var text = String(format: "%.2f", price)
    while text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    return "$" + text
}

/// 永遠用公里＋1 個小數，例如 "0.8km"（同 Android `formatKmDistance` 一致）。
func formatKmDistance(_ meters: Double) -> String {
    String(format: "%.1fkm", meters / 1000.0)
}

/// 地圖用嘅距離標籤（同 Android `formatDistanceLabel` 一致）：
/// 1000 米以下顯示米，否則顯示公里＋1 個小數。
func formatDistanceLabel(_ meters: Double, english: Bool) -> String {
    if meters < 1000.0 {
        let m = max(1, Int(meters))
        return english ? "\(m)m away" : "距離 \(m)m"
    }
    let km = String(format: "%.1f", meters / 1000.0)
    return english ? "\(km)km away" : "距離 \(km) 公里"
}

/**
 * 每間有價錢嘅連鎖店一行，按價錢由平到貴排。有定位嗰陣，每行帶該連鎖店
 * 最近分店＋距離；冇定位就只有連鎖店名＋價錢（store == nil，distance == nil）。
 */
func buildNearbyOptions(
    chainPrices: [ChainPrice],
    stores: [SupermarketStore],
    userLocation: CLLocation?
) -> [NearbyBranchOption] {
    chainPrices.map { chainPrice in
        var nearestStore: SupermarketStore? = nil
        var nearestDistance: Double? = nil
        if let userLocation {
            var best: (store: SupermarketStore, distance: Double)? = nil
            for store in stores where store.brand == chainPrice.chain {
                let d = userLocation.distance(from: CLLocation(
                    latitude: store.coordinate.latitude,
                    longitude: store.coordinate.longitude
                ))
                if best == nil || d < best!.distance {
                    best = (store, d)
                }
            }
            nearestStore = best?.store
            nearestDistance = best?.distance
        }
        return NearbyBranchOption(
            chain: chainPrice.chain,
            store: nearestStore,
            price: chainPrice.price,
            distanceMeters: nearestDistance,
            isPromo: chainPrice.isPromo
        )
    }.sorted { $0.price < $1.price }
}

func cheapestLineFor(_ options: [NearbyBranchOption]) -> CheapestNearbyLine? {
    guard let cheapest = options.min(by: { $0.price < $1.price }) else { return nil }
    return CheapestNearbyLine(
        chain: cheapest.chain,
        price: cheapest.price,
        distanceMeters: cheapest.distanceMeters,
        isPromo: cheapest.isPromo
    )
}

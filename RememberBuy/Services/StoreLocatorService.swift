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

    func loadAllHKBranches() async {
        guard stores.isEmpty else { return }
        await MainActor.run { isLoading = true }
        defer { Task { @MainActor in self.isLoading = false } }

        let loaded = await withTaskGroup(of: [SupermarketStore].self) { group in
            group.addTask { await self.fetchParknShopStores() }
            group.addTask { await self.fetchWellcomeStores(endpoint: "https://www.wellcome.com.hk/api/index/storeLocator/location") }
            group.addTask { await self.fetchWellcomeStores(endpoint: "https://www.marketplacehk.com/api/index/storeLocator/location") }

            var combined: [SupermarketStore] = []
            for await batch in group { combined.append(contentsOf: batch) }
            return combined
        }

        await MainActor.run {
            self.stores = loaded
        }
    }

    private func fetchParknShopStores() async -> [SupermarketStore] {
        guard let url = URL(string: "https://api.pns.hk/api/v2/pnshk/stores?fields=FULL&pageSize=400&lang=zh_HK") else { return [] }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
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
            let (data, _) = try await URLSession.shared.data(from: url)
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
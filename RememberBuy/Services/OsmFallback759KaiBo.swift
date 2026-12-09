import Foundation
import CoreLocation

/// v74 地圖後備快照（由 Android v54.30 移植）：759阿信屋 48 間＋佳宝 15 間
/// 分店座標，2026-12-09 由 OpenStreetMap 經 Overpass 取得。
/// 資料 © OpenStreetMap contributors，ODbL (https://www.openstreetmap.org/copyright)。
/// 759/佳宝係地圖七間入面唯一靠 OSM 嘅兩間；Overpass 經常排隊／超時，
/// 即時數據唔夠（759 <10 間或佳宝 <5 間）就用快照補齊（即時優先、去重），
/// 保證兩間永遠有顯示。快照直接寫入 Swift：project.yml 冇 resources 條目，
/// asset 檔唔保證入到 build，literal 最穩陣。
enum OsmFallback759KaiBo {
    static let snapshotDate = "2026-12-09"

    static let stores: [SupermarketStore] = [
        SupermarketStore(
            id: "osm_node_11655897470", brand: .kaiBo,
            name: "佳宝食品", district: "",
            address: "佳宝食品",
            coordinate: CLLocationCoordinate2D(latitude: 22.454328, longitude: 114.167964),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_12581415351", brand: .kaiBo,
            name: "佳宝食品超級市場 (Tin Hau)", district: "",
            address: "銀幕街 Ngan Mok Street 1號 0樓 Shop A號舖",
            coordinate: CLLocationCoordinate2D(latitude: 22.2835512, longitude: 114.1922144),
            openingHours: "Mo-Su 07:00-20:00", phone: nil),
        SupermarketStore(
            id: "osm_node_13076932513", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "佳宝食品超級市場",
            coordinate: CLLocationCoordinate2D(latitude: 22.2855755, longitude: 114.1367337),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_13411843634", brand: .kaiBo,
            name: "佳宝食品超級市場 (藍田新舖)", district: "",
            address: "啟田道 Kai Tin Road 47號 康田苑 Hong Tin Court 35-47/2號舖",
            coordinate: CLLocationCoordinate2D(latitude: 22.3079353, longitude: 114.234475),
            openingHours: "07:00-20:30", phone: nil),
        SupermarketStore(
            id: "osm_node_3491588553", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "佳宝食品超級市場",
            coordinate: CLLocationCoordinate2D(latitude: 22.3624269, longitude: 114.1141918),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4265737631", brand: .kaiBo,
            name: "佳寶食品超級市場", district: "",
            address: "佳寶食品超級市場",
            coordinate: CLLocationCoordinate2D(latitude: 22.2913697, longitude: 114.1979303),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4324754623", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "佳宝食品超級市場",
            coordinate: CLLocationCoordinate2D(latitude: 22.4475025, longitude: 114.1667491),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4437611803", brand: .kaiBo,
            name: "Kai Bo Supermarket", district: "",
            address: "0樓",
            coordinate: CLLocationCoordinate2D(latitude: 22.3842677, longitude: 113.9651636),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4860719150", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "佳宝食品超級市場",
            coordinate: CLLocationCoordinate2D(latitude: 22.3688227, longitude: 114.1154296),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_5151241127", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "春園街 Spring Garden Lane 20號",
            coordinate: CLLocationCoordinate2D(latitude: 22.2754526, longitude: 114.1727694),
            openingHours: "Mo-Su,PH 07:00-20:00", phone: "+852 26312769"),
        SupermarketStore(
            id: "osm_node_6821496612", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "佳宝食品超級市場",
            coordinate: CLLocationCoordinate2D(latitude: 22.2857112, longitude: 114.1426578),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_7364691730", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "青山公路－深井段 Castle Peak Road – Sham Tseng 38號",
            coordinate: CLLocationCoordinate2D(latitude: 22.367891, longitude: 114.0611182),
            openingHours: "Mo-Su 07:00-20:00", phone: nil),
        SupermarketStore(
            id: "osm_node_7528483978", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "佳宝食品超級市場",
            coordinate: CLLocationCoordinate2D(latitude: 22.4464407, longitude: 114.0279841),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_9701968002", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "佳宝食品超級市場",
            coordinate: CLLocationCoordinate2D(latitude: 22.4685741, longitude: 114.0007431),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_9789497960", brand: .kaiBo,
            name: "佳宝食品超級市場", district: "",
            address: "衙前塱道 Nga Tsin Long Road 62號",
            coordinate: CLLocationCoordinate2D(latitude: 22.3299566, longitude: 114.1894104),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_11090879394", brand: .store759,
            name: "759 store", district: "",
            address: "759 store",
            coordinate: CLLocationCoordinate2D(latitude: 22.5005731, longitude: 114.1456078),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_11158335965", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3361835, longitude: 114.1950529),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_11283391503", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3745998, longitude: 114.1777815),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_12009968053", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3908761, longitude: 113.9783411),
            openingHours: "Mo-Su 09:00-22:00", phone: "+852 3669 6866"),
        SupermarketStore(
            id: "osm_node_12110622738", brand: .store759,
            name: "759 阿信屋", district: "",
            address: "深井青山公路41-63號麗都大道地下 3號號",
            coordinate: CLLocationCoordinate2D(latitude: 22.3669569, longitude: 114.0594685),
            openingHours: "Mo-Su 09:00-22:00", phone: "36696849"),
        SupermarketStore(
            id: "osm_node_12176111003", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.376688, longitude: 114.1109505),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_12299975234", brand: .store759,
            name: "759阿信屋", district: "",
            address: "金碧樓 Kam Pik House 18號舖",
            coordinate: CLLocationCoordinate2D(latitude: 22.3353466, longitude: 114.2052548),
            openingHours: "11:00-21:00", phone: "+852 36696875"),
        SupermarketStore(
            id: "osm_node_12910308020", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.4527341, longitude: 114.1662817),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_12919104839", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3338102, longitude: 114.2090001),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_13639757224", brand: .store759,
            name: "759阿信屋", district: "",
            address: "船澳街 Dock Street 99R號",
            coordinate: CLLocationCoordinate2D(latitude: 22.305429, longitude: 114.1880286),
            openingHours: "Mo-Su 08:30-22:00", phone: "+852 3669 6994"),
        SupermarketStore(
            id: "osm_node_13704561369", brand: .store759,
            name: "759阿信屋", district: "",
            address: "石排灣道 Shek Pai Wan Road 71-73號 建安樓 Kian On House G樓 B & C號舖",
            coordinate: CLLocationCoordinate2D(latitude: 22.2493321, longitude: 114.1486229),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_13745289828", brand: .store759,
            name: "759阿信屋", district: "",
            address: "漢口道 Hankow Road 28號",
            coordinate: CLLocationCoordinate2D(latitude: 22.2974537, longitude: 114.1711783),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_13865049581", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.2858944, longitude: 114.1352505),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_14406005601", brand: .store759,
            name: "759 阿信屋", district: "",
            address: "恒柏道 0樓",
            coordinate: CLLocationCoordinate2D(latitude: 22.3391933, longitude: 114.1395105),
            openingHours: "Mo-Su 10:00-21:00", phone: "+852 3669 6883"),
        SupermarketStore(
            id: "osm_node_1705682820", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.28136, longitude: 114.22129),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_2424867504", brand: .store759,
            name: "759阿信屋", district: "",
            address: "福利街 Fuk Lee Street 8號 Metro Harbour Plaza",
            coordinate: CLLocationCoordinate2D(latitude: 22.3242606, longitude: 114.1614414),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_3664257766", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.2775989, longitude: 114.1760947),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4085148857", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3053114, longitude: 114.1855606),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4151792661", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3849099, longitude: 114.1987833),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4331951253", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.2809487, longitude: 114.2151595),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4332060190", brand: .store759,
            name: "759阿信屋", district: "",
            address: "1樓",
            coordinate: CLLocationCoordinate2D(latitude: 22.449604, longitude: 114.1690836),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4621024310", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.4469845, longitude: 114.1655908),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4648692591", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3319269, longitude: 114.2027353),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4848454855", brand: .store759,
            name: "759阿信屋", district: "",
            address: "英皇道 King's Road",
            coordinate: CLLocationCoordinate2D(latitude: 22.2893551, longitude: 114.2098261),
            openingHours: "Mo-Su 09:00-22:00", phone: nil),
        SupermarketStore(
            id: "osm_node_4856360562", brand: .store759,
            name: "759阿信屋", district: "",
            address: "窩仔街 Woh Chai Street",
            coordinate: CLLocationCoordinate2D(latitude: 22.3323429, longitude: 114.1674594),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4856508500", brand: .store759,
            name: "759 Store", district: "",
            address: "莊士敦道 Johnston Road",
            coordinate: CLLocationCoordinate2D(latitude: 22.2768372, longitude: 114.1705491),
            openingHours: "Mo-Su 09:00-22:00", phone: nil),
        SupermarketStore(
            id: "osm_node_4858507839", brand: .store759,
            name: "759阿信屋", district: "",
            address: "景光街 King Kwong Street",
            coordinate: CLLocationCoordinate2D(latitude: 22.2689662, longitude: 114.1846605),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4860761058", brand: .store759,
            name: "759", district: "",
            address: "英皇道 King's Road",
            coordinate: CLLocationCoordinate2D(latitude: 22.2916642, longitude: 114.2034643),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4862113242", brand: .store759,
            name: "759", district: "",
            address: "德輔道西 Des Voeux Road West",
            coordinate: CLLocationCoordinate2D(latitude: 22.2872421, longitude: 114.1375858),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4862193583", brand: .store759,
            name: "759阿信屋", district: "",
            address: "彌敦道 Nathan Road",
            coordinate: CLLocationCoordinate2D(latitude: 22.3260658, longitude: 114.1681764),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4862556858", brand: .store759,
            name: "759阿信屋", district: "",
            address: "皇后大道西 Queen's Road West",
            coordinate: CLLocationCoordinate2D(latitude: 22.2865696, longitude: 114.1384082),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4864648234", brand: .store759,
            name: "759阿信屋", district: "",
            address: "長沙灣道 Cheung Sha Wan Road",
            coordinate: CLLocationCoordinate2D(latitude: 22.3346274, longitude: 114.1568976),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_4865244900", brand: .store759,
            name: "759阿信屋", district: "",
            address: "保安道 Po On Road",
            coordinate: CLLocationCoordinate2D(latitude: 22.3378069, longitude: 114.1587903),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_5253313523", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3199974, longitude: 114.2319642),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_5660953535", brand: .store759,
            name: "759阿信屋", district: "",
            address: "彩霞道 Choi Ha Road",
            coordinate: CLLocationCoordinate2D(latitude: 22.3260591, longitude: 114.218157),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_5714812523", brand: .store759,
            name: "759阿信屋", district: "",
            address: "新康街 94號 0樓",
            coordinate: CLLocationCoordinate2D(latitude: 22.503509, longitude: 114.129271),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_5811365375", brand: .store759,
            name: "759阿信屋", district: "",
            address: "3樓",
            coordinate: CLLocationCoordinate2D(latitude: 22.4253799, longitude: 114.2319077),
            openingHours: "Mo-Su 09:00-22:00", phone: "+852 3669 6848"),
        SupermarketStore(
            id: "osm_node_6063296155", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3330754, longitude: 114.1711381),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_6266363574", brand: .store759,
            name: "759阿信屋 (梅窩銀河灣畔分店)", district: "",
            address: "759阿信屋 (梅窩銀河灣畔分店)",
            coordinate: CLLocationCoordinate2D(latitude: 22.2657395, longitude: 113.9974035),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_6356625994", brand: .store759,
            name: "759阿信屋 (洪水橋洪福邨分店)", district: "",
            address: "759阿信屋 (洪水橋洪福邨分店)",
            coordinate: CLLocationCoordinate2D(latitude: 22.4366144, longitude: 113.9981979),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_6925191226", brand: .store759,
            name: "759阿信屋", district: "",
            address: "屯貴路 Tuen Kwai Road 9號 1樓",
            coordinate: CLLocationCoordinate2D(latitude: 22.4136298, longitude: 113.9830071),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_7528679824", brand: .store759,
            name: "759阿信屋", district: "",
            address: "0樓",
            coordinate: CLLocationCoordinate2D(latitude: 22.2919101, longitude: 113.9436924),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_7949839702", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.3439747, longitude: 114.1072791),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_8295234393", brand: .store759,
            name: "759阿信屋", district: "",
            address: "天喜街 Tin Hei Street 9號 天慈商場地下5號舖號 0樓",
            coordinate: CLLocationCoordinate2D(latitude: 22.453159, longitude: 114.006859),
            openingHours: "Mo-Su 09:00-22:00", phone: "+852 3669 6749"),
        SupermarketStore(
            id: "osm_node_8374730157", brand: .store759,
            name: "759阿信屋", district: "",
            address: "大新街 Tai San Street 27-29號",
            coordinate: CLLocationCoordinate2D(latitude: 22.2065543, longitude: 114.0291013),
            openingHours: "Mo-Su,PH 10:00-20:00", phone: nil),
        SupermarketStore(
            id: "osm_node_9163915176", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.376923, longitude: 114.1724684),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_9467767867", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.4437366, longitude: 114.0296329),
            openingHours: nil, phone: nil),
        SupermarketStore(
            id: "osm_node_9592099752", brand: .store759,
            name: "759阿信屋", district: "",
            address: "759阿信屋",
            coordinate: CLLocationCoordinate2D(latitude: 22.4504708, longitude: 114.0523889),
            openingHours: nil, phone: nil),
    ]
}

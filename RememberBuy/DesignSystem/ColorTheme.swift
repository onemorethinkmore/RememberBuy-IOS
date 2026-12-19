import SwiftUI
import UIKit
import Observation

// MARK: - v72 暗黑模式 + 自訂主色 (port Android v54.26)

enum ThemeMode: String, CaseIterable {
    case system, light, dark
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    /// 8 個主色 (同 Android v54.26 一致)，第一個係預設珊瑚色
    static let accentOptions: [(nameZh: String, nameEn: String, hex: String)] = [
        ("珊瑚", "Coral", "#FF6B4A"),
        ("紅", "Red", "#E31837"),
        ("粉紅", "Pink", "#E84C8E"),
        ("紫", "Purple", "#8B5CF6"),
        ("藍", "Blue", "#005EB8"),
        ("綠", "Green", "#12B26B"),
        ("橙", "Orange", "#F08A17"),
        ("青", "Teal", "#12B5BC")
    ]

    var mode: ThemeMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "rb_theme_mode") }
    }
    var accentHex: String {
        didSet { UserDefaults.standard.set(accentHex, forKey: "rb_theme_accent_hex") }
    }
    var accentColor: Color { Color(hex: accentHex) }

    private init() {
        let savedMode = UserDefaults.standard.string(forKey: "rb_theme_mode") ?? ""
        self.mode = ThemeMode(rawValue: savedMode) ?? .system
        let savedAccent = UserDefaults.standard.string(forKey: "rb_theme_accent_hex") ?? ""
        self.accentHex = ThemeStore.accentOptions.contains { $0.hex == savedAccent }
            ? savedAccent : "#FF6B4A"
    }
}

extension UIColor {
    convenience init(rbHex: String) {
        let cleaned = rbHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        self.init(
            red: CGFloat((int >> 16) & 0xFF) / 255,
            green: CGFloat((int >> 8) & 0xFF) / 255,
            blue: CGFloat(int & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// 淺色／暗黑自動切換嘅 token 色 (跟 preferredColorScheme trait)
func rbDynamicColor(light: String, dark: String) -> Color {
    Color(uiColor: UIColor { trait in
        UIColor(rbHex: trait.userInterfaceStyle == .dark ? dark : light)
    })
}

enum RBColor {
    // MARK: - Surface & Canvas (v72: 淺色同之前一樣，暗黑跟 Android v54.26 調色)
    static let darkEspressoBg       = rbDynamicColor(light: "#FFFFFF", dark: "#12141A")
    static let darkCardSurface      = rbDynamicColor(light: "#FFFFFF", dark: "#1E222C")
    static let darkCardBg           = darkCardSurface
    static let darkCardElevated     = rbDynamicColor(light: "#F6F5F2", dark: "#262A34")
    static let darkWarmBorder       = rbDynamicColor(light: "#E5E0D8", dark: "#343A46")
    static let darkCardBorder       = darkWarmBorder
    /// 頂欄淡色版主色：跟自訂主色走 (淺色淡 tint，暗黑深 tint)
    static var lightPinkTopBar: Color {
        let accent = ThemeStore.shared.accentHex
        return Color(uiColor: UIColor { trait in
            UIColor(rbHex: accent).withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.32 : 0.18)
        })
    }
    static let inputLightGrayBorder = rbDynamicColor(light: "#B8C0CC", dark: "#4A5261")

    // MARK: - Typography
    static let warmIvoryText        = rbDynamicColor(light: "#1E242B", dark: "#F5F5F5")
    static let warmSandSubtext      = rbDynamicColor(light: "#5D6672", dark: "#A5AAB4")
    static let warmMutedHint        = rbDynamicColor(light: "#8B94A1", dark: "#7C828E")

    // MARK: - 淡色底紋 (v72 新增，取代寫死淺色 tint，暗黑有深色版)
    static let amberWash            = rbDynamicColor(light: "#FEF3C7", dark: "#3A2E14")
    static let amberWashText        = rbDynamicColor(light: "#92400E", dark: "#FBBF24")
    static let watchedRowWash       = rbDynamicColor(light: "#FFFBEB", dark: "#33290F")
    static let trendWash            = rbDynamicColor(light: "#FFF1E8", dark: "#33231A")
    static let orangeWash           = rbDynamicColor(light: "#FFF4EB", dark: "#33241A")
    static let orangeWashBorder     = rbDynamicColor(light: "#F2B880", dark: "#7A4A21")
    static let redWash              = rbDynamicColor(light: "#FFF5F5", dark: "#3A1D1D")
    static let roseWash             = rbDynamicColor(light: "#FFF1F2", dark: "#3A1E26")
    static let roseWashBorder       = rbDynamicColor(light: "#FECDD3", dark: "#7A3548")
    static let greenWash            = rbDynamicColor(light: "#F4FBF7", dark: "#16302A")
    static let greenWashStrong      = rbDynamicColor(light: "#DCFCE7", dark: "#14532D")
    static let blueWash             = rbDynamicColor(light: "#EEF6FF", dark: "#1B2A44")
    static let blueWashBorder       = rbDynamicColor(light: "#93C5FD", dark: "#2F4A7A")
    static let reviewWash           = rbDynamicColor(light: "#FFF4E0", dark: "#3A2E14")
    static let reviewWashText       = rbDynamicColor(light: "#B25E00", dark: "#F5B74D")
    static let neutralWash          = rbDynamicColor(light: "#E5E7EB", dark: "#2A2F3A")
    static let neutralWashText      = rbDynamicColor(light: "#6B7280", dark: "#A5AAB4")
    static let disabledWash         = rbDynamicColor(light: "#DFDFDF", dark: "#343A46")
    static let chartGrid            = rbDynamicColor(light: "#E5E0D8", dark: "#343A46")

    // MARK: - Primary & Mandatory Close/Cancel Buttons
    /// 主色 (v72 自訂，預設珊瑚 #FF6B4A)：主要按鈕 + 頂欄
    static var coralCTA: Color { ThemeStore.shared.accentColor }
    static let vividRedCTA          = Color(hex: "#EF2B2B")
    static let darkButtonNeutral    = Color(hex: "#1BCBF2")
    static let closeCancelButtonBg  = Color(hex: "#4B5563") // Mandatory for ALL Close/Cancel & X buttons
    static let onCloseCancelButton  = Color(hex: "#FFFFFF")
    /// 青色 neutral 掣上面嘅字：兩種模式都係深色 (v72)
    static let onDarkButtonNeutral  = Color(hex: "#1E242B")

    // MARK: - Semantic & Store Stamps
    static let burntTerracotta      = Color(hex: "#E55B34")
    static let emeraldSolid         = Color(hex: "#18B26B")
    static let oceanBlueSolid       = Color(hex: "#1F8FEB")
    static let crimsonSolid         = Color(hex: "#EF4A43")
    static let plumSolid            = Color(hex: "#8B5CF6")
    static let amberSolid           = Color(hex: "#F08A17")
    static let stampRose            = Color(hex: "#EB4D46") // Wellcome / AI Scan
    static let stampIndigo          = Color(hex: "#1F8FEB") // ParknShop / Barcode
    static let stampMatcha          = Color(hex: "#16A35E") // Purchased / Savings
    static let stampApricot         = Color(hex: "#EC7A12") // Promo / Price Monitor
    static let parknshopBlue        = Color(hex: "#005EB8") // 百佳 (v68 走勢圖藍線)
    static let wellcomeRed          = Color(hex: "#E31837") // 惠康 (v68 走勢圖紅線)
    // v73 地圖五間商店（同 Android v54.27 一致，兩種模式都係實色）
    static let bestMartGreen        = Color(hex: "#00A651") // 優品360
    static let store759Blue         = Color(hex: "#005BAC") // 759阿信屋
    static let jhcSky               = Color(hex: "#1F8FEB") // 真好城
    static let dsPurple             = Color(hex: "#8B5CF6") // 大生
    static let kaiBoPink            = Color(hex: "#E84C8E") // 佳宝
    static let manningsOrange       = Color(hex: "#FF8300") // 萬寧 (v84 地圖藥房)
    static let watsonsTeal          = Color(hex: "#00A0B0") // 屈臣氏 (v84 地圖藥房)
    static let lungFungRed          = Color(hex: "#C8102E") // 龍豐 (v84 地圖藥房)
    static let purchasedGrey        = Color(hex: "#868E96") // v94 已購買全灰（Android v54.56）
}

struct CategoryColorSet: Hashable {
    let accent: Color
    let solidDeep: Color
    let border: Color
    let sfSymbol: String
}

enum CategoryPalette {
    static var builtIn: [String: CategoryColorSet] { [
        "全部":     .init(accent: ThemeStore.shared.accentColor, solidDeep: Color(hex: "#E55B34"), border: Color(hex: "#FF937A"), sfSymbol: "square.grid.2x2.fill"),
        "蔬菜":     .init(accent: Color(hex: "#16BA6D"), solidDeep: Color(hex: "#20A165"), border: Color(hex: "#47D994"), sfSymbol: "leaf.fill"),
        "生果":     .init(accent: Color(hex: "#74C217"), solidDeep: Color(hex: "#61A612"), border: Color(hex: "#9BE048"), sfSymbol: "apple.logo"),
        "肉品":     .init(accent: Color(hex: "#F44E45"), solidDeep: Color(hex: "#E0524A"), border: Color(hex: "#FF7D75"), sfSymbol: "fork.knife"),
        "海鮮":     .init(accent: Color(hex: "#0099CC"), solidDeep: Color(hex: "#0284B2"), border: Color(hex: "#3EC4F0"), sfSymbol: "fish.fill"),
        "飲料":     .init(accent: Color(hex: "#FF8A1F"), solidDeep: Color(hex: "#EB7D1C"), border: Color(hex: "#FFA854"), sfSymbol: "cup.and.saucer.fill"),
        "零食":     .init(accent: Color(hex: "#D946EF"), solidDeep: Color(hex: "#C026D3"), border: Color(hex: "#EC7DFC"), sfSymbol: "birthday.cake.fill"),
        "乾貨":     .init(accent: Color(hex: "#E59E12"), solidDeep: Color(hex: "#D18E14"), border: Color(hex: "#F7BC45"), sfSymbol: "archivebox.fill"),
        "調味料":   .init(accent: Color(hex: "#8B5CF6"), solidDeep: Color(hex: "#7A4CE0"), border: Color(hex: "#A782FA"), sfSymbol: "drop.fill"),
        "日常用品": .init(accent: Color(hex: "#1F8FEB"), solidDeep: Color(hex: "#247FD1"), border: Color(hex: "#57AFF7"), sfSymbol: "sparkles"),
        "冷凍":     .init(accent: Color(hex: "#12B5BC"), solidDeep: Color(hex: "#169EA3"), border: Color(hex: "#45D4DB"), sfSymbol: "snowflake"),
        "其他":     .init(accent: Color(hex: "#E84C8E"), solidDeep: Color(hex: "#D1417E"), border: Color(hex: "#F577AC"), sfSymbol: "tag.fill")
    ] }

    static let customIconSFSymbols: [String: String] = [
        "bookmark": "bookmark.fill", "star": "star.fill", "heart": "heart.fill",
        "leaf": "leaf.fill", "apple": "apple.logo", "fish": "fish.fill",
        "utensils": "fork.knife", "coffee": "cup.and.saucer.fill", "cookie": "birthday.cake.fill",
        "flame": "flame.fill", "snowflake": "snowflake", "spray_can": "sparkles",
        "home": "house.fill", "paw": "pawprint.fill", "baby": "figure.and.child.holdinghands",
        "gift": "gift.fill", "pill": "pills.fill", "shirt": "tshirt.fill",
        "package": "shippingbox.fill", "cart": "cart.fill", "tag": "tag.fill"
    ]

    static func sanitizeCategory(_ raw: String) -> String {
        let trimmed = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        switch trimmed {
        case "", "全部", "其它": return "其他"
        case "蔬果生鮮", "生鮮": return "蔬菜"
        case "肉品海鮮": return "肉品"
        case "飲料零食": return "飲料"
        case "糧食乾貨": return "乾貨"
        case "日用品": return "日常用品"
        case "冷凍食品": return "冷凍"
        default: return trimmed
        }
    }

    private static let customCycleKeys = ["飲料", "零食", "乾貨", "調味料", "冷凍", "海鮮", "生果"]

    static func colors(for category: String) -> CategoryColorSet {
        let normalized = sanitizeCategory(category)
        if let match = builtIn[normalized] { return match }
        let hash = abs(normalized.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) })
        let key = customCycleKeys[hash % customCycleKeys.count]
        return builtIn[key] ?? builtIn["其他"]!
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b, a) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF, 255)
        case 8:
            (a, r, g, b) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (255, 255, 255, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    init(hex: UInt, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}
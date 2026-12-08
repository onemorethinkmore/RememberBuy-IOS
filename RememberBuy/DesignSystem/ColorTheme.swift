import SwiftUI

enum RBColor {
    // MARK: - Surface & Canvas (1:1 Android Color.kt)
    static let darkEspressoBg       = Color(hex: "#FFFFFF")
    static let darkCardSurface      = Color(hex: "#FFFFFF")
    static let darkCardBg           = darkCardSurface
    static let darkCardElevated     = Color(hex: "#F6F5F2")
    static let darkWarmBorder       = Color(hex: "#E5E0D8")
    static let darkCardBorder       = darkWarmBorder
    static let lightPinkTopBar      = Color(hex: "#FFDFE9")
    static let inputLightGrayBorder = Color(hex: "#B8C0CC")

    // MARK: - Typography
    static let warmIvoryText        = Color(hex: "#1E242B")
    static let warmSandSubtext      = Color(hex: "#5D6672")
    static let warmMutedHint        = Color(hex: "#8B94A1")

    // MARK: - Primary & Mandatory Close/Cancel Buttons
    static let coralCTA             = Color(hex: "#FF6B4A")
    static let vividRedCTA          = Color(hex: "#EF2B2B")
    static let darkButtonNeutral    = Color(hex: "#1BCBF2")
    static let closeCancelButtonBg  = Color(hex: "#4B5563") // Mandatory for ALL Close/Cancel & X buttons
    static let onCloseCancelButton  = Color(hex: "#FFFFFF")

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
}

struct CategoryColorSet: Hashable {
    let accent: Color
    let solidDeep: Color
    let border: Color
    let sfSymbol: String
}

enum CategoryPalette {
    static let builtIn: [String: CategoryColorSet] = [
        "全部":     .init(accent: Color(hex: "#FF6B4A"), solidDeep: Color(hex: "#E55B34"), border: Color(hex: "#FF937A"), sfSymbol: "square.grid.2x2.fill"),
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
    ]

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
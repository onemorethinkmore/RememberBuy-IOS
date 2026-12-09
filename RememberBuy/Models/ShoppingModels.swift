import Foundation
import FirebaseFirestore

struct ShoppingList: Identifiable, Codable, Hashable {
    @DocumentID var id: String?
    var userId: String
    var name: String
    var colorHex: String
    var iconName: String
    var budget: Double?
    var createdAt: Date?
    var updatedAt: Date?
}

struct ShoppingItem: Identifiable, Codable, Hashable {
    @DocumentID var id: String?
    var userId: String
    var listId: String
    var name: String
    var category: String
    var quantity: Int
    var unit: String?
    var price: Double?
    var isPurchased: Bool
    var notes: String?
    var storeName: String? = nil
    var expiryDate: Date?
    var updatedByUid: String?
    var updatedByName: String?
    var createdAt: Date?
    var updatedAt: Date?
}

/// 店舖標籤（名稱＋代表色），商品卡片會用代表色做標籤底色
struct StoreTag: Identifiable, Codable, Hashable {
    var id: String { name }
    var name: String
    var colorHex: String

    /// v70 顯示色（Android v54.24）：百佳藍／惠康紅。
    /// 舊版存低嘅預設色（百佳紅 #E31837／惠康橙 #FF7A00）顯示時自動轉新色，
    /// 唔改寫儲存資料；用戶自己揀過嘅其他顏色照舊尊重。
    var displayColorHex: String {
        let hex = colorHex.uppercased()
        if name == "百佳", hex == "#E31837" { return "#005EB8" }
        if name == "惠康", hex == "#FF7A00" { return "#E31837" }
        return colorHex
    }

    static let defaults: [StoreTag] = [
        StoreTag(name: "百佳", colorHex: "#005EB8"),
        StoreTag(name: "惠康", colorHex: "#E31837"),
        StoreTag(name: "優品360", colorHex: "#00A651"),
        StoreTag(name: "759阿信屋", colorHex: "#005BAC"),
        StoreTag(name: "大生", colorHex: "#8B5CF6"),
        StoreTag(name: "佳宝", colorHex: "#E84C8E"),
        StoreTag(name: "真好城", colorHex: "#1F8FEB")
    ]

    /// 管理頁可揀嘅代表色
    static let colorChoices = ["#005EB8", "#E31837", "#FF7A00", "#F5A623", "#00A651", "#12B5BC", "#005BAC", "#1F8FEB", "#8B5CF6", "#E84C8E", "#868E96"]
}

struct StorageItem: Identifiable, Codable, Hashable {
    var id: String?
    var userId: String
    var name: String
    var category: String
    var quantity: Int
    var unit: String?
    var notes: String?
    var createdAt: Date?
    var updatedAt: Date?
}

struct PriceWatch: Identifiable, Codable, Hashable {
    var id: String?
    var userId: String
    var productName: String
    var searchKeyword: String
    var itemCode: String?
    var targetPrice: Double?
    var notifyOnPromo: Bool
    var notifyOnPriceDrop: Bool
    var hasActivePromo: Bool
    var hasPriceDrop: Bool
    var isUnreadAlert: Bool
    var lastWellcomePrice: Double?
    var lastWellcomeOffer: String?
    var lastParknshopPrice: Double?
    var lastParknshopOffer: String?
    var lastLowestPrice: Double?
    var lastBestStore: String?
    var baselinePrice: Double?
    var alertSummary: String?
    var lastAlertSignature: String?
    var imageUrl: String?
    var lastCheckedAtMillis: Int64
    var lastAlertedAtMillis: Int64
    var createdAt: Date?
    var updatedAt: Date?
}

struct SharedList: Identifiable, Codable, Hashable {
    var id: String?
    var ownerId: String
    var ownerName: String
    var name: String
    var colorHex: String
    var iconName: String
    var budget: Double?
    var inviteCode: String // 4 位數字（新碼）或 6–12 位英數字（舊碼仍有效）；規則兩種都接受
    var memberUids: [String] // 1..20 members（已解除時 = 尚未處理嘅成員）
    var joinCodeAttempt: String?
    var createdAt: Date?
    var updatedAt: Date?
    // 解散流程（v54）：建立者解散時唔即刻刪文件，改為標記 dissolved，
    // 商品保留喺雲端俾成員儲存副本；舊文件冇呢啲欄位 = active。
    var status: String? = nil // nil / "active" / "dissolved"
    var dissolvedAt: Date? = nil
    var dissolvedBy: String? = nil

    var isDissolved: Bool { status == "dissolved" }
}

/// 協作成員退出通知（sharedLists/{id}/notices）：建立者下次開 App 會見到
struct SharedListNotice: Identifiable, Codable, Hashable {
    @DocumentID var id: String?
    var type: String // "memberLeft"
    var uid: String
    var name: String
    var createdAt: Date?
}

struct SharedListMember: Identifiable, Codable, Hashable {
    @DocumentID var id: String?
    var uid: String
    var displayName: String
    var role: String // "owner" | "editor"
    var joinedAt: Date?
}

struct CustomCategory: Identifiable, Codable, Hashable {
    var id: String { name }
    var name: String
    var sfSymbol: String
}

struct QuickPresetItem: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var category: String
    var unit: String
    var defaultPrice: Double?
    var emoji: String? = nil
}

// MARK: - Cross-Platform Backup Schema (100% compatible with Android v54.0)

struct ShoppingBackupPayload: Codable {
    var version: Int = 1
    var app: String = "SmartShoppingList"
    var exportedAt: Int64
    var userId: String
    var userEmail: String
    var totalLists: Int
    var totalItems: Int
    var lists: [BackupListDTO]
    var items: [BackupItemDTO]

    struct BackupListDTO: Codable {
        var id: String
        var name: String
        var colorHex: String
        var iconName: String
        var budget: Double?
    }

    struct BackupItemDTO: Codable {
        var id: String
        var listId: String
        var name: String
        var category: String
        var quantity: Int
        var unit: String?
        var price: Double?
        var isPurchased: Bool
        var notes: String?
        var expiryDateMillis: Int64?
    }
}
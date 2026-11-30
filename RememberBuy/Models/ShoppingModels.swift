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
    var expiryDate: Date?
    var updatedByUid: String?
    var updatedByName: String?
    var createdAt: Date?
    var updatedAt: Date?
}

struct StorageItem: Identifiable, Codable, Hashable {
    @DocumentID var id: String?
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
    @DocumentID var id: String?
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
    @DocumentID var id: String?
    var ownerId: String
    var ownerName: String
    var name: String
    var colorHex: String
    var iconName: String
    var budget: Double?
    var inviteCode: String // Must match ^[A-Z0-9]{6,12}$
    var memberUids: [String] // 1..20 members
    var joinCodeAttempt: String?
    var createdAt: Date?
    var updatedAt: Date?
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
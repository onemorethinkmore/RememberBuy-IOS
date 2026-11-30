import Foundation
import Observation
import FirebaseAuth

enum ItemFilterMode: String, CaseIterable {
    case all = "全部"
    case pending = "待買"
    case purchased = "已買"
}

@Observable
@MainActor
final class ShoppingViewModel {
    var lists: [ShoppingList] = []
    var activeListId: String = ""
    var items: [ShoppingItem] = []
    var storageItems: [StorageItem] = []
    var priceWatches: [PriceWatch] = []
    var sharedLists: [SharedList] = []
    var customCategories: [CustomCategory] = []
    var quickPresets: [QuickPresetItem] = []

    var filterMode: ItemFilterMode = .all
    var selectedCategory: String = "全部"
    var collapsedCategories: Set<String> = []
    var searchQuery: String = ""
    var currentUserEmail: String = "本機離線訪客"
    var isSignedIn: Bool = false

    private let firestore = FirestoreService()
    private let guestFileURL = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("rememberbuy_guest_backup.json")

    var activeList: ShoppingList? {
        lists.first { $0.id == activeListId } ?? lists.first
    }

    var activeItems: [ShoppingItem] {
        items.filter { item in
            guard item.listId == activeList?.id else { return false }
            switch filterMode {
            case .all: break
            case .pending: if item.isPurchased { return false }
            case .purchased: if !item.isPurchased { return false }
            }
            if selectedCategory != "全部", item.category != selectedCategory {
                return false
            }
            return true
        }
    }

    var groupedItems: [(category: String, items: [ShoppingItem])] {
        let grouped = Dictionary(grouping: activeItems) { $0.category }
        return grouped.keys.sorted().map { ($0, grouped[$0] ?? []) }
    }

    var totalBudgetUsed: Double {
        items
            .filter { $0.listId == activeList?.id }
            .reduce(0) { $0 + (($1.price ?? 0) * Double($1.quantity)) }
    }

    var purchasedCount: Int {
        items.filter { $0.listId == activeList?.id && $0.isPurchased }.count
    }

    var totalCount: Int {
        items.filter { $0.listId == activeList?.id }.count
    }

    func bootstrap() async {
        loadGuestFallback()
        if let user = firestore.currentUser {
            isSignedIn = true
            currentUserEmail = user.email ?? "Google 帳戶"
        }
    }

    func togglePurchased(_ item: ShoppingItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isPurchased.toggle()
        saveGuestSnapshot()
        if let uid = firestore.currentUser?.uid {
            let updated = items[idx]
            Task { try? await firestore.upsertItem(updated, userId: uid) }
        }
    }

    func addItem(
        name: String,
        category: String = "其他",
        quantity: Int = 1,
        unit: String = "個",
        price: Double? = nil,
        notes: String? = nil,
        isPurchased: Bool = false,
        createdAt: Date = Date(),
        expiryDate: Date? = nil,
        targetListIds: [String]? = nil
    ) {
        let targets = (targetListIds?.isEmpty == false ? targetListIds! : [activeList?.id].compactMap { $0 })
        guard !targets.isEmpty else { return }
        for targetListId in targets {
            let newItem = ShoppingItem(
                id: UUID().uuidString,
                userId: firestore.currentUser?.uid ?? "guest_user",
                listId: targetListId,
                name: name,
                category: category,
                quantity: max(1, quantity),
                unit: unit,
                price: price,
                isPurchased: isPurchased,
                notes: notes,
                expiryDate: expiryDate,
                createdAt: createdAt,
                updatedAt: Date()
            )
            items.insert(newItem, at: 0)
            if let uid = firestore.currentUser?.uid {
                Task { _ = try? await firestore.upsertItem(newItem, userId: uid) }
            }
        }
        saveGuestSnapshot()
    }

    func moveStorageItemToShoppingList(_ storage: StorageItem) {
        addItem(name: storage.name, category: storage.category, quantity: max(1, storage.quantity), unit: storage.unit ?? "個")
    }

    func addStorageItem(name: String, category: String, quantity: Int, unit: String, notes: String? = nil) {
        let item = StorageItem(
            id: UUID().uuidString,
            userId: firestore.currentUser?.uid ?? "guest_user",
            name: name,
            category: category,
            quantity: max(0, quantity),
            unit: unit,
            notes: notes,
            createdAt: Date(),
            updatedAt: Date()
        )
        storageItems.insert(item, at: 0)
    }

    func adjustStorageQuantity(_ storage: StorageItem, delta: Int) {
        guard let idx = storageItems.firstIndex(where: { $0.id == storage.id }) else { return }
        storageItems[idx].quantity = max(0, storageItems[idx].quantity + delta)
        storageItems[idx].updatedAt = Date()
    }

    func deleteStorageItem(_ id: String?) {
        guard let id else { return }
        storageItems.removeAll { $0.id == id }
    }

    func toggleCategoryCollapse(_ category: String) {
        if collapsedCategories.contains(category) {
            collapsedCategories.remove(category)
        } else {
            collapsedCategories.insert(category)
        }
    }

    func clearPurchasedInActiveList() {
        guard let targetListId = activeList?.id else { return }
        items.removeAll { $0.listId == targetListId && $0.isPurchased }
        saveGuestSnapshot()
    }

    func deleteActiveList() {
        guard lists.count > 1, let targetListId = activeList?.id else { return }
        lists.removeAll { $0.id == targetListId }
        items.removeAll { $0.listId == targetListId }
        activeListId = lists.first?.id ?? ""
        saveGuestSnapshot()
    }

    func updateActiveList(name: String, budget: Double) {
        guard let idx = lists.firstIndex(where: { $0.id == activeList?.id }) else { return }
        lists[idx].name = name
        lists[idx].budget = budget
        saveGuestSnapshot()
    }

    private func loadGuestFallback() {
        if let data = try? Data(contentsOf: guestFileURL),
           let payload = try? BackupManager.decodePayload(from: data) {
            self.lists = payload.lists.map {
                ShoppingList(id: $0.id, userId: payload.userId, name: $0.name, colorHex: $0.colorHex, iconName: $0.iconName, budget: $0.budget)
            }
            self.items = payload.items.map {
                ShoppingItem(
                    id: $0.id,
                    userId: payload.userId,
                    listId: $0.listId,
                    name: $0.name,
                    category: $0.category,
                    quantity: $0.quantity,
                    unit: $0.unit,
                    price: $0.price,
                    isPurchased: $0.isPurchased,
                    notes: $0.notes,
                    expiryDate: $0.expiryDateMillis.map { Date(timeIntervalSince1970: Double($0) / 1000) }
                )
            }
            self.activeListId = lists.first?.id ?? ""
        } else {
            let defaultList = ShoppingList(id: "default-hk", userId: "guest_user", name: "日常買餸清單", colorHex: "#FF6B4A", iconName: "cart.fill", budget: 600)
            self.lists = [defaultList]
            self.activeListId = defaultList.id ?? ""
        }
    }

    func saveGuestSnapshot() {
        let payload = BackupManager.buildPayload(
            lists: lists,
            items: items,
            userId: firestore.currentUser?.uid ?? "guest_user",
            userEmail: currentUserEmail
        )
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: guestFileURL)
        }
    }
}
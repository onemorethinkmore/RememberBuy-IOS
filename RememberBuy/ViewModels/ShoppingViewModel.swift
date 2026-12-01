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
    private let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var guestFileURL: URL { docsDir.appendingPathComponent("rememberbuy_guest_backup.json") }
    private var watchesFileURL: URL { docsDir.appendingPathComponent("rb_price_watches.json") }
    private var sharedFileURL: URL { docsDir.appendingPathComponent("rb_shared_lists.json") }
    private var storageFileURL: URL { docsDir.appendingPathComponent("rb_storage_items.json") }
    private var presetsFileURL: URL { docsDir.appendingPathComponent("rb_quick_presets.json") }
    private var categoriesFileURL: URL { docsDir.appendingPathComponent("rb_custom_categories.json") }

    private let presetsDefaultsKey = "rb_quick_presets_v1"
    private let watchesDefaultsKey = "rb_price_watches_v1"
    private let categoriesDefaultsKey = "rb_custom_categories_v1"
    private let sharedDefaultsKey = "rb_shared_lists_v1"
    private let storageDefaultsKey = "rb_storage_items_v1"

    init() {
        loadGuestFallback()
        loadAuxLocalStores()
    }

    static let defaultHKPresets: [QuickPresetItem] = [
        .init(id: "preset-1", name: "菜心", category: "蔬菜", unit: "斤", defaultPrice: 14),
        .init(id: "preset-2", name: "唐生菜", category: "蔬菜", unit: "個", defaultPrice: 10),
        .init(id: "preset-3", name: "番茄", category: "蔬菜", unit: "磅", defaultPrice: 15),
        .init(id: "preset-4", name: "富士蘋果", category: "生果", unit: "個", defaultPrice: 28),
        .init(id: "preset-5", name: "香蕉", category: "生果", unit: "排", defaultPrice: 16),
        .init(id: "preset-6", name: "鮮雞蛋", category: "肉品", unit: "盒", defaultPrice: 25),
        .init(id: "preset-7", name: "急凍中雞翼", category: "冷凍", unit: "磅", defaultPrice: 34),
        .init(id: "preset-8", name: "瘦肉 / 豬扒", category: "肉品", unit: "斤", defaultPrice: 48),
        .init(id: "preset-9", name: "三文魚柳", category: "海鮮", unit: "份", defaultPrice: 68),
        .init(id: "preset-10", name: "海蝦", category: "海鮮", unit: "斤", defaultPrice: 78),
        .init(id: "preset-11", name: "維記鮮牛奶", category: "飲料", unit: "盒", defaultPrice: 25),
        .init(id: "preset-12", name: "維他檸檬茶 6包裝", category: "飲料", unit: "排", defaultPrice: 19),
        .init(id: "preset-13", name: "可口可樂 8罐裝", category: "飲料", unit: "排", defaultPrice: 33),
        .init(id: "preset-14", name: "益力多 5支裝", category: "飲料", unit: "排", defaultPrice: 15),
        .init(id: "preset-15", name: "方包 / 吐司", category: "零食", unit: "袋", defaultPrice: 18),
        .init(id: "preset-16", name: "出前一丁 5包裝", category: "乾貨", unit: "袋", defaultPrice: 22),
        .init(id: "preset-17", name: "金象頂上茉莉香米 5kg", category: "乾貨", unit: "包", defaultPrice: 67),
        .init(id: "preset-18", name: "李錦記頭抽", category: "調味料", unit: "瓶", defaultPrice: 24),
        .init(id: "preset-19", name: "花生油 900ml", category: "調味料", unit: "瓶", defaultPrice: 38),
        .init(id: "preset-20", name: "Tempo 盒裝面紙", category: "日常用品", unit: "排", defaultPrice: 27),
        .init(id: "preset-21", name: "捲裝廁紙 10卷", category: "日常用品", unit: "袋", defaultPrice: 35),
        .init(id: "preset-22", name: "洗潔精", category: "日常用品", unit: "瓶", defaultPrice: 22),
        .init(id: "preset-23", name: "急凍水餃", category: "冷凍", unit: "包", defaultPrice: 29),
        .init(id: "preset-24", name: "牛油 / 芝士片", category: "冷凍", unit: "盒", defaultPrice: 26)
    ]

    var activeList: ShoppingList? {
        lists.first { $0.id == activeListId } ?? lists.first
    }

    var activeItems: [ShoppingItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            guard item.listId == activeList?.id else { return false }
            switch filterMode {
            case .all: break
            case .pending: if item.isPurchased { return false }
            case .purchased: if !item.isPurchased { return false }
            }
            if selectedCategory != "全部", item.category != selectedCategory {
                return false
            }
            if !q.isEmpty {
                let nameMatch = item.name.lowercased().contains(q)
                let notesMatch = (item.notes ?? "").lowercased().contains(q)
                let catMatch = item.category.lowercased().contains(q)
                if !nameMatch && !notesMatch && !catMatch { return false }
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
        if lists.isEmpty { loadGuestFallback() }
        if quickPresets.isEmpty { loadAuxLocalStores() }
        if let user = firestore.currentUser {
            isSignedIn = true
            currentUserEmail = user.email ?? user.displayName ?? "Google 帳戶"
            if let remoteShared = try? await firestore.fetchSharedLists(userId: user.uid), !remoteShared.isEmpty {
                self.sharedLists = remoteShared
                persistSharedLists()
            }
        }
    }

    // MARK: - Shopping Item CRUD
    func togglePurchased(_ item: ShoppingItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isPurchased.toggle()
        items[idx].updatedAt = Date()
        saveGuestSnapshot()
        if let uid = firestore.currentUser?.uid {
            let updated = items[idx]
            Task { _ = try? await firestore.upsertItem(updated, userId: uid) }
        }
    }

    func adjustItemQuantity(_ item: ShoppingItem, delta: Int) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].quantity = min(999, max(1, items[idx].quantity + delta))
        items[idx].updatedAt = Date()
        saveGuestSnapshot()
        if let uid = firestore.currentUser?.uid {
            let updated = items[idx]
            Task { _ = try? await firestore.upsertItem(updated, userId: uid) }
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

    func updateItem(
        id: String,
        name: String,
        category: String,
        quantity: Int,
        unit: String,
        price: Double?,
        notes: String?,
        isPurchased: Bool,
        createdAt: Date,
        expiryDate: Date?
    ) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].name = name
        items[idx].category = category
        items[idx].quantity = max(1, quantity)
        items[idx].unit = unit
        items[idx].price = price
        items[idx].notes = notes
        items[idx].isPurchased = isPurchased
        items[idx].createdAt = createdAt
        items[idx].expiryDate = expiryDate
        items[idx].updatedAt = Date()
        saveGuestSnapshot()
        if let uid = firestore.currentUser?.uid {
            let updated = items[idx]
            Task { _ = try? await firestore.upsertItem(updated, userId: uid) }
        }
    }

    func deleteItem(_ item: ShoppingItem) {
        guard let targetId = item.id else { return }
        items.removeAll { $0.id == targetId }
        saveGuestSnapshot()
        if let uid = firestore.currentUser?.uid {
            Task { try? await firestore.deleteItem(id: targetId, userId: uid) }
        }
    }

    // MARK: - Storage Inventory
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
        persistStorageItems()
    }

    func adjustStorageQuantity(_ storage: StorageItem, delta: Int) {
        guard let idx = storageItems.firstIndex(where: { $0.id == storage.id }) else { return }
        storageItems[idx].quantity = max(0, storageItems[idx].quantity + delta)
        storageItems[idx].updatedAt = Date()
        persistStorageItems()
    }

    func deleteStorageItem(_ id: String?) {
        guard let id else { return }
        storageItems.removeAll { $0.id == id }
        persistStorageItems()
    }

    func toggleCategoryCollapse(_ category: String) {
        if collapsedCategories.contains(category) {
            collapsedCategories.remove(category)
        } else {
            collapsedCategories.insert(category)
        }
    }

    // MARK: - List Management
    func createList(name: String, colorHex: String, budget: Double?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let newList = ShoppingList(
            id: UUID().uuidString,
            userId: firestore.currentUser?.uid ?? "guest_user",
            name: trimmed,
            colorHex: colorHex,
            iconName: "cart.fill",
            budget: budget,
            createdAt: Date(),
            updatedAt: Date()
        )
        lists.append(newList)
        activeListId = newList.id ?? ""
        saveGuestSnapshot()
        if let uid = firestore.currentUser?.uid {
            Task { _ = try? await firestore.upsertList(newList, userId: uid) }
        }
    }

    func updateList(id: String, name: String, colorHex: String, budget: Double?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = lists.firstIndex(where: { $0.id == id }) else { return }
        lists[idx].name = trimmed
        lists[idx].colorHex = colorHex
        lists[idx].budget = budget
        lists[idx].updatedAt = Date()
        saveGuestSnapshot()
        if let uid = firestore.currentUser?.uid {
            let updated = lists[idx]
            Task { _ = try? await firestore.upsertList(updated, userId: uid) }
        }
    }

    func deleteList(id: String) {
        guard lists.count > 1 else { return }
        lists.removeAll { $0.id == id }
        items.removeAll { $0.listId == id }
        if activeListId == id || !lists.contains(where: { $0.id == activeListId }) {
            activeListId = lists.first?.id ?? ""
        }
        saveGuestSnapshot()
        if let uid = firestore.currentUser?.uid {
            Task { try? await firestore.deleteList(id: id, userId: uid) }
        }
    }

    func clearPurchasedInActiveList() {
        guard let targetListId = activeList?.id else { return }
        items.removeAll { $0.listId == targetListId && $0.isPurchased }
        saveGuestSnapshot()
    }

    func deleteActiveList() {
        guard let targetListId = activeList?.id else { return }
        deleteList(id: targetListId)
    }

    func updateActiveList(name: String, budget: Double) {
        guard let targetId = activeList?.id else { return }
        updateList(id: targetId, name: name, colorHex: activeList?.colorHex ?? "#FF6B4A", budget: budget)
    }

    // MARK: - Quick Presets & Custom Categories
    func addCustomPreset(name: String, category: String, unit: String = "個", price: Double? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = QuickPresetItem(id: UUID().uuidString, name: trimmed, category: category, unit: unit, defaultPrice: price)
        quickPresets.insert(preset, at: 0)
        persistPresets()
    }

    func deletePreset(id: String) {
        quickPresets.removeAll { $0.id == id }
        persistPresets()
    }

    func addCustomCategory(name: String, sfSymbol: String = "bookmark.fill") {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !customCategories.contains(where: { $0.name == trimmed }) else { return }
        customCategories.append(CustomCategory(name: trimmed, sfSymbol: sfSymbol))
        persistCustomCategories()
    }

    func deleteCustomCategory(name: String) {
        customCategories.removeAll { $0.name == name }
        persistCustomCategories()
    }

    // MARK: - Price Monitor Watches
    func addPriceWatch(keyword: String, targetPrice: Double? = nil) async {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let quotes = await SupermarketPriceService.shared.searchPrices(keyword: trimmed)
        let wQuote = quotes.first { $0.store.contains("惠康") }
        let pQuote = quotes.first { $0.store.contains("百佳") }
        let lowest = [wQuote?.price, pQuote?.price].compactMap { $0 }.min() ?? quotes.first?.price
        let bestStore: String? = {
            switch (wQuote?.price, pQuote?.price) {
            case let (.some(w), .some(p)): return w <= p ? "惠康 Wellcome" : "百佳 PARKnSHOP"
            case (.some, .none): return "惠康 Wellcome"
            case (.none, .some): return "百佳 PARKnSHOP"
            case (.none, .none): return quotes.first?.store
            }
        }()
        let hasPromo = [wQuote?.offerText, pQuote?.offerText].compactMap { $0 }.contains { !$0.isEmpty }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let watch = PriceWatch(
            id: UUID().uuidString,
            userId: firestore.currentUser?.uid ?? "guest_user",
            productName: wQuote?.name ?? pQuote?.name ?? trimmed,
            searchKeyword: trimmed,
            itemCode: nil,
            targetPrice: targetPrice,
            notifyOnPromo: true,
            notifyOnPriceDrop: true,
            hasActivePromo: hasPromo,
            hasPriceDrop: targetPrice != nil && lowest != nil && lowest! <= targetPrice!,
            isUnreadAlert: hasPromo,
            lastWellcomePrice: wQuote?.price,
            lastWellcomeOffer: wQuote?.offerText,
            lastParknshopPrice: pQuote?.price,
            lastParknshopOffer: pQuote?.offerText,
            lastLowestPrice: lowest,
            lastBestStore: bestStore,
            baselinePrice: lowest,
            alertSummary: wQuote?.offerText ?? pQuote?.offerText,
            lastAlertSignature: nil,
            imageUrl: wQuote?.imageUrl ?? pQuote?.imageUrl,
            lastCheckedAtMillis: nowMs,
            lastAlertedAtMillis: hasPromo ? nowMs : 0,
            createdAt: Date(),
            updatedAt: Date()
        )
        priceWatches.removeAll { $0.searchKeyword.lowercased() == trimmed.lowercased() }
        priceWatches.insert(watch, at: 0)
        persistPriceWatches()
    }

    func refreshAllPriceWatches() async {
        for idx in priceWatches.indices {
            let kw = priceWatches[idx].searchKeyword
            let quotes = await SupermarketPriceService.shared.searchPrices(keyword: kw)
            let wQuote = quotes.first { $0.store.contains("惠康") }
            let pQuote = quotes.first { $0.store.contains("百佳") }
            let lowest = [wQuote?.price, pQuote?.price].compactMap { $0 }.min() ?? quotes.first?.price
            priceWatches[idx].lastWellcomePrice = wQuote?.price ?? priceWatches[idx].lastWellcomePrice
            priceWatches[idx].lastWellcomeOffer = wQuote?.offerText ?? priceWatches[idx].lastWellcomeOffer
            priceWatches[idx].lastParknshopPrice = pQuote?.price ?? priceWatches[idx].lastParknshopPrice
            priceWatches[idx].lastParknshopOffer = pQuote?.offerText ?? priceWatches[idx].lastParknshopOffer
            priceWatches[idx].lastLowestPrice = lowest ?? priceWatches[idx].lastLowestPrice
            priceWatches[idx].hasActivePromo = [wQuote?.offerText, pQuote?.offerText].compactMap { $0 }.contains { !$0.isEmpty }
            priceWatches[idx].lastCheckedAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
            priceWatches[idx].updatedAt = Date()
        }
        persistPriceWatches()
    }

    func updatePriceWatch(id: String?, productName: String, searchKeyword: String, targetPrice: Double?) {
        guard let id, let idx = priceWatches.firstIndex(where: { $0.id == id }) else { return }
        let trimmedName = productName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKw = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty { priceWatches[idx].productName = trimmedName }
        if !trimmedKw.isEmpty { priceWatches[idx].searchKeyword = trimmedKw }
        priceWatches[idx].targetPrice = targetPrice
        if let target = targetPrice, let lowest = priceWatches[idx].lastLowestPrice {
            priceWatches[idx].hasPriceDrop = lowest <= target
        } else {
            priceWatches[idx].hasPriceDrop = false
        }
        priceWatches[idx].updatedAt = Date()
        persistPriceWatches()
    }

    func deletePriceWatch(id: String?) {
        guard let id else { return }
        priceWatches.removeAll { $0.id == id }
        persistPriceWatches()
    }

    // MARK: - Shared Lists & Google Sign-In
    func signInWithGoogle() async throws {
        let user = try await firestore.signInWithGoogle()
        isSignedIn = true
        currentUserEmail = user.email ?? user.displayName ?? "Google 帳戶"
        try? await firestore.mergeOfflineData(lists: lists, items: items, userId: user.uid)
        if let remoteShared = try? await firestore.fetchSharedLists(userId: user.uid) {
            self.sharedLists = remoteShared
            persistSharedLists()
        }
    }

    func signOut() {
        try? firestore.signOut()
        isSignedIn = false
        currentUserEmail = "本機離線訪客"
    }

    func upgradeActiveListToShared() async throws -> SharedList {
        guard let current = activeList else {
            return try await createSharedList(name: "日常購物", budget: nil)
        }
        if let existing = sharedLists.first(where: { $0.name == current.name }) {
            return existing
        }
        let currentItems = items.filter { $0.listId == current.id }
        if let user = firestore.currentUser {
            let created = try await firestore.createSharedList(name: current.name, budget: current.budget, items: currentItems, user: user)
            sharedLists.insert(created, at: 0)
            persistSharedLists()
            return created
        } else {
            let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
            let code = String((0..<8).map { _ in chars.randomElement()! })
            let localShared = SharedList(
                id: UUID().uuidString,
                ownerId: "guest_user",
                ownerName: currentUserEmail,
                name: current.name,
                colorHex: current.colorHex,
                iconName: "person.2.fill",
                budget: current.budget,
                inviteCode: code,
                memberUids: ["guest_user"],
                joinCodeAttempt: nil,
                createdAt: Date(),
                updatedAt: Date()
            )
            sharedLists.insert(localShared, at: 0)
            persistSharedLists()
            return localShared
        }
    }

    func createSharedList(name: String, budget: Double?) async throws -> SharedList {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "SharedList", code: 400, userInfo: [NSLocalizedDescriptionKey: "請輸入協作清單名稱"])
        }
        if let user = firestore.currentUser {
            let created = try await firestore.createSharedList(name: trimmed, budget: budget, items: [], user: user)
            sharedLists.insert(created, at: 0)
            persistSharedLists()
            return created
        } else {
            let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
            let code = String((0..<8).map { _ in chars.randomElement()! })
            let localShared = SharedList(
                id: UUID().uuidString,
                ownerId: "guest_user",
                ownerName: currentUserEmail,
                name: trimmed,
                colorHex: "#8B5CF6",
                iconName: "person.2.fill",
                budget: budget,
                inviteCode: code,
                memberUids: ["guest_user"],
                joinCodeAttempt: nil,
                createdAt: Date(),
                updatedAt: Date()
            )
            sharedLists.insert(localShared, at: 0)
            persistSharedLists()
            return localShared
        }
    }

    func joinSharedList(inviteCode: String) async throws -> SharedList {
        let normalized = inviteCode.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count >= 6 && normalized.count <= 12 else {
            throw NSError(domain: "SharedList", code: 400, userInfo: [NSLocalizedDescriptionKey: "請輸入 6 至 12 位大寫英數邀請碼"])
        }
        guard let user = firestore.currentUser else {
            throw NSError(domain: "SharedList", code: 401, userInfo: [NSLocalizedDescriptionKey: "加入他人雲端協作清單前，請先於下方登入 Google 帳戶（並確認已配置 Firebase）"])
        }
        let joined = try await firestore.joinSharedList(inviteCode: normalized, user: user)
        if !sharedLists.contains(where: { $0.id == joined.id }) {
            sharedLists.insert(joined, at: 0)
            persistSharedLists()
        }
        return joined
    }

    func leaveSharedList(_ list: SharedList) async {
        guard let id = list.id else { return }
        if let uid = firestore.currentUser?.uid {
            try? await firestore.leaveSharedList(listId: id, userId: uid)
        }
        sharedLists.removeAll { $0.id == id }
        persistSharedLists()
    }

    func activeListShareText(isEnglish: Bool = false) -> String {
        let listName = activeList?.name ?? (isEnglish ? "Shopping List" : "購物清單")
        let currentItems = items.filter { $0.listId == activeList?.id }
        if currentItems.isEmpty {
            return isEnglish ? "[RememberBuy] \(listName) (No items yet)" : "【記住買 RememberBuy】\(listName)（目前尚未有項目）"
        }
        let lines = currentItems.map { item in
            let status = item.isPurchased ? "✅" : "⬜"
            let priceText = item.price.map { String(format: " (HK$%.1f)", $0) } ?? ""
            return "\(status) \(item.name) × \(item.quantity)\(item.unit ?? (isEnglish ? " pcs" : "個"))\(priceText)"
        }
        let prefix = isEnglish ? "[RememberBuy] \(listName)" : "【記住買 RememberBuy】\(listName)"
        return prefix + "\n" + lines.joined(separator: "\n")
    }

    func restoreFromBackupPayload(_ payload: ShoppingBackupPayload) {
        guard !payload.lists.isEmpty else { return }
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
        saveGuestSnapshot()
    }

    // MARK: - Local Persistence Helpers (Dual UserDefaults + Documents JSON)
    private func decodeStore<T: Decodable>(_ type: T.Type, fileURL: URL, defaultsKey: String) -> T? {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(T.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(T.self, from: data) {
            return decoded
        }
        return nil
    }

    private func encodeStore<T: Encodable>(_ value: T, fileURL: URL, defaultsKey: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func loadAuxLocalStores() {
        if let decoded = decodeStore([QuickPresetItem].self, fileURL: presetsFileURL, defaultsKey: presetsDefaultsKey), !decoded.isEmpty {
            self.quickPresets = decoded
        } else {
            self.quickPresets = Self.defaultHKPresets
        }
        if let decoded = decodeStore([PriceWatch].self, fileURL: watchesFileURL, defaultsKey: watchesDefaultsKey) {
            self.priceWatches = decoded
        }
        if let decoded = decodeStore([CustomCategory].self, fileURL: categoriesFileURL, defaultsKey: categoriesDefaultsKey) {
            self.customCategories = decoded
        }
        if let decoded = decodeStore([SharedList].self, fileURL: sharedFileURL, defaultsKey: sharedDefaultsKey) {
            self.sharedLists = decoded
        }
        if let decoded = decodeStore([StorageItem].self, fileURL: storageFileURL, defaultsKey: storageDefaultsKey) {
            self.storageItems = decoded
        }
    }

    private func persistPresets() {
        encodeStore(quickPresets, fileURL: presetsFileURL, defaultsKey: presetsDefaultsKey)
    }

    private func persistPriceWatches() {
        encodeStore(priceWatches, fileURL: watchesFileURL, defaultsKey: watchesDefaultsKey)
    }

    private func persistCustomCategories() {
        encodeStore(customCategories, fileURL: categoriesFileURL, defaultsKey: categoriesDefaultsKey)
    }

    private func persistSharedLists() {
        encodeStore(sharedLists, fileURL: sharedFileURL, defaultsKey: sharedDefaultsKey)
    }

    private func persistStorageItems() {
        encodeStore(storageItems, fileURL: storageFileURL, defaultsKey: storageDefaultsKey)
    }

    private func loadGuestFallback() {
        if let data = try? Data(contentsOf: guestFileURL),
           let payload = try? BackupManager.decodePayload(from: data),
           !payload.lists.isEmpty {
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
            let defaultList = ShoppingList(id: "default-hk", userId: "guest_user", name: "日常購物", colorHex: "#FF6B4A", iconName: "cart.fill", budget: 600)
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
            try? data.write(to: guestFileURL, options: .atomic)
        }
    }
}
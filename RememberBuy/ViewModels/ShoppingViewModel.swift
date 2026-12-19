import Foundation
import Observation
import Photos
import UIKit
import FirebaseAuth
import FirebaseFirestore

enum ItemFilterMode: String, CaseIterable {
    case all = "全部"
    case pending = "待買"
    case purchased = "已買"
}

/// 協作清單最後已知嘅項目快照（只供「清單被解散」時保存副本用）
struct SharedItemSnapshot: Codable, Hashable {
    var name: String
    var category: String
    var quantity: Int
    var unit: String?
    var price: Double?
    var isPurchased: Bool
    var notes: String?
    var storeName: String? = nil   // 舊版已存嘅快取冇此欄，所以係 optional
}

/// 協作清單被建立者解散（或自己已不再係成員）時俾使用者揀「儲存為單人清單」
struct DissolvedSharedNotice: Codable, Identifiable, Hashable {
    var id: String            // 原協作清單 ID
    var listName: String
    var colorHex: String
    var budget: Double?
    var iconName: String? = nil   // 保留原清單類型標籤（舊版已存嘅通知冇此欄，所以係 optional）
    var items: [SharedItemSnapshot]
    var detectedAt: Date
    /// true = 清單仲喺雲端（已解除但未清理），儲存時由雲端複製；舊版已存通知冇此欄 = nil（用本機快取）
    var cloudBacked: Bool? = nil
}

/// 建立者收到嘅「成員已退出」提示
struct LeftNoticeItem: Identifiable, Hashable {
    var listId: String
    var listName: String
    var memberName: String
    var noticeId: String
    var id: String { noticeId }
}

/// 私人清單 Firestore 同步狀態（俾 UI 顯示：等待同步／同步中／同步成功／同步失敗）
enum PrivateSyncState: String {
    case idle
    case pending
    case syncing
    case success
    case failed
}

/// 私人清單待同步操作（寫入失敗時保留，俾使用者按「重新同步」重試；只存 ID，重試時用最新本機資料）
private struct PendingPrivateSyncOperation: Codable {
    enum Kind: String, Codable {
        case upsertList
        case upsertItem
        case deleteItem
        case deleteItems
        case deleteList
        case fullSync
    }

    var id: String = UUID().uuidString
    var kind: Kind
    var userId: String
    var listId: String? = nil
    var itemId: String? = nil
    var itemIds: [String]? = nil
    var createdAt: Date = Date()
}

@Observable
@MainActor
final class ShoppingViewModel {
    var lists: [ShoppingList] = []
    var activeListId: String = ""
    var items: [ShoppingItem] = []
    var storageItems: [StorageItem] = []
    var priceWatches: [PriceWatch] = []
    /// v68 價錢走勢：本地價錢歷史（watchId → 快照點列），只存手機
    var priceHistory: [String: [PriceHistoryPoint]] = [:]
    /// v71 消委會歷史價回填 UI 狀態
    var opwBackfillState: OpwBackfillUiState = .idle
    @ObservationIgnored private var opwBackfillRunning = false
    /// v68 存貨到期日：本地到期日（storageItemId → 到期日毫秒），唔同步 Firestore
    var storageExpiries: [String: Int64] = [:]
    /// v69 存貨低水位提醒設定（提醒水平／自動加入開關／episode 記錄），只存手機
    var lowStockSettings = LowStockSettings()
    var sharedLists: [SharedList] = []
    /// 待處理嘅「協作清單已解散」提示（會持久化，重開 App 都仲喺度）
    var dissolvedNotices: [DissolvedSharedNotice] = []
    /// 建立者待確認嘅「成員已退出」提示
    var pendingLeftNotices: [LeftNoticeItem] = []
    @ObservationIgnored private var selfInitiatedSharedExitIds: Set<String> = []
    @ObservationIgnored private var sharedItemsCache: [String: [SharedItemSnapshot]] = [:]
    private var sharedItemsCacheURL: URL { docsDir.appendingPathComponent("rb_shared_items_cache.json") }
    private var dissolvedNoticesURL: URL { docsDir.appendingPathComponent("rb_dissolved_notices.json") }
    var customCategories: [CustomCategory] = []
    var quickPresets: [QuickPresetItem] = []
    var storeTags: [StoreTag] = StoreTag.defaults

    var filterMode: ItemFilterMode = .all
    var selectedCategory: String = "全部"
    var collapsedCategories: Set<String> = []
    var searchQuery: String = ""
    var selectedStoreFilter: String? = nil
    var currentUserEmail: String = "本機離線訪客"
    var isSignedIn: Bool = false

    /// 共享清單同步失敗時嘅提示（協作視窗會顯示）
    var sharedSyncError: String? = nil
    /// 私人清單同步狀態／錯誤／待同步數量（協作視窗嘅 Google 帳戶卡會顯示）
    var privateSyncState: PrivateSyncState = .idle
    var privateSyncMessage: String? = nil
    var privateSyncPendingCount: Int = 0
    var lastPrivateSyncAt: Date? = nil
    /// 每份協作清單嘅成員（key = 協作清單 ID），建立者排第一，之後按加入時間
    var sharedMembers: [String: [SharedListMember]] = [:]
    var currentUserUid: String? { firestore.currentUser?.uid }
    /// ⋮ 選單帳戶列用：Google 顯示名稱（無則 nil，由調用方 fallback 去 email）
    var accountDisplayName: String? { firestore.currentUser?.displayName }
    /// ⋮ 選單帳戶列用：Google 帳戶 email（無則 nil）
    var accountEmail: String? { firestore.currentUser?.email }
    /// v93：「我的資料」帳戶卡 Google 頭像（Android v54.61 對齊，Stage A 先做）
    var accountPhotoURL: URL? { firestore.currentUser?.photoURL }

    // MARK: - 「附近邊間最平」(v65, 由 Android v54.16 移植)
    /// 最平價錢用嘅定位＋分店表（獨立實例，地圖對話框有自己嗰個）。
    let cheapestNearbyLocator = StoreLocatorService()
    /// 每個商品名（normalize 後）對應嘅連鎖店價錢；只係今次 App session 嘅快取。
    var cheapestNearbyPrices: [String: [ChainPrice]] = [:]
    @ObservationIgnored private var cheapestNearbyInFlight: Set<String> = []
    @ObservationIgnored private var cheapestNearbyLocationRequested = false
    @ObservationIgnored private var cheapestNearbyStoresRequested = false

    /**
     * 載入「附近邊間最平」所需資料（每個 session 做一次）：OPW 連鎖店價錢、
     * 裝置定位（只喺已經授權嗰陣先攞 — 首頁絕對唔彈權限）同全港分店表。
     * 喺首頁每次重繪嗰陣叫都安全：已經快取／載入緊嘅名會跳過。
     */
    func ensureCheapestNearbyData(itemNames: [String]) {
        Task { @MainActor in
            if !cheapestNearbyLocationRequested {
                cheapestNearbyLocationRequested = true
                let status = cheapestNearbyLocator.authorizationStatus
                if status == .authorizedWhenInUse || status == .authorizedAlways {
                    cheapestNearbyLocator.requestLocation()
                }
            }
            if !cheapestNearbyStoresRequested {
                cheapestNearbyStoresRequested = true
                await cheapestNearbyLocator.loadAllHKBranches()
            }
            let pending = itemNames
                .map { (name: $0, key: normalizeCheapestName($0)) }
                .filter { !$0.key.isEmpty && cheapestNearbyPrices[$0.key] == nil }
                .filter { cheapestNearbyInFlight.insert($0.key).inserted }
            for (originalName, key) in pending {
                let chainPrices = await SupermarketPriceService.shared.findBestOpwMatch(query: originalName)
                cheapestNearbyPrices[key] = chainPrices
                cheapestNearbyInFlight.remove(key)
            }
        }
    }

    /// 用戶喺比較表撳「開啟定位」之後再攞定位（呢度先會彈權限提示）。
    func refreshCheapestNearbyLocation() {
        cheapestNearbyLocator.requestLocation()
    }

    /// 一件商品嘅比較表行（按價錢由平到貴排），畀比較表用。
    func cheapestNearbyOptions(for itemName: String) -> [NearbyBranchOption] {
        let prices = cheapestNearbyPrices[normalizeCheapestName(itemName)] ?? []
        if prices.isEmpty { return [] }
        return buildNearbyOptions(
            chainPrices: prices,
            stores: cheapestNearbyLocator.stores,
            userLocation: cheapestNearbyLocator.userLocation
        )
    }

    /// 商品卡上面綠色嗰行（最平嗰間）；冇價錢資料就係 nil，唔顯示。
    func cheapestNearbyLine(for itemName: String) -> CheapestNearbyLine? {
        cheapestLineFor(cheapestNearbyOptions(for: itemName))
    }

    private let firestore = FirestoreService()
    @ObservationIgnored private var authStateHandle: AuthStateDidChangeListenerHandle?
    @ObservationIgnored private var sharedListListener: ListenerRegistration?
    @ObservationIgnored private var sharedItemListeners: [String: ListenerRegistration] = [:]
    @ObservationIgnored private var sharedListenerRetryCount: [String: Int] = [:]
    @ObservationIgnored private var sharedMemberListeners: [String: ListenerRegistration] = [:]
    /// 已經合併入 `lists` 嘅雲端共享清單 ID（用嚟喺本機存檔時排除，避免當成私人清單上傳）
    @ObservationIgnored private var mergedSharedIds: Set<String> = []
    /// 私人清單同步失敗後保留嘅待重試操作（持久化到 UserDefaults，重開 App 都仲喺度）
    @ObservationIgnored private var pendingPrivateSyncOperations: [PendingPrivateSyncOperation] = []
    @ObservationIgnored private var isProcessingPrivateSyncQueue = false

    // MARK: - 私人清單即時監聽（連保護機制）
    //  1) 第一次下載成功先開監聽
    //  2) 有寫入佇列未清空、正在處理、或同步失敗未處理時，唔套用快照（本機最新），佇列清空後再套用
    //  3) 來自快取／有未送出寫入嘅快照、解析失敗、雲端清單為空，一律唔套用
    //  4) 只處理私人清單；協作清單及其項目唔受影響；登出／換帳戶移除監聽
    @ObservationIgnored private var privateListsListener: ListenerRegistration?
    @ObservationIgnored private var privateItemsListener: ListenerRegistration?
    @ObservationIgnored private var privateListenerUid: String?
    @ObservationIgnored private var latestRemotePrivateLists: [ShoppingList]?
    @ObservationIgnored private var latestRemotePrivateItems: [ShoppingItem]?

    // v61：唔再用 canApplyRemotePrivate 全域開關。舊開關喺佇列有失敗／未完成操作時
    // 會永久閂埋接收，令其他裝置嘅新建／刪除／修改永遠唔會即時出現（要返前景先下載到）。
    // 改為逐個 ID 保護：只有嗰啲有待發送操作嘅清單／商品先唔俾雲端快照覆蓋，其餘即時套用。

    private func startPrivateSync(uid: String) {
        if privateListenerUid == uid, privateListsListener != nil, privateItemsListener != nil { return }
        stopPrivateSync()
        privateListenerUid = uid
        privateListsListener = firestore.observePrivateLists(
            userId: uid,
            onChange: { [weak self] remote in
                guard let self else { return }
                self.latestRemotePrivateLists = remote
                self.applyRemotePrivateIfSafe()
            },
            onError: { [weak self] error in
                self?.sharedSyncError = "私人清單即時同步失敗：\(error.localizedDescription)"
            }
        )
        privateItemsListener = firestore.observePrivateItems(
            userId: uid,
            onChange: { [weak self] remote in
                guard let self else { return }
                self.latestRemotePrivateItems = remote
                self.applyRemotePrivateIfSafe()
            },
            onError: { [weak self] error in
                self?.sharedSyncError = "私人商品即時同步失敗：\(error.localizedDescription)"
            }
        )
    }

    private func stopPrivateSync() {
        privateListsListener?.remove()
        privateItemsListener?.remove()
        privateListsListener = nil
        privateItemsListener = nil
        privateListenerUid = nil
        latestRemotePrivateLists = nil
        latestRemotePrivateItems = nil
    }

    /// 套用最新雲端快照：updatedAt 較新者贏、雲端有本機冇就補入；
    /// 其他裝置刪咗嘅私人清單／商品（雲端冇）喺本機一併移除。
    /// v61：唔再等成條佇列清空先套用。有待發送操作嘅清單／商品 ID 受保護（唔俾快照覆蓋、
    /// 唔會因為雲端未有而被刪走），其餘即時套用——咁就算某個操作卡住失敗，其他裝置嘅
    /// 新建／刪除／修改都唔會俾佢拖住。
    private func applyRemotePrivateIfSafe() {
        guard !isProcessingPrivateSyncQueue,
              let remoteLists = latestRemotePrivateLists else { return }
        let shared = mergedSharedIds
        let remoteListIds = Set(remoteLists.compactMap { $0.id })
        // 有待發送操作嘅 ID：本機最新狀態為準，雲端快照唔可以覆蓋，亦唔可以因為雲端未有而刪走
        let pendingListIds = Set(pendingPrivateSyncOperations
            .filter { $0.kind == .upsertList || $0.kind == .deleteList }
            .compactMap { $0.listId })
        let pendingUpsertListIds = Set(pendingPrivateSyncOperations
            .filter { $0.kind == .upsertList }
            .compactMap { $0.listId })
        let pendingItemIds = Set(pendingPrivateSyncOperations
            .filter { $0.kind == .upsertItem || $0.kind == .deleteItem }
            .compactMap { $0.itemId })
            .union(pendingPrivateSyncOperations
                .filter { $0.kind == .deleteItems }
                .flatMap { $0.itemIds ?? [] })
        var changed = false

        for cloud in remoteLists {
            guard let cid = cloud.id, !shared.contains(cid), !pendingListIds.contains(cid) else { continue }
            if let idx = lists.firstIndex(where: { $0.id == cid }) {
                if (cloud.updatedAt ?? .distantPast) > (lists[idx].updatedAt ?? .distantPast) {
                    lists[idx] = cloud; changed = true
                }
            } else {
                lists.append(cloud); changed = true
            }
        }
        // 本機私人清單（非協作）而雲端冇 = 已喺其他裝置刪除；但未上傳嘅本機新清單唔可以刪走
        let before = lists.count
        lists.removeAll { l in
            guard let id = l.id, !shared.contains(id), l.userId != "guest_user" else { return false }
            if pendingUpsertListIds.contains(id) { return false }
            return !remoteListIds.contains(id)
        }
        if lists.count != before { changed = true }

        if let remoteItems = latestRemotePrivateItems {
            let remoteItemIds = Set(remoteItems.compactMap { $0.id })
            let validPrivate = Set(lists.compactMap { $0.id }).subtracting(shared)
            for cloud in remoteItems {
                guard let cid = cloud.id, validPrivate.contains(cloud.listId),
                      !pendingItemIds.contains(cid), !pendingListIds.contains(cloud.listId) else { continue }
                if let idx = items.firstIndex(where: { $0.id == cid }) {
                    if (cloud.updatedAt ?? .distantPast) > (items[idx].updatedAt ?? .distantPast) {
                        items[idx] = cloud; changed = true
                    }
                } else {
                    items.append(cloud); changed = true
                }
            }
            let beforeItems = items.count
            items.removeAll {
                if pendingItemIds.contains($0.id ?? "") { return false }
                if pendingUpsertListIds.contains($0.listId) { return false }
                return !shared.contains($0.listId) && !remoteItemIds.contains($0.id ?? "")
            }
            if items.count != beforeItems { changed = true }
        }
        items.removeAll { item in
            if pendingItemIds.contains(item.id ?? "") { return false }
            if pendingUpsertListIds.contains(item.listId) { return false }
            return !shared.contains(item.listId) && !lists.contains(where: { l in l.id == item.listId })
        }
        if !lists.contains(where: { $0.id == activeListId }) { activeListId = lists.first?.id ?? "" }
        if changed { saveGuestSnapshot() }
    }

    /// 協作監聽器出錯後嘅復原：重新掛監聽 + 一次性拉取（上限 3 次，避免權限錯誤時無限重試）
    private func recoverSharedListeners(listId: String) {
        let count = (sharedListenerRetryCount[listId] ?? 0) + 1
        sharedListenerRetryCount[listId] = count
        guard count <= 3, mergedSharedIds.contains(listId) else { return }
        syncSharedListsIntoLists()
        Task { await refreshSharedData() }
    }

    /// 返回前景：重新下載私人資料並處理未完成佇列
    func refreshOnForeground() async {
        guard firestore.currentUser != nil else { return }
        await processPrivateSyncQueue()
        await downloadPrivateData()
        // 每次返前景都補掛缺失嘅協作監聽器，再一次性拉取最新商品／成員
        syncSharedListsIntoLists()
        await refreshSharedData()
    }
    private let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var guestFileURL: URL { docsDir.appendingPathComponent("rememberbuy_guest_backup.json") }
    private var watchesFileURL: URL { docsDir.appendingPathComponent("rb_price_watches.json") }
    private var sharedFileURL: URL { docsDir.appendingPathComponent("rb_shared_lists.json") }
    private var storageFileURL: URL { docsDir.appendingPathComponent("rb_storage_items.json") }
    private var presetsFileURL: URL { docsDir.appendingPathComponent("rb_quick_presets.json") }
    private var storeTagsFileURL: URL { docsDir.appendingPathComponent("rb_store_tags.json") }
    private var categoriesFileURL: URL { docsDir.appendingPathComponent("rb_custom_categories.json") }

    private let presetsDefaultsKey = "rb_quick_presets_v1"
    private let storeTagsDefaultsKey = "rb_store_tags_v1"
    private let watchesDefaultsKey = "rb_price_watches_v1"
    private let categoriesDefaultsKey = "rb_custom_categories_v1"
    private let sharedDefaultsKey = "rb_shared_lists_v1"
    private let storageDefaultsKey = "rb_storage_items_v1"
    private let pendingSyncDefaultsKey = "rb_pending_private_sync_v1"

    init() {
        loadGuestFallback()
        loadAuxLocalStores()
        loadPendingPrivateSyncOperations()
        loadSharedItemsCache()
        loadDissolvedNotices()
    }

    static let defaultHKPresets: [QuickPresetItem] = [
        .init(id: "preset_milk", name: "鮮奶", category: "飲料", unit: "瓶", defaultPrice: 28, emoji: "🥛"),
        .init(id: "preset_egg", name: "雞蛋", category: "肉品", unit: "盒", defaultPrice: 32, emoji: "🥚"),
        .init(id: "preset_bread", name: "吐司", category: "零食", unit: "包", defaultPrice: 16, emoji: "🍞"),
        .init(id: "preset_apple", name: "蘋果", category: "生果", unit: "顆", defaultPrice: 15, emoji: "🍎"),
        .init(id: "preset_veggie", name: "蔬菜", category: "蔬菜", unit: "包", defaultPrice: 18, emoji: "🥬"),
        .init(id: "preset_tissue", name: "衛生紙", category: "日常用品", unit: "串", defaultPrice: 42, emoji: "🧻"),
        .init(id: "preset_pork", name: "豬肉片", category: "肉品", unit: "盒", defaultPrice: 55, emoji: "🥩"),
        .init(id: "preset_coffee", name: "咖啡", category: "飲料", unit: "罐", defaultPrice: 22, emoji: "☕")
    ]

    static func guessPresetEmoji(name: String) -> String {
        let keywords: [(String, String)] = [
            ("奶", "🥛"), ("咖啡", "☕"), ("可樂", "🥤"), ("檸檬茶", "🧃"), ("益力多", "🧃"),
            ("蛋", "🥚"), ("吐司", "🍞"), ("方包", "🍞"), ("麵包", "🍞"),
            ("蘋果", "🍎"), ("香蕉", "🍌"), ("番茄", "🥬"), ("菜", "🥬"),
            ("雞", "🍗"), ("肉", "🥩"), ("豬", "🥩"), ("牛", "🥩"),
            ("魚", "🐟"), ("蝦", "🦐"), ("紙", "🧻"), ("米", "🍚"),
            ("麵", "🍜"), ("一丁", "🍜"), ("啤酒", "🍺"), ("芝士", "🧀"), ("牛油", "🧀"),
            ("洗潔精", "🧴"), ("油", "🧴"), ("豉油", "🍯"), ("水餃", "🥟")
        ]
        for (keyword, emoji) in keywords where name.contains(keyword) {
            return emoji
        }
        return "🛒"
    }

    var activeList: ShoppingList? {
        lists.first { $0.id == activeListId } ?? lists.first
    }

    var activeItems: [ShoppingItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if let storeFilter = selectedStoreFilter {
                guard item.storeName == storeFilter else { return false }
            } else {
                guard item.listId == activeList?.id else { return false }
            }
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
            await downloadPrivateData()
            await processPrivateSyncQueue()
            startSharedSync()
            await refreshSharedData()
        } else if authStateHandle == nil {
            // Auth session 可能未還原完成，等登入狀態一有 user 就開始同步
            authStateHandle = firestore.observeAuthState { [weak self] user in
                guard let self, let user else { return }
                Task { @MainActor in
                    self.isSignedIn = true
                    self.currentUserEmail = user.email ?? user.displayName ?? "Google 帳戶"
                    await self.downloadPrivateData()
                    await self.processPrivateSyncQueue()
                    self.startSharedSync()
                    await self.refreshSharedData()
                }
            }
        }
    }

    /// 下載私人清單同項目（/users/{uid}/lists、/users/{uid}/items），按 id 合併，
    /// updatedAt 較新嗰邊贏；雲端有而本機冇嘅會補入。協作清單唔受影響。
    /// 有待重試刪除操作時，唔好將已喺本機刪走嘅雲端資料下載返嚟。
    @discardableResult
    func downloadPrivateData() async -> Bool {
        guard let user = firestore.currentUser else { return false }
        do {
            let cloudLists = try await firestore.fetchPrivateLists(userId: user.uid)
            let cloudItems = try await firestore.fetchPrivateItems(userId: user.uid)
            let shared = mergedSharedIds
            let pendingDeletedListIds = Set(
                pendingPrivateSyncOperations
                    .filter { $0.userId == user.uid && $0.kind == .deleteList }
                    .compactMap { $0.listId }
            )
            let pendingDeletedItemIds = Set(
                pendingPrivateSyncOperations
                    .filter { $0.userId == user.uid }
                    .flatMap { op -> [String] in
                        if op.kind == .deleteItem, let itemId = op.itemId { return [itemId] }
                        if op.kind == .deleteItems { return op.itemIds ?? [] }
                        return []
                    }
            )

            for cloud in cloudLists {
                guard let cid = cloud.id, !shared.contains(cid), !pendingDeletedListIds.contains(cid) else { continue }
                if let idx = lists.firstIndex(where: { $0.id == cid }) {
                    if (cloud.updatedAt ?? .distantPast) > (lists[idx].updatedAt ?? .distantPast) {
                        lists[idx] = cloud
                    }
                } else {
                    lists.append(cloud)
                }
            }
            // 只下載屬於現有清單嘅商品；舊版刪清單留低嘅雲端孤兒商品唔好再下載入嚟
            var validListIds = Set(lists.compactMap { $0.id })
            validListIds.formUnion(cloudLists.compactMap { $0.id })
            validListIds.subtract(pendingDeletedListIds)
            for cloud in cloudItems {
                guard let cid = cloud.id,
                      validListIds.contains(cloud.listId),
                      !shared.contains(cloud.listId),
                      !pendingDeletedItemIds.contains(cid),
                      !pendingDeletedListIds.contains(cloud.listId) else { continue }
                if let idx = items.firstIndex(where: { $0.id == cid }) {
                    if (cloud.updatedAt ?? .distantPast) > (items[idx].updatedAt ?? .distantPast) {
                        items[idx] = cloud
                    }
                } else {
                    items.append(cloud)
                }
            }

            if !lists.contains(where: { $0.id == activeListId }) {
                activeListId = lists.first?.id ?? activeListId
            }
            pruneOrphanItems()
            saveGuestSnapshot()
            if pendingPrivateSyncOperations.isEmpty {
                privateSyncState = .success
                privateSyncMessage = nil
                lastPrivateSyncAt = Date()
            } else {
                privateSyncState = .pending
            }
            startPrivateSync(uid: user.uid)
            return true
        } catch {
            // 下載失敗唔好阻住 App 繼續用本機資料，但要俾使用者見到同步失敗
            privateSyncState = .failed
            privateSyncMessage = "私人清單下載失敗：\(error.localizedDescription)"
            sharedSyncError = privateSyncMessage
            return false
        }
    }

    // MARK: - Private Sync Queue（失敗保留操作，俾使用者重新同步）
    private func loadPendingPrivateSyncOperations() {
        if let data = UserDefaults.standard.data(forKey: pendingSyncDefaultsKey),
           let decoded = try? JSONDecoder().decode([PendingPrivateSyncOperation].self, from: data) {
            pendingPrivateSyncOperations = decoded
        }
        privateSyncPendingCount = pendingPrivateSyncOperations.count
        if !pendingPrivateSyncOperations.isEmpty {
            privateSyncState = .pending
        }
    }

    private func persistPendingPrivateSyncOperations() {
        privateSyncPendingCount = pendingPrivateSyncOperations.count
        if let data = try? JSONEncoder().encode(pendingPrivateSyncOperations) {
            UserDefaults.standard.set(data, forKey: pendingSyncDefaultsKey)
        }
    }

    private func enqueuePrivateSync(_ operation: PendingPrivateSyncOperation) {
        // 同一目標嘅 upsert／delete 唔使重複排隊；重試時會用最新本機資料
        pendingPrivateSyncOperations.removeAll { existing in
            guard existing.userId == operation.userId, existing.kind == operation.kind else { return false }
            switch operation.kind {
            case .upsertList, .deleteList:
                return existing.listId == operation.listId
            case .upsertItem, .deleteItem:
                return existing.itemId == operation.itemId
            case .deleteItems:
                return Set(existing.itemIds ?? []) == Set(operation.itemIds ?? [])
            case .fullSync:
                return true
            }
        }
        pendingPrivateSyncOperations.append(operation)
        persistPendingPrivateSyncOperations()
        if privateSyncState != .failed {
            privateSyncState = .pending
        }
        Task { await processPrivateSyncQueue() }
    }

    private func enqueuePrivateUpsertList(_ list: ShoppingList) {
        guard let uid = firestore.currentUser?.uid, let listId = list.id else { return }
        enqueuePrivateSync(PendingPrivateSyncOperation(kind: .upsertList, userId: uid, listId: listId))
    }

    private func enqueuePrivateUpsertItem(_ item: ShoppingItem) {
        guard let uid = firestore.currentUser?.uid, let itemId = item.id else { return }
        enqueuePrivateSync(PendingPrivateSyncOperation(kind: .upsertItem, userId: uid, itemId: itemId))
    }

    private func enqueuePrivateDeleteItem(id: String) {
        guard let uid = firestore.currentUser?.uid else { return }
        enqueuePrivateSync(PendingPrivateSyncOperation(kind: .deleteItem, userId: uid, itemId: id))
    }

    private func enqueuePrivateDeleteItems(ids: [String]) {
        guard let uid = firestore.currentUser?.uid, !ids.isEmpty else { return }
        enqueuePrivateSync(PendingPrivateSyncOperation(kind: .deleteItems, userId: uid, itemIds: ids))
    }

    private func enqueuePrivateDeleteList(id: String) {
        guard let uid = firestore.currentUser?.uid else { return }
        enqueuePrivateSync(PendingPrivateSyncOperation(kind: .deleteList, userId: uid, listId: id))
    }

    private func enqueuePrivateFullSync() {
        guard let uid = firestore.currentUser?.uid else { return }
        enqueuePrivateSync(PendingPrivateSyncOperation(kind: .fullSync, userId: uid))
    }

    private func executePrivateSyncOperation(_ operation: PendingPrivateSyncOperation) async throws {
        switch operation.kind {
        case .upsertList:
            guard let listId = operation.listId,
                  let list = lists.first(where: { $0.id == listId && !mergedSharedIds.contains(listId) }) else { return }
            _ = try await firestore.upsertList(list, userId: operation.userId)
        case .upsertItem:
            guard let itemId = operation.itemId,
                  let item = items.first(where: { $0.id == itemId && !mergedSharedIds.contains($0.listId) }) else { return }
            _ = try await firestore.upsertItem(item, userId: operation.userId)
        case .deleteItem:
            guard let itemId = operation.itemId else { return }
            try await firestore.deleteItem(id: itemId, userId: operation.userId)
        case .deleteItems:
            try await firestore.deleteItems(ids: operation.itemIds ?? [], userId: operation.userId)
        case .deleteList:
            guard let listId = operation.listId else { return }
            try await firestore.deleteList(id: listId, userId: operation.userId)
        case .fullSync:
            let privateLists = lists.filter { !mergedSharedIds.contains($0.id ?? "") }
            let privateItems = items.filter { !mergedSharedIds.contains($0.listId) }
            try await firestore.syncPrivateData(lists: privateLists, items: privateItems, userId: operation.userId)
        }
    }

    private func processPrivateSyncQueue() async {
        guard !isProcessingPrivateSyncQueue else { return }
        guard let user = firestore.currentUser else {
            if !pendingPrivateSyncOperations.isEmpty { privateSyncState = .pending }
            return
        }
        isProcessingPrivateSyncQueue = true
        defer { isProcessingPrivateSyncQueue = false }

        while let index = pendingPrivateSyncOperations.firstIndex(where: { $0.userId == user.uid }) {
            let operation = pendingPrivateSyncOperations[index]
            privateSyncState = .syncing
            privateSyncMessage = nil
            do {
                try await executePrivateSyncOperation(operation)
                pendingPrivateSyncOperations.remove(at: index)
                persistPendingPrivateSyncOperations()
            } catch {
                privateSyncState = .failed
                privateSyncMessage = "私人清單同步失敗：\(error.localizedDescription)"
                sharedSyncError = privateSyncMessage
                persistPendingPrivateSyncOperations()
                return
            }
        }

        if pendingPrivateSyncOperations.isEmpty {
            privateSyncState = .success
            privateSyncMessage = nil
            lastPrivateSyncAt = Date()
            isProcessingPrivateSyncQueue = false
            applyRemotePrivateIfSafe()
        } else {
            privateSyncState = .pending
        }
    }

    /// 使用者按「重新同步」：先重試失敗操作，再下載雲端私人清單，最後用現有 ID 上傳本機最新資料
    func resyncPrivateData() async {
        guard let user = firestore.currentUser else {
            privateSyncState = .failed
            privateSyncMessage = "尚未登入 Google 帳戶，請先登入再重新同步"
            return
        }
        privateSyncState = .syncing
        privateSyncMessage = nil
        await processPrivateSyncQueue()
        if privateSyncState == .failed { return }
        let downloaded = await downloadPrivateData()
        if !downloaded { return }
        do {
            let privateLists = lists.filter { !mergedSharedIds.contains($0.id ?? "") }
            let privateItems = items.filter { !mergedSharedIds.contains($0.listId) }
            try await firestore.syncPrivateData(lists: privateLists, items: privateItems, userId: user.uid)
            privateSyncState = pendingPrivateSyncOperations.isEmpty ? .success : .pending
            privateSyncMessage = nil
            lastPrivateSyncAt = Date()
        } catch {
            privateSyncState = .failed
            privateSyncMessage = "私人清單同步失敗：\(error.localizedDescription)"
            sharedSyncError = privateSyncMessage
            enqueuePrivateFullSync()
        }
    }

    // MARK: - Shopping Item CRUD
    // 共享（協作）清單嘅項目寫去 sharedLists/{id}/items；私人清單寫去 users/{uid}/items。
    private func pushSharedUpdate(_ item: ShoppingItem) {
        guard let user = firestore.currentUser else { return }
        let listId = item.listId
        Task {
            do {
                try await firestore.updateSharedItem(item, listId: listId, user: user)
            } catch {
                sharedSyncError = "同步到協作清單失敗：\(error.localizedDescription)"
            }
        }
    }

    private func pushSharedCreate(_ item: ShoppingItem) {
        guard let user = firestore.currentUser else { return }
        let listId = item.listId
        Task {
            do {
                _ = try await firestore.createSharedItem(item, listId: listId, user: user)
            } catch {
                sharedSyncError = "新增到協作清單失敗：\(error.localizedDescription)"
            }
        }
    }

    private func pushItemUpdate(_ item: ShoppingItem) {
        if isCloudSharedList(item.listId) {
            pushSharedUpdate(item)
        } else {
            enqueuePrivateUpsertItem(item)
        }
    }

    func togglePurchased(_ item: ShoppingItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isPurchased.toggle()
        items[idx].updatedAt = Date()
        saveGuestSnapshot()
        pushItemUpdate(items[idx])
    }

    func adjustItemQuantity(_ item: ShoppingItem, delta: Int) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].quantity = min(999, max(1, items[idx].quantity + delta))
        items[idx].updatedAt = Date()
        saveGuestSnapshot()
        pushItemUpdate(items[idx])
    }

    func addItem(
        name: String,
        category: String = "其他",
        quantity: Int = 1,
        unit: String = "個",
        price: Double? = nil,
        notes: String? = nil,
        storeName: String? = nil,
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
                storeName: storeName,
                expiryDate: expiryDate,
                createdAt: createdAt,
                updatedAt: Date()
            )
            items.insert(newItem, at: 0)
            if isCloudSharedList(targetListId) {
                pushSharedCreate(newItem)
            } else {
                enqueuePrivateUpsertItem(newItem)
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
        storeName: String? = nil,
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
        items[idx].storeName = storeName
        items[idx].isPurchased = isPurchased
        items[idx].createdAt = createdAt
        items[idx].expiryDate = expiryDate
        items[idx].updatedAt = Date()
        saveGuestSnapshot()
        pushItemUpdate(items[idx])
    }

    func deleteItem(_ item: ShoppingItem) {
        guard let targetId = item.id else { return }
        let listId = item.listId
        items.removeAll { $0.id == targetId }
        saveGuestSnapshot()
        if isCloudSharedList(listId) {
            Task {
                do { try await firestore.deleteSharedItem(itemId: targetId, listId: listId) }
                catch { sharedSyncError = "由協作清單刪除失敗：\(error.localizedDescription)" }
            }
        } else {
            enqueuePrivateDeleteItem(id: targetId)
        }
    }

    // MARK: - Storage Inventory
    func moveStorageItemToShoppingList(_ storage: StorageItem) {
        addItem(name: storage.name, category: storage.category, quantity: max(1, storage.quantity), unit: storage.unit ?? "個")
    }

    func addStorageItem(name: String, category: String, quantity: Int, unit: String, notes: String? = nil, expiryDate: Date? = nil) {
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
        checkLowStockAutoAdd()
        // v68：到期日只存本地（StorageExpiryStore），唔入 StorageItem／Firestore
        if let expiryDate, let itemId = item.id {
            setStorageExpiry(itemId: itemId, expiryDate: expiryDate)
        }
    }


    /// v95 掃收據自動入存貨（Android v54.58）：同一張收據只入一次；
    /// 同名收據行先合併，存貨已有同名就加數量（唔覆寫到期日／分類／單位），
    /// 新存貨用估計分類同到期日（用戶可喺存貨頁改）。
    func addReceiptLinesToStorage(receipt: ScannedReceipt, lines: [ReceiptLineItem]) -> (added: Int, updated: Int, alreadyDone: Bool) {
        let receiptId = receipt.id.trimmingCharacters(in: .whitespacesAndNewlines)
        if !receiptId.isEmpty, ReceiptStorageImportStore.hasImported(receiptId: receiptId) {
            return (0, 0, true)
        }
        // 同名收據行先合併數量（大小寫／空白唔計），先入存貨。
        var merged: [ReceiptLineItem] = []
        var mergedIndexByKey: [String: Int] = [:]
        for line in lines {
            let name = line.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { continue }
            let key = name.lowercased()
            if let idx = mergedIndexByKey[key] {
                merged[idx].quantity += max(1, line.quantity)
            } else {
                var copy = line
                copy.name = name
                copy.quantity = max(1, line.quantity)
                mergedIndexByKey[key] = merged.count
                merged.append(copy)
            }
        }
        guard !merged.isEmpty else { return (0, 0, false) }
        var added = 0
        var updated = 0
        for line in merged {
            let key = line.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let idx = storageItems.firstIndex(where: {
                $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
            }) {
                storageItems[idx].quantity = max(0, storageItems[idx].quantity + line.quantity)
                storageItems[idx].updatedAt = Date()
                persistStorageItems()
                checkLowStockAutoAdd()
                updated += 1
            } else {
                let category = ReceiptToStorageLogic.guessCategory(itemName: line.name)
                addStorageItem(
                    name: line.name,
                    category: category,
                    quantity: line.quantity,
                    unit: "個",
                    expiryDate: ReceiptToStorageLogic.estimatedExpiryDate(category: category)
                )
                added += 1
            }
        }
        if !receiptId.isEmpty {
            ReceiptStorageImportStore.markImported(receiptId: receiptId)
        }
        return (added, updated, false)
    }

    /// v68 設定／清除存放商品到期日（本地 only，唔同步）
    func setStorageExpiry(itemId: String, expiryDate: Date?) {
        if let expiryDate {
            let millis = Int64(expiryDate.timeIntervalSince1970 * 1000)
            StorageExpiryStore.saveExpiry(itemId: itemId, expiryMillis: millis)
            storageExpiries[itemId] = millis
        } else {
            StorageExpiryStore.clearExpiry(itemId: itemId)
            storageExpiries.removeValue(forKey: itemId)
        }
    }

    /// v68 到期清單 entries：未購清單商品（已有到期日）＋存貨（本地到期日），
    /// 只包括已過期或者 3 日內到期，按到期日由近到遠（同 Android v54.20 一致）
    func expiryListEntries() -> [ExpiryListEntry] {
        let shopping: [ExpiryListEntry] = items.compactMap { item in
            guard !item.isPurchased, let expiry = item.expiryDate else { return nil }
            let millis = Int64(expiry.timeIntervalSince1970 * 1000)
            let days = StorageExpiryStore.daysUntilExpiry(expiryMillis: millis)
            guard days <= 3 else { return nil }
            return ExpiryListEntry(
                name: item.name,
                expiryMillis: millis,
                daysLeft: days,
                source: .list,
                shoppingItem: item
            )
        }
        let storage: [ExpiryListEntry] = storageItems.compactMap { item in
            guard let itemId = item.id, let millis = storageExpiries[itemId] else { return nil }
            let days = StorageExpiryStore.daysUntilExpiry(expiryMillis: millis)
            guard days <= 3 else { return nil }
            return ExpiryListEntry(
                name: item.name,
                expiryMillis: millis,
                daysLeft: days,
                source: .storage,
                storageItem: item
            )
        }
        return (shopping + storage).sorted { $0.daysLeft < $1.daysLeft }
    }

    // MARK: - 存貨低水位提醒 (v69, Android v54.22)
    func lowStockLevel(for storage: StorageItem) -> Int {
        lowStockSettings.level(for: storage.id)
    }

    func isLowStock(_ storage: StorageItem) -> Bool {
        storage.quantity <= lowStockLevel(for: storage)
    }

    /// 低水位存貨（數量最少排先，首頁橫幅同低水位頁共用）
    var lowStockItems: [StorageItem] {
        storageItems.filter { isLowStock($0) }
            .sorted { $0.quantity < $1.quantity }
    }

    func setLowStockLevel(itemId: String?, level: Int) {
        guard let itemId, !itemId.isEmpty else { return }
        lowStockSettings.levels[itemId] = min(99, max(0, level))
        LowStockStore.save(lowStockSettings)
        checkLowStockAutoAdd()
    }

    func setLowStockAutoAdd(_ enabled: Bool) {
        lowStockSettings.autoAdd = enabled
        LowStockStore.save(lowStockSettings)
        if enabled { checkLowStockAutoAdd() }
    }

    /// 手動由低水位頁加入清單（同 Android 一致：附「存貨低水位（剩 X）」備註）
    func addLowStockItemToList(_ storage: StorageItem) {
        addItem(
            name: storage.name,
            category: storage.category,
            quantity: 1,
            unit: storage.unit ?? "個",
            notes: "存貨低水位（剩 \(storage.quantity)）"
        )
    }

    /// 自動加入檢查：開關開咗先做；每件低水位存貨每個 episode 只自動
    /// 加入一次，清單已有同名未購商品就跳過（但一樣標記 episode，
    /// 唔會之後重複試）；數量升返高過提醒水平就重置 episode。
    func checkLowStockAutoAdd() {
        var changed = false
        // 重置已升返高過水平（或者已刪除）嘅 episode
        let stillLowIds = Set(storageItems.filter { isLowStock($0) }.compactMap(\.id))
        let pruned = lowStockSettings.autoAddedIds.filter { stillLowIds.contains($0) }
        if pruned.count != lowStockSettings.autoAddedIds.count {
            lowStockSettings.autoAddedIds = pruned
            changed = true
        }
        if lowStockSettings.autoAdd, activeList != nil {
            for storage in storageItems where isLowStock(storage) {
                guard let itemId = storage.id,
                      !lowStockSettings.autoAddedIds.contains(itemId) else { continue }
                let alreadyListed = items.contains {
                    $0.listId == activeList?.id && !$0.isPurchased && $0.name == storage.name
                }
                if !alreadyListed {
                    addLowStockItemToList(storage)
                }
                lowStockSettings.autoAddedIds.append(itemId)
                changed = true
            }
        }
        if changed { LowStockStore.save(lowStockSettings) }
    }

    func adjustStorageQuantity(_ storage: StorageItem, delta: Int) {
        guard let idx = storageItems.firstIndex(where: { $0.id == storage.id }) else { return }
        storageItems[idx].quantity = max(0, storageItems[idx].quantity + delta)
        storageItems[idx].updatedAt = Date()
        persistStorageItems()
        checkLowStockAutoAdd()
    }

    func deleteStorageItem(_ id: String?) {
        guard let id else { return }
        storageItems.removeAll { $0.id == id }
        persistStorageItems()
        // v68：刪存貨一併清走本地到期日
        setStorageExpiry(itemId: id, expiryDate: nil)
        // v69：刪存貨一併清走低水位設定
        lowStockSettings.levels.removeValue(forKey: id)
        lowStockSettings.autoAddedIds.removeAll { $0 == id }
        LowStockStore.save(lowStockSettings)
    }

    func toggleCategoryCollapse(_ category: String) {
        if collapsedCategories.contains(category) {
            collapsedCategories.remove(category)
        } else {
            collapsedCategories.insert(category)
        }
    }

    // MARK: - List Management
    func createList(name: String, colorHex: String, iconName: String = "cart", budget: Double?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let newList = ShoppingList(
            id: UUID().uuidString,
            userId: firestore.currentUser?.uid ?? "guest_user",
            name: trimmed,
            colorHex: colorHex,
            iconName: iconName,
            budget: budget,
            createdAt: Date(),
            updatedAt: Date()
        )
        lists.append(newList)
        activeListId = newList.id ?? ""
        saveGuestSnapshot()
        enqueuePrivateUpsertList(newList)
    }

    func updateList(id: String, name: String, colorHex: String, iconName: String? = nil, budget: Double?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = lists.firstIndex(where: { $0.id == id }) else { return }
        lists[idx].name = trimmed
        lists[idx].colorHex = colorHex
        if let iconName { lists[idx].iconName = iconName }
        lists[idx].budget = budget
        lists[idx].updatedAt = Date()
        saveGuestSnapshot()
        if isCloudSharedList(id) {
            Task {
                do { try await firestore.updateSharedListMeta(listId: id, name: trimmed, colorHex: colorHex, budget: budget) }
                catch { sharedSyncError = "更新協作清單失敗：\(error.localizedDescription)" }
            }
        } else {
            enqueuePrivateUpsertList(lists[idx])
        }
    }

    func deleteList(id: String) {
        // 協作清單唔可以當私人清單刪除：非建立者 = 退出；建立者 = 提示
        if isCloudSharedList(id) {
            if let shared = sharedLists.first(where: { $0.id == id }) {
                Task { await leaveSharedList(shared) }
            }
            return
        }
        lists.removeAll { $0.id == id }
        items.removeAll { $0.listId == id }
        if lists.isEmpty {
            // 最後一份清單都可以刪（同 Android 一樣）：唔再自動建返預設清單，留返空白狀態等用家再建立
            activeListId = ""
        } else if activeListId == id || !lists.contains(where: { $0.id == activeListId }) {
            activeListId = lists.first?.id ?? ""
        }
        saveGuestSnapshot()
        // FirestoreService.deleteList 會連同該清單嘅私人商品一齊刪除；失敗會保留待重試操作
        enqueuePrivateDeleteList(id: id)
    }

    func clearPurchasedInActiveList() {
        guard let targetListId = activeList?.id else { return }
        let purchased = items.filter { $0.listId == targetListId && $0.isPurchased }
        items.removeAll { $0.listId == targetListId && $0.isPurchased }
        saveGuestSnapshot()
        if isCloudSharedList(targetListId) {
            Task {
                for item in purchased {
                    guard let id = item.id else { continue }
                    do { try await firestore.deleteSharedItem(itemId: id, listId: targetListId) }
                    catch { sharedSyncError = "清除已購買項目失敗：\(error.localizedDescription)" }
                }
            }
        } else {
            // 私人清單都要同步刪除雲端已購買商品，唔可以只刪本機陣列
            enqueuePrivateDeleteItems(ids: purchased.compactMap { $0.id })
        }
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
    func addCustomPreset(name: String, category: String, unit: String = "個", price: Double? = nil, emoji: String = "🛒") {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = QuickPresetItem(id: UUID().uuidString, name: trimmed, category: category, unit: unit, defaultPrice: price, emoji: emoji)
        quickPresets.insert(preset, at: 0)
        persistPresets()
    }

    func updatePreset(_ preset: QuickPresetItem) {
        guard let idx = quickPresets.firstIndex(where: { $0.id == preset.id }) else { return }
        quickPresets[idx] = preset
        persistPresets()
    }

    func restoreDefaultPresets() {
        quickPresets = Self.defaultHKPresets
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
        PriceNotificationService.updateWatches { latest in
            latest.removeAll { $0.searchKeyword.lowercased() == trimmed.lowercased() }
            latest.insert(watch, at: 0)
        }
        priceWatches = PriceNotificationService.loadWatches()
        // v68 價錢走勢：加入追蹤嗰次查到價，即刻記錄第一個本地快照
        if let watchId = watch.id, wQuote != nil || pQuote != nil {
            PriceHistoryStore.recordSnapshot(
                watchId: watchId,
                wellcomePrice: wQuote?.price,
                parknshopPrice: pQuote?.price,
                lowestPrice: lowest,
                atMillis: nowMs
            )
            refreshPriceHistory()
        }
        // 第一次加入價格追蹤時申請本地通知權限（背景查價跌價時出通知）
        PriceNotificationService.requestAuthorization()
        PriceNotificationService.scheduleNextCheck()
    }

    func refreshAllPriceWatches() async {
        // 查價前先讀最新儲存，避免用舊記憶體資料覆蓋背景查價啱啱更新嘅通知狀態
        priceWatches = PriceNotificationService.loadWatches()
        var updatedWatches: [PriceWatch] = []
        for watch in priceWatches {
            let quotes = await SupermarketPriceService.shared.searchPrices(keyword: watch.searchKeyword)
            let (updated, alert, priceDrop) = PriceNotificationService.evaluate(watch, quotes: quotes)
            updatedWatches.append(updated)
            if let alert {
                await PriceNotificationService.postNotification(
                    title: alert.title,
                    body: alert.body,
                    identifier: "price-\(updated.id ?? updated.searchKeyword)",
                    categoryIdentifier: "priceWatch"
                )
            }
            // v87：價錢跌咗即刻通知（同背景 worker 共用同一去重路徑）
            if let priceDrop {
                await PriceNotificationService.notifyPriceDropIfNew(watch: updated, drop: priceDrop)
            }
        }
        PriceNotificationService.saveUpdatedWatches(updatedWatches)
        priceWatches = PriceNotificationService.loadWatches()
        // v68：evaluate 已經記錄咗快照，重新載入走勢數據俾卡片／圖表用
        refreshPriceHistory()
    }

    /// v68 重新載入本地價錢歷史（背景查價記錄嘅快照都要反映到 UI）
    func refreshPriceHistory() {
        priceHistory = PriceHistoryStore.loadAll()
    }

    /// v71 開價錢走勢圖時檢查使唔使回填：OPW 商品＋本地點數少過 14 先做。
    /// 未同意過就先問（約 10MB 下載，唔靜靜雞下載）；拒絕過就顯示
    /// 一個細掣畀用戶之後自己撳，唔次次彈。同意咗就背景下載。
    func onPriceTrendOpened(watch: PriceWatch) {
        guard let watchId = watch.id else { return }
        let localCount = PriceHistoryStore.localPointCount(watchId: watchId)
        guard OpwHistoryBackfill.isEligible(watch: watch, localPointCount: localCount) else {
            if opwBackfillState != .loading {
                opwBackfillState = .idle
            }
            return
        }
        let state = OpwHistoryBackfill.loadState()
        if state.consentGranted {
            startOpwBackfill()
        } else if state.consentDeclined {
            opwBackfillState = .declined
        } else {
            opwBackfillState = .needsConsent
        }
    }

    /// 用戶同意下載回填（首次同意或之後撳載入掣）。
    func acceptOpwBackfill() {
        OpwHistoryBackfill.grantConsent()
        startOpwBackfill()
    }

    /// 用戶暫時唔下載：記低，之後唔再彈，只留一個細掣。
    func declineOpwBackfill() {
        OpwHistoryBackfill.declineConsent()
        opwBackfillState = .declined
    }

    private func startOpwBackfill() {
        if opwBackfillRunning { return }
        opwBackfillRunning = true
        opwBackfillState = .loading
        let watches = priceWatches
        Task.detached(priority: .utility) {
            let ok = await OpwHistoryBackfill.run(watches: watches)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.refreshPriceHistory()
                self.opwBackfillState = ok ? .done : .unavailable
                self.opwBackfillRunning = false
            }
        }
    }

    /// v68 某件追蹤商品嘅走勢摘要（過去 30 日最低＋sparkline 點）
    func priceTrendSummary(for watch: PriceWatch) -> PriceTrendSummary {
        guard let watchId = watch.id else { return PriceTrendSummary() }
        return PriceTrendSummary.from(points: priceHistory[watchId] ?? [])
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
        PriceNotificationService.upsertWatch(priceWatches[idx])
        priceWatches = PriceNotificationService.loadWatches()
    }

    func deletePriceWatch(id: String?) {
        guard let id else { return }
        PriceNotificationService.deleteWatch(id: id)
        priceWatches = PriceNotificationService.loadWatches()
        // v68：移除追蹤一併清走本地價錢歷史
        PriceHistoryStore.removeWatch(watchId: id)
        refreshPriceHistory()
    }

    // MARK: - Shared Lists Live Sync
    /// 雲端協作清單（排除只存在本機嘅訪客假清單）
    func isCloudSharedList(_ id: String?) -> Bool {
        guard let id else { return false }
        return sharedLists.contains { $0.id == id && $0.ownerId != "guest_user" && !$0.isDissolved }
    }

    /// 開始監聽：我所屬嘅協作清單 + 每份清單嘅項目。Android 改動會即時反映到 iOS，反之亦然。
    func startSharedSync() {
        guard let uid = firestore.currentUser?.uid else { return }
        sharedListListener?.remove()
        sharedListListener = firestore.observeSharedLists(
            userId: uid,
            onChange: { [weak self] remote in
                guard let self else { return }
                self.sharedSyncError = nil
                let guestLocal = self.sharedLists.filter { $0.ownerId == "guest_user" }
                self.detectDissolvedSharedLists(previous: self.sharedLists, remote: remote, uid: uid)
                self.handleDissolvedRemoteLists(remote, uid: uid)
                self.sharedLists = remote + guestLocal
                self.persistSharedLists()
                self.syncSharedListsIntoLists()
            },
            onError: { [weak self] error in
                self?.sharedSyncError = "協作清單同步失敗：\(error.localizedDescription)"
            }
        )
    }

    /// 一次性拉取所有協作清單嘅商品同成員（監聽器失效時嘅後備，getDocuments 已驗證可用）
    func refreshSharedData() async {
        guard firestore.currentUser != nil else { return }
        for shared in sharedLists where shared.ownerId != "guest_user" && !shared.isDissolved {
            guard let id = shared.id else { continue }
            do {
                let remoteItems = try await firestore.fetchSharedItems(listId: id)
                items.removeAll { $0.listId == id }
                items.append(contentsOf: remoteItems.sorted { ($0.createdAt ?? Date()) > ($1.createdAt ?? Date()) })
                dedupeItemsById()
                updateSharedItemsCache(listId: id, items: remoteItems)
            } catch {
                sharedSyncError = "協作項目同步失敗：\(error.localizedDescription)"
            }
            do {
                let members = try await firestore.fetchSharedMembers(listId: id)
                sharedMembers[id] = members.sorted { a, b in
                    if (a.role == "owner") != (b.role == "owner") { return a.role == "owner" }
                    return (a.joinedAt ?? Date()) < (b.joinedAt ?? Date())
                }
            } catch {
                sharedSyncError = "協作成員同步失敗：\(error.localizedDescription)"
            }
        }
        await refreshLeftNotices()
    }

    /// 拉取自己建立嘅協作清單嘅退出通知（成員退出時寫入）
    func refreshLeftNotices() async {
        guard let uid = firestore.currentUser?.uid else { return }
        var found: [LeftNoticeItem] = []
        for shared in sharedLists where shared.ownerId == uid && !shared.isDissolved {
            guard let id = shared.id else { continue }
            if let notices = try? await firestore.fetchSharedNotices(listId: id) {
                for notice in notices where notice.type == "memberLeft" {
                    guard let noticeId = notice.id, !noticeId.isEmpty else { continue }
                    found.append(LeftNoticeItem(listId: id, listName: shared.name, memberName: notice.name, noticeId: noticeId))
                }
            }
        }
        let existingIds = Set(pendingLeftNotices.map { $0.noticeId })
        pendingLeftNotices.append(contentsOf: found.filter { !existingIds.contains($0.noticeId) })
    }

    func acknowledgeLeftNotice(_ item: LeftNoticeItem) {
        pendingLeftNotices.removeAll { $0.noticeId == item.noticeId }
        Task { [weak self] in
            try? await self?.firestore.deleteSharedNotice(listId: item.listId, noticeId: item.noticeId)
        }
    }

    /// 處理雲端「已解除」嘅協作清單：未過期就出提示俾成員儲存副本（由雲端複製）；
    /// 超過 30 日就靜默清理，唔再彈提示。
    private func handleDissolvedRemoteLists(_ remote: [SharedList], uid: String) {
        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600)
        for shared in remote where shared.isDissolved {
            guard let id = shared.id, shared.dissolvedBy != uid else { continue }
            if let dissolvedAt = shared.dissolvedAt, dissolvedAt < cutoff {
                if selfInitiatedSharedExitIds.insert(id).inserted {
                    Task { [weak self] in
                        guard let self, let user = self.firestore.currentUser else { return }
                        _ = try? await self.firestore.acknowledgeDissolved(shared: shared, user: user, saveCopy: false)
                        self.sharedLists.removeAll { $0.id == id }
                        self.persistSharedLists()
                        self.syncSharedListsIntoLists()
                    }
                }
                continue
            }
            guard !dissolvedNotices.contains(where: { $0.id == id }) else { continue }
            let liveItems = items.filter { $0.listId == id }.map {
                SharedItemSnapshot(name: $0.name, category: $0.category, quantity: $0.quantity, unit: $0.unit,
                                   price: $0.price, isPurchased: $0.isPurchased, notes: $0.notes, storeName: $0.storeName)
            }
            let snapshot = liveItems.isEmpty ? (sharedItemsCache[id] ?? []) : liveItems
            dissolvedNotices.append(DissolvedSharedNotice(
                id: id, listName: shared.name, colorHex: shared.colorHex, budget: shared.budget,
                iconName: shared.iconName, items: snapshot, detectedAt: Date(), cloudBacked: true
            ))
        }
        persistDissolvedNotices()
    }

    func stopSharedSync() {
        sharedListListener?.remove()
        sharedListListener = nil
        sharedItemListeners.values.forEach { $0.remove() }
        sharedItemListeners = [:]
        sharedMemberListeners.values.forEach { $0.remove() }
        sharedMemberListeners = [:]
        sharedMembers = [:]
        syncSharedListsIntoLists(forceEmpty: true)
    }

    /// 將雲端協作清單合併入 `lists`（令主畫面清單切換器睇到），並為每份清單掛項目監聽
    private func syncSharedListsIntoLists(forceEmpty: Bool = false) {
        let cloud = forceEmpty ? [] : sharedLists.filter { $0.ownerId != "guest_user" && !$0.isDissolved }
        let ids = Set(cloud.compactMap { $0.id })

        // 移除已經唔再屬於我嘅協作清單
        let removed = mergedSharedIds.subtracting(ids)
        if !removed.isEmpty {
            lists.removeAll { removed.contains($0.id ?? "") }
            items.removeAll { removed.contains($0.listId) }
            for id in removed {
                sharedItemListeners[id]?.remove()
                sharedItemListeners[id] = nil
                sharedMemberListeners[id]?.remove()
                sharedMemberListeners[id] = nil
                sharedMembers[id] = nil
            }
        }

        // 先更新 mergedSharedIds，監聽器第一個 snapshot 先唔會俾 guard 擋走
        mergedSharedIds = ids

        for shared in cloud {
            guard let id = shared.id else { continue }
            if let idx = lists.firstIndex(where: { $0.id == id }) {
                lists[idx].name = shared.name
                lists[idx].colorHex = shared.colorHex
                lists[idx].iconName = shared.iconName.isEmpty ? "person.2.fill" : shared.iconName
                lists[idx].budget = shared.budget
            } else {
                lists.append(ShoppingList(
                    id: id,
                    userId: shared.ownerId,
                    name: shared.name,
                    colorHex: shared.colorHex,
                    iconName: shared.iconName.isEmpty ? "person.2.fill" : shared.iconName,
                    budget: shared.budget,
                    createdAt: shared.createdAt,
                    updatedAt: shared.updatedAt
                ))
            }
            if sharedMemberListeners[id] == nil {
                sharedMemberListeners[id] = firestore.observeSharedMembers(
                    listId: id,
                    onChange: { [weak self] members in
                        guard let self, self.mergedSharedIds.contains(id) else { return }
                        self.sharedListenerRetryCount[id] = 0
                        self.sharedMembers[id] = members.sorted { a, b in
                            if (a.role == "owner") != (b.role == "owner") { return a.role == "owner" }
                            return (a.joinedAt ?? Date()) < (b.joinedAt ?? Date())
                        }
                    },
                    onError: { [weak self] error in
                        guard let self else { return }
                        self.sharedSyncError = "協作成員同步失敗：\(error.localizedDescription)"
                        self.sharedMemberListeners[id]?.remove()
                        self.sharedMemberListeners[id] = nil
                        self.recoverSharedListeners(listId: id)
                    }
                )
            }
            if sharedItemListeners[id] == nil {
                sharedItemListeners[id] = firestore.observeSharedItems(
                    listId: id,
                    onChange: { [weak self] remoteItems in
                        guard let self, self.mergedSharedIds.contains(id) else { return }
                        self.sharedListenerRetryCount[id] = 0
                        self.sharedSyncError = nil
                        self.items.removeAll { $0.listId == id }
                        let sorted = remoteItems.sorted { ($0.createdAt ?? Date()) > ($1.createdAt ?? Date()) }
                        self.items.append(contentsOf: sorted)
                        self.dedupeItemsById()
                        self.updateSharedItemsCache(listId: id, items: sorted)
                    },
                    onError: { [weak self] error in
                        guard let self else { return }
                        self.sharedSyncError = "協作項目同步失敗：\(error.localizedDescription)"
                        self.sharedItemListeners[id]?.remove()
                        self.sharedItemListeners[id] = nil
                        self.recoverSharedListeners(listId: id)
                    }
                )
            }
        }
        mergedSharedIds = ids
        dedupeListsById()

        // 清單可以係零份（同 Android 一樣），唔再自動補一份預設清單
        if !lists.contains(where: { $0.id == activeListId }) {
            activeListId = lists.first?.id ?? ""
        }
    }

    // MARK: - Shared Lists & Google Sign-In
    func signInWithGoogle() async throws {
        let user = try await firestore.signInWithGoogle()
        isSignedIn = true
        currentUserEmail = user.email ?? user.displayName ?? "Google 帳戶"
        // 先下載雲端私人清單合併入本機，再上傳合併後嘅結果，避免舊本機資料覆蓋雲端新資料
        await downloadPrivateData()
        // 協作清單屬於雲端共享資料，唔好當成訪客清單上傳去私人空間
        let privateLists = lists.filter { !mergedSharedIds.contains($0.id ?? "") }
        let privateItems = items.filter { !mergedSharedIds.contains($0.listId) }
        do {
            try await firestore.mergeOfflineData(lists: privateLists, items: privateItems, userId: user.uid)
            if pendingPrivateSyncOperations.isEmpty {
                privateSyncState = .success
                privateSyncMessage = nil
                lastPrivateSyncAt = Date()
            }
        } catch {
            privateSyncState = .failed
            privateSyncMessage = "私人清單上傳失敗：\(error.localizedDescription)"
            sharedSyncError = privateSyncMessage
            enqueuePrivateFullSync()
        }
        startSharedSync()
        await refreshSharedData()
    }

    func signOut() {
        stopPrivateSync()
        stopSharedSync()
        try? firestore.signOut()
        isSignedIn = false
        currentUserEmail = "本機離線訪客"
    }

    /// 訪客模式本機協作清單用：產生 4 位數字邀請碼，避開本機已有嘅碼（最多試 20 次）
    private func generateLocalInviteCode() -> String {
        for _ in 0..<20 {
            let code = String((0..<4).map { _ in "0123456789".randomElement()! })
            if !sharedLists.contains(where: { $0.inviteCode == code }) { return code }
        }
        return String((0..<4).map { _ in "0123456789".randomElement()! })
    }

    func upgradeActiveListToShared() async throws -> SharedList {
        guard let current = activeList else {
            throw NSError(domain: "SharedList", code: 400, userInfo: [NSLocalizedDescriptionKey: "請先建立一份清單，再升級為多人協作清單"])
        }
        if isCloudSharedList(current.id), let existing = sharedLists.first(where: { $0.id == current.id }) {
            return existing
        }
        if let existing = sharedLists.first(where: { $0.name == current.name }) {
            // 已有同名協作清單：將本地商品改指向佢並移除私人清單，避免兩份同名清單並存
            if let oldId = current.id, let newId = existing.id, oldId != newId {
                for idx in items.indices where items[idx].listId == oldId {
                    items[idx].listId = newId
                }
                lists.removeAll { $0.id == oldId }
                enqueuePrivateDeleteList(id: oldId)
                dedupeItemsById()
                dedupeListsById()
                syncSharedListsIntoLists()
                activeListId = newId
                saveGuestSnapshot()
            }
            return existing
        }
        let currentItems = items.filter { $0.listId == current.id }
        if let user = firestore.currentUser {
            let created = try await firestore.createSharedList(name: current.name, budget: current.budget, items: currentItems, user: user)
            sharedLists.insert(created, at: 0)
            persistSharedLists()
            // 轉成協作清單：項目已複製去雲端（doc id 同本地相同）。
            // 要先將本地項目改指向新嘅協作清單 ID，先至掛監聽器；如果調轉次序，
            // 監聽器第一個 snapshot 會先加入雲端副本，之後改指向嘅本地項目會同佢重覆。
            if let oldId = current.id, let newId = created.id {
                for idx in items.indices where items[idx].listId == oldId {
                    items[idx].listId = newId
                }
                lists.removeAll { $0.id == oldId }
                // deleteList 會連同舊私人清單嘅商品一齊刪除；失敗會保留待重試操作
                enqueuePrivateDeleteList(id: oldId)
                dedupeItemsById()
            }
            syncSharedListsIntoLists()
            activeListId = created.id ?? lists.first?.id ?? ""
            saveGuestSnapshot()
            return created
        } else {
            let code = generateLocalInviteCode()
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
            syncSharedListsIntoLists()
            activeListId = created.id ?? activeListId
            return created
        } else {
            let code = generateLocalInviteCode()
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
        guard (normalized.count == 4 && normalized.allSatisfy(\.isNumber))
            || ((6...12).contains(normalized.count) && normalized.allSatisfy { $0.isLetter || $0.isNumber }) else {
            throw NSError(domain: "SharedList", code: 400, userInfo: [NSLocalizedDescriptionKey: "請輸入 4 位數字或 6 至 12 位英數字邀請碼"])
        }
        guard let user = firestore.currentUser else {
            throw NSError(domain: "SharedList", code: 401, userInfo: [NSLocalizedDescriptionKey: "加入他人雲端協作清單前，請先於下方登入 Google 帳戶（並確認已配置 Firebase）"])
        }
        let joined = try await firestore.joinSharedList(inviteCode: normalized, user: user)
        if !sharedLists.contains(where: { $0.id == joined.id }) {
            sharedLists.insert(joined, at: 0)
            persistSharedLists()
        }
        syncSharedListsIntoLists()
        await refreshSharedData()
        activeListId = joined.id ?? activeListId
        return joined
    }

    /// 轉存為單人操作清單：項目複製去新嘅私人清單，然後退出（建立者 = 解散）協作清單
    func convertSharedListToPrivate(_ shared: SharedList, dissolve: Bool = true) async throws {
        guard let sharedId = shared.id else { return }
        if shared.ownerId == "guest_user" || firestore.currentUser == nil {
            sharedLists.removeAll { $0.id == sharedId }
            persistSharedLists()
            syncSharedListsIntoLists()
            activeListId = lists.first?.id ?? ""
            saveGuestSnapshot()
            return
        }
        guard let user = firestore.currentUser else {
            throw NSError(domain: "SharedList", code: 401, userInfo: [NSLocalizedDescriptionKey: "請先登入 Google 帳戶"])
        }
        // 自己主動解散／退出，唔好之後再當成「被解散」彈提示
        let leavesSharedList = dissolve || shared.ownerId != user.uid
        if leavesSharedList { selfInitiatedSharedExitIds.insert(sharedId) }
        let result: (list: ShoppingList, items: [ShoppingItem])
        do {
            result = try await firestore.convertSharedListToPrivate(shared: shared, user: user, dissolve: dissolve)
        } catch {
            selfInitiatedSharedExitIds.remove(sharedId)
            throw error
        }
        if !leavesSharedList {
            // 只複製：協作清單保持不變，只係加入新嘅單人清單（同 id 已存在就取代，唔好重覆加入）
            if let rid = result.list.id, let idx = lists.firstIndex(where: { $0.id == rid }) {
                lists[idx] = result.list
            } else {
                lists.append(result.list)
            }
            items.insert(contentsOf: result.items, at: 0)
            dedupeItemsById()
            dedupeListsById()
            activeListId = result.list.id ?? activeListId
            saveGuestSnapshot()
            return
        }
        sharedLists.removeAll { $0.id == sharedId }
        persistSharedLists()
        // 先加入轉存返嚟嘅私人清單，先至同步移除協作清單；如果調轉次序，
        // 協作清單係唯一一份清單時，同步會以為冇晒清單而自動建多一份空嘅預設清單。
        if let rid = result.list.id, let idx = lists.firstIndex(where: { $0.id == rid }) {
            lists[idx] = result.list
        } else {
            lists.append(result.list)
        }
        items.insert(contentsOf: result.items, at: 0)
        dedupeItemsById()
        dedupeListsById()
        syncSharedListsIntoLists()
        activeListId = result.list.id ?? activeListId
        saveGuestSnapshot()
    }

    func regenerateInviteCode(for shared: SharedList) async throws -> String {
        let newCode: String
        if let user = firestore.currentUser, shared.ownerId != "guest_user" {
            newCode = try await firestore.regenerateInviteCode(shared: shared, user: user)
        } else {
            newCode = generateLocalInviteCode()
        }
        if let idx = sharedLists.firstIndex(where: { $0.id == shared.id }) {
            sharedLists[idx].inviteCode = newCode
            persistSharedLists()
        }
        return newCode
    }

    @discardableResult
    // MARK: - 協作清單被解散：保留最後內容，由使用者揀係咪儲存為單人清單
    private func loadSharedItemsCache() {
        if let data = try? Data(contentsOf: sharedItemsCacheURL),
           let decoded = try? JSONDecoder().decode([String: [SharedItemSnapshot]].self, from: data) {
            sharedItemsCache = decoded
        }
    }

    private func loadDissolvedNotices() {
        if let data = try? Data(contentsOf: dissolvedNoticesURL),
           let decoded = try? JSONDecoder().decode([DissolvedSharedNotice].self, from: data) {
            dissolvedNotices = decoded
        }
    }

    private func persistDissolvedNotices() {
        if let data = try? JSONEncoder().encode(dissolvedNotices) {
            try? data.write(to: dissolvedNoticesURL, options: .atomic)
        }
    }

    private func updateSharedItemsCache(listId: String, items remote: [ShoppingItem]) {
        // 解散時建立者先刪商品、後刪清單：空 snapshot 會覆蓋快取，令解除副本變空。
        // 保留最後一份非空快照做副本來源，唔俾空 snapshot 覆蓋。
        if remote.isEmpty, let existing = sharedItemsCache[listId], !existing.isEmpty {
            return
        }
        sharedItemsCache[listId] = remote.map {
            SharedItemSnapshot(name: $0.name, category: $0.category, quantity: $0.quantity, unit: $0.unit,
                               price: $0.price, isPurchased: $0.isPurchased, notes: $0.notes, storeName: $0.storeName)
        }
        if let data = try? JSONEncoder().encode(sharedItemsCache) {
            try? data.write(to: sharedItemsCacheURL, options: .atomic)
        }
    }

    /// 比較「上次已知」同「雲端而家」嘅協作清單：消失咗而又唔係自己退出／解散 = 被建立者解散（或被移出）
    private func detectDissolvedSharedLists(previous: [SharedList], remote: [SharedList], uid: String) {
        let remoteIds = Set(remote.compactMap { $0.id })
        for old in previous {
            guard let id = old.id, old.ownerId != "guest_user", old.memberUids.contains(uid),
                  !remoteIds.contains(id) else { continue }
            if selfInitiatedSharedExitIds.remove(id) != nil { continue }
            guard !dissolvedNotices.contains(where: { $0.id == id }) else { continue }
            let liveItems = items.filter { $0.listId == id }.map {
                SharedItemSnapshot(name: $0.name, category: $0.category, quantity: $0.quantity, unit: $0.unit,
                                   price: $0.price, isPurchased: $0.isPurchased, notes: $0.notes, storeName: $0.storeName)
            }
            let snapshot = liveItems.isEmpty ? (sharedItemsCache[id] ?? []) : liveItems
            dissolvedNotices.append(DissolvedSharedNotice(
                id: id, listName: old.name, colorHex: old.colorHex, budget: old.budget,
                iconName: old.iconName, items: snapshot, detectedAt: Date()
            ))
            sharedItemsCache[id] = nil
        }
        persistDissolvedNotices()
    }

    /// 將被解散嘅協作清單最後內容儲存成使用者自己嘅單人清單
    func saveDissolvedNoticeAsPrivateList(_ notice: DissolvedSharedNotice) {
        // 雲端仲有文件（已解除未清理）：由雲端複製完整內容，並確認退出
        if notice.cloudBacked == true,
           let shared = sharedLists.first(where: { $0.id == notice.id }),
           let user = firestore.currentUser {
            selfInitiatedSharedExitIds.insert(notice.id)
            Task { [weak self] in
                guard let self else { return }
                do {
                    if let result = try await self.firestore.acknowledgeDissolved(shared: shared, user: user, saveCopy: true) {
                        if let rid = result.list.id, let idx = self.lists.firstIndex(where: { $0.id == rid }) {
                            self.lists[idx] = result.list
                        } else {
                            self.lists.append(result.list)
                        }
                        self.items.insert(contentsOf: result.items, at: 0)
                        self.dedupeItemsById()
                        self.dedupeListsById()
                        self.activeListId = result.list.id ?? self.activeListId
                    }
                    self.sharedLists.removeAll { $0.id == notice.id }
                    self.persistSharedLists()
                    self.syncSharedListsIntoLists()
                    self.saveGuestSnapshot()
                    self.dissolvedNotices.removeAll { $0.id == notice.id }
                    self.persistDissolvedNotices()
                } catch {
                    self.selfInitiatedSharedExitIds.remove(notice.id)
                    self.sharedSyncError = "儲存副本失敗：\(error.localizedDescription)"
                }
            }
            return
        }
        // 舊流程（雲端已刪）：用本機快取，ID 固定化避免重複儲存出多份
        let uid = firestore.currentUser?.uid ?? "guest_user"
        let newList = ShoppingList(
            id: "shared-convert-\(notice.id)-\(uid)", userId: uid, name: notice.listName, colorHex: notice.colorHex,
            iconName: notice.iconName ?? "cart", budget: notice.budget, createdAt: Date(), updatedAt: Date()
        )
        if let idx = lists.firstIndex(where: { $0.id == newList.id }) {
            lists[idx] = newList
        } else {
            lists.append(newList)
        }
        var newItems: [ShoppingItem] = []
        for (index, snap) in notice.items.enumerated() {
            newItems.append(ShoppingItem(
                id: firestore.convertedItemId(sharedId: notice.id, sourceItemId: "\(index)|\(snap.name)"),
                userId: uid, listId: newList.id ?? "", name: snap.name,
                category: snap.category, quantity: snap.quantity, unit: snap.unit, price: snap.price,
                isPurchased: snap.isPurchased, notes: snap.notes, storeName: snap.storeName, expiryDate: nil,
                updatedByUid: nil, updatedByName: nil, createdAt: Date(), updatedAt: Date()
            ))
        }
        items.insert(contentsOf: newItems, at: 0)
        dedupeItemsById()
        dedupeListsById()
        activeListId = newList.id ?? activeListId
        saveGuestSnapshot()
        enqueuePrivateUpsertList(newList)
        for item in newItems { enqueuePrivateUpsertItem(item) }
        discardDissolvedNotice(notice)
    }

    func discardDissolvedNotice(_ notice: DissolvedSharedNotice) {
        dissolvedNotices.removeAll { $0.id == notice.id }
        persistDissolvedNotices()
        // 雲端仲有文件：唔儲存都要確認退出，俾最後一位成員可以清理
        if notice.cloudBacked == true,
           let shared = sharedLists.first(where: { $0.id == notice.id }),
           let user = firestore.currentUser {
            selfInitiatedSharedExitIds.insert(notice.id)
            Task { [weak self] in
                guard let self else { return }
                _ = try? await self.firestore.acknowledgeDissolved(shared: shared, user: user, saveCopy: false)
                self.sharedLists.removeAll { $0.id == notice.id }
                self.persistSharedLists()
                self.syncSharedListsIntoLists()
            }
        }
    }

    func leaveSharedList(_ list: SharedList) async -> Bool {
        guard let id = list.id else { return false }
        if let uid = firestore.currentUser?.uid, list.ownerId != "guest_user" {
            if list.ownerId == uid {
                sharedSyncError = "你係呢份協作清單嘅建立者，規則唔容許建立者直接退出（Android 版一樣）。"
                return false
            }
            selfInitiatedSharedExitIds.insert(id)
            do {
                let myName = String((firestore.currentUser?.displayName ?? firestore.currentUser?.email ?? "成員")
                    .trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                try await firestore.leaveSharedList(listId: id, userId: uid,
                                                    userName: myName.isEmpty ? "成員" : myName,
                                                    notifyOwner: true)
            } catch {
                selfInitiatedSharedExitIds.remove(id)
                sharedSyncError = "退出協作清單失敗：\(error.localizedDescription)"
                return false
            }
        }
        sharedLists.removeAll { $0.id == id }
        persistSharedLists()
        syncSharedListsIntoLists()
        // 退出嘅係唯一一份清單時，留返空白狀態（同 Android 一樣，唔自動建預設清單）
        activeListId = lists.first?.id ?? ""
        saveGuestSnapshot()
        return true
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

    @discardableResult
    func restoreFromBackupPayload(_ payload: ShoppingBackupPayload) -> ShoppingBackupPayload {
        guard !payload.lists.isEmpty else { return payload }
        // 舊備份可能含有已刪清單嘅孤兒商品，還原時只保留屬於備份清單嘅商品
        let validListIds = Set(payload.lists.map { $0.id })
        let filteredItems = payload.items.filter { validListIds.contains($0.listId) }
        let filteredPayload = ShoppingBackupPayload(
            version: payload.version,
            app: payload.app,
            exportedAt: payload.exportedAt,
            userId: payload.userId,
            userEmail: payload.userEmail,
            totalLists: payload.lists.count,
            totalItems: filteredItems.count,
            lists: payload.lists,
            items: filteredItems
        )
        self.lists = payload.lists.map {
            ShoppingList(id: $0.id, userId: payload.userId, name: $0.name, colorHex: $0.colorHex, iconName: $0.iconName, budget: $0.budget)
        }
        self.items = filteredItems.map {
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
        return filteredPayload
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
            self.quickPresets = decoded.map { preset in
                var p = preset
                if p.emoji == nil { p.emoji = Self.guessPresetEmoji(name: p.name) }
                return p
            }
        } else {
            self.quickPresets = Self.defaultHKPresets
        }
        // 價格追蹤同背景查價共用 PriceNotificationService 儲存入口，避免前景／背景互相覆蓋
        self.priceWatches = PriceNotificationService.loadWatches()
        // v68：本地價錢歷史＋存貨到期日（都只存手機）
        self.priceHistory = PriceHistoryStore.loadAll()
        self.storageExpiries = StorageExpiryStore.loadAll()
        // v69：存貨低水位提醒設定（只存手機）
        self.lowStockSettings = LowStockStore.load()
        if let decoded = decodeStore([CustomCategory].self, fileURL: categoriesFileURL, defaultsKey: categoriesDefaultsKey) {
            self.customCategories = decoded
        }
        if let decoded = decodeStore([SharedList].self, fileURL: sharedFileURL, defaultsKey: sharedDefaultsKey) {
            self.sharedLists = decoded
        }
        if let decoded = decodeStore([StorageItem].self, fileURL: storageFileURL, defaultsKey: storageDefaultsKey) {
            self.storageItems = decoded
        }
        if let decoded = decodeStore([StoreTag].self, fileURL: storeTagsFileURL, defaultsKey: storeTagsDefaultsKey) {
            self.storeTags = decoded
        } else {
            self.storeTags = StoreTag.defaults
        }
    }

    private func persistStoreTags() {
        encodeStore(storeTags, fileURL: storeTagsFileURL, defaultsKey: storeTagsDefaultsKey)
    }

    /// 店舖代表色（v70：用 displayColorHex，舊預設色顯示時自動轉百佳藍／惠康紅；
    /// 搵唔到標籤時百佳／惠康用品牌色，其他用灰色）
    func storeColorHex(for name: String?) -> String {
        guard let name, !name.isEmpty else { return "#868E96" }
        if let tag = storeTags.first(where: { $0.name == name }) {
            return tag.displayColorHex
        }
        if name == "百佳" { return "#005EB8" }
        if name == "惠康" { return "#E31837" }
        return "#868E96"
    }

    func addStoreTag(name: String, colorHex: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !storeTags.contains(where: { $0.name == trimmed }) else { return }
        storeTags.append(StoreTag(name: trimmed, colorHex: colorHex))
        persistStoreTags()
    }

    /// 改店舖名／代表色；改名會同步更新已有商品嘅店舖名
    func updateStoreTag(oldName: String, newName: String, colorHex: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = storeTags.firstIndex(where: { $0.name == oldName }) else { return }
        if trimmed != oldName, storeTags.contains(where: { $0.name == trimmed }) { return }
        storeTags[idx] = StoreTag(name: trimmed, colorHex: colorHex)
        persistStoreTags()
        if trimmed != oldName {
            var changed = false
            for i in items.indices where items[i].storeName == oldName {
                items[i].storeName = trimmed
                items[i].updatedAt = Date()
                pushItemUpdate(items[i])
                changed = true
            }
            if changed { saveGuestSnapshot() }
        }
    }

    /// 刪除店舖標籤（商品上面嘅店舖名文字保留，標籤會變灰色）
    func deleteStoreTag(name: String) {
        storeTags.removeAll { $0.name == name }
        persistStoreTags()
    }

    private func persistPresets() {
        encodeStore(quickPresets, fileURL: presetsFileURL, defaultsKey: presetsDefaultsKey)
    }

    private func persistPriceWatches() {
        // 安全版：按 id + updatedAt 合併到最新儲存，唔直接成份覆寫（刪除請用 deletePriceWatch）
        PriceNotificationService.mergeSaveWatches(priceWatches)
        priceWatches = PriceNotificationService.loadWatches()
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
            // 舊快照可能含有孤兒商品，載入時只保留屬於現有清單嘅商品
            let validListIds = Set(payload.lists.map { $0.id })
            self.items = payload.items.filter { validListIds.contains($0.listId) }.map {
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
            // 冇本機快照／快照係空：留返零份清單（同 Android 一樣），等用家自己建立第一份
            self.lists = []
            self.activeListId = ""
        }
    }

    /// 備份用嘅清單（排除協作合併清單，雲端共享資料唔入本機備份）
    var backupLists: [ShoppingList] {
        lists.filter { !mergedSharedIds.contains($0.id ?? "") }
    }

    /// 備份用嘅商品（只計屬於 backupLists 嘅商品，孤兒商品唔計入）
    var backupItems: [ShoppingItem] {
        let ids = Set(backupLists.compactMap { $0.id })
        return items.filter { ids.contains($0.listId) }
    }

    func makeBackupPayload() -> ShoppingBackupPayload {
        BackupManager.buildPayload(
            lists: backupLists,
            items: backupItems,
            userId: firestore.currentUser?.uid ?? "guest_user",
            userEmail: currentUserEmail
        )
    }

    /// 按商品 id 去重（保留第一個），避免協作同步競態令同一商品出現兩次
    /// 清單按 id 去重：轉存／升級／同步合併後避免同一份清單出現兩次
    private func dedupeListsById() {
        var seen = Set<String>()
        lists.removeAll { list in
            guard let id = list.id, !id.isEmpty else { return false }
            return !seen.insert(id).inserted
        }
    }

    private func dedupeItemsById() {
        var seen = Set<String>()
        items.removeAll { item in
            guard let id = item.id, !id.isEmpty else { return false }
            return !seen.insert(id).inserted
        }
    }

    /// 移除唔屬於任何現有清單嘅孤兒商品（舊版刪清單未刪商品、舊備份還原都可能留低）
    private func pruneOrphanItems() {
        var validIds = Set(lists.compactMap { $0.id })
        validIds.formUnion(sharedLists.compactMap { $0.id })
        validIds.formUnion(mergedSharedIds)
        items.removeAll { !validIds.contains($0.listId) }
    }

    /// 手動定點備份（同 saveGuestSnapshot 一樣排除協作清單，雲端資料唔入本機備份）
    @discardableResult
    func saveManualBackup() throws -> ShoppingBackupPayload {
        let payload = makeBackupPayload()
        try BackupManager.saveManualBackup(payload: payload)
        return payload
    }

    func restoreManualBackup() throws -> ShoppingBackupPayload {
        let payload = try BackupManager.loadManualBackup()
        return restoreFromBackupPayload(payload)
    }

    func saveGuestSnapshot() {
        let payload = makeBackupPayload()
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: guestFileURL, options: .atomic)
        }
        updateWidgetSnapshot()
    }

    /// v76 主頁小工具：將目前清單未購數量寫入 App Group 快照。
    /// saveGuestSnapshot 已經覆蓋加／買／改／刪商品；切換清單同返前景另外叫呢度。
    /// 冇 App Group（例如 Sideloadly 簽名）時靜默跳過，唔影響 App。
    func updateWidgetSnapshot() {
        let unpurchased = items.filter { $0.listId == activeList?.id && !$0.isPurchased }.count
        WidgetSnapshotStore.updateList(name: activeList?.name, unpurchasedCount: unpurchased)
    }

    // MARK: - v67 收據掃描入單（同 Android v54.19 一致；收據只存手機＋Drive，唔經 Firestore）

    var receiptHistory: [ScannedReceipt] = []

    func refreshReceiptHistory() {
        // v96：手動開支唔係收據，收據記錄頁濾走（Android v54.64 對齊）。
        receiptHistory = ReceiptStore.loadRecords().filter { !$0.isManual }
    }

    /// 將收據行加入而家嘅清單：同名行先合併（數量相加，價錢用第一個有價錢嘅）；
    /// 清單上已有嘅未購同名商品唔會重複——有價錢就更新價錢，冇價錢就唔郁。
    /// 回傳 (added, updated, error)：冇清單時 error 有值，其餘情況 nil。
    @discardableResult
    func addReceiptItemsToCurrentList(lines: [ReceiptLineItem], storeName: String) -> (added: Int, updated: Int, error: String?) {
        guard let listId = activeList?.id else {
            return (0, 0, "請先建立至少一個清單，才能新增商品項目")
        }
        let merged = Dictionary(
            grouping: lines.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
            by: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        ).values.map { group -> ReceiptLineItem in
            let first = group[0]
            let totalQty = group.reduce(0) { $0 + max(1, $1.quantity) }
            let unit = group.compactMap(\.unitPrice).first
                ?? group.compactMap(\.lineTotal).first.map { $0 / Double(totalQty) }
            let total = group.compactMap { $0.effectiveTotal() }.reduce(0, +)
            let hasPrice = group.contains { $0.effectiveTotal() != nil }
            return ReceiptLineItem(
                name: first.name,
                quantity: totalQty,
                unitPrice: unit,
                lineTotal: hasPrice ? total : nil,
                rawText: first.rawText,
                needsReview: first.needsReview
            )
        }
        guard !merged.isEmpty else { return (0, 0, nil) }

        var added = 0
        var updated = 0
        for line in merged {
            let unitPrice = line.unitPrice ?? line.lineTotal.map { $0 / Double(max(1, line.quantity)) }
            let normalized = line.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let idx = items.firstIndex(where: {
                $0.listId == listId && !$0.isPurchased
                    && $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalized
            }) {
                if let price = unitPrice, let itemId = items[idx].id {
                    updateItem(
                        id: itemId,
                        name: items[idx].name,
                        category: items[idx].category,
                        quantity: items[idx].quantity,
                        unit: items[idx].unit ?? "個",
                        price: price,
                        notes: items[idx].notes,
                        storeName: items[idx].storeName,
                        isPurchased: false,
                        createdAt: items[idx].createdAt ?? Date(),
                        expiryDate: items[idx].expiryDate
                    )
                    updated += 1
                }
            } else {
                addItem(
                    name: line.name,
                    category: "其他",
                    quantity: line.quantity,
                    unit: "個",
                    price: unitPrice,
                    storeName: storeName.isEmpty ? nil : storeName,
                    targetListIds: [listId]
                )
                added += 1
            }
        }
        return (added, updated, nil)
    }

    /// 儲存收據記錄（JSON）＋相片到手機；已儲存過就覆寫同一份。
    /// 成功回傳已儲存嘅記錄（已補上相片檔名），失敗回傳 nil。
    @discardableResult
    func saveReceiptRecord(_ receipt: ScannedReceipt, image: UIImage?) -> ScannedReceipt? {
        let receiptsBefore = ReceiptStore.loadRecords()
        var record = receipt
        if let image {
            if let fileName = ReceiptStore.saveImage(image, receiptId: receipt.id) {
                record.imageFileName = fileName
            }
        }
        let ok = ReceiptStore.saveRecord(record)
        refreshReceiptHistory()
        if ok {
            // v95：儲存收據後檢查每月預算 80%／100% 本地通知（每門檻每月一次）。
            let receiptsAfter = ReceiptStore.loadRecords()
            Task { await MonthlyBudgetNotifier.checkAfterReceiptChange(before: receiptsBefore, after: receiptsAfter) }
        }
        return ok ? record : nil
    }

    func deleteReceiptRecord(_ receipt: ScannedReceipt) {
        ReceiptStore.deleteRecord(id: receipt.id)
        refreshReceiptHistory()
    }

    /// 將收據相存入系統相簿（需要 NSPhotoLibraryAddUsageDescription，project.yml 已有）。
    func saveReceiptImageToPhotos(_ image: UIImage) async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            let newStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard newStatus == .authorized || newStatus == .limited else { return false }
        } else if status != .authorized && status != .limited {
            return false
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            return true
        } catch {
            return false
        }
    }

    /// 將收據 JSON＋相片上傳去 Google Drive（每次新建檔案，唔覆蓋舊檔；主備份檔唔郁）。
    /// 需要 Google 登入（同手動 Drive 備份一樣）；失敗時拋錯，由呼叫方顯示「收據仍已儲存喺手機」。
    func uploadReceiptToDrive(_ receipt: ScannedReceipt) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let jsonData = try encoder.encode(receipt)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: receipt.createdAt)
        let sanitizedStore = receipt.storeName
            .unicodeScalars
            .filter { (0x4E00...0x9FFF).contains($0.value) || (0x41...0x5A).contains($0.value) || (0x61...0x7A).contains($0.value) || (0x30...0x39).contains($0.value) || $0.value == 0x5F || $0.value == 0x2D }
            .map { String($0) }
            .joined()
        let safeStore = String(sanitizedStore.prefix(20)).isEmpty ? "receipt" : String(sanitizedStore.prefix(20))
        try await BackupManager.uploadReceiptFile(
            fileName: "Receipt_\(safeStore)_\(stamp).json",
            data: jsonData,
            mimeType: "application/json"
        )
        if let imageData = ReceiptStore.imageData(for: receipt) {
            try await BackupManager.uploadReceiptFile(
                fileName: "Receipt_\(safeStore)_\(stamp).jpg",
                data: imageData,
                mimeType: "image/jpeg"
            )
        }
    }
}
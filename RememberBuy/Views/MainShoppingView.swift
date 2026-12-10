import SwiftUI
import Combine
import UIKit

enum ActiveNavDialog: Identifiable {
    case storage, priceCompare, storeMap, priceMonitor, sharedLists
    case presets, managePresets, barcode, aiScan, voice, search, backup, about, newList
    case editList, deleteList, customCategories, shareText, storeBrowse, cheapestNearby
    case receiptScan, receiptHistory, appearance, expenseStats, keywordSubscriptions
    case loyaltyWallet

    var id: Self { self }
}

/// 價格追蹤輪播方向：.forward = 向左滑去下一張，.backward = 向右滑去上一張
private enum WatchCarouselDirection { case forward, backward }

struct MainShoppingView: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var activeDialog: ActiveNavDialog?
    @State private var showAddSheet = false
    @State private var editingItem: ShoppingItem? = nil
    @State private var priceCompareInitialKeyword = ""
    @State private var showMoreMenu = false
    @State private var quickAddText = ""
    @State private var watchCarouselIndex = 0
    /// 價格追蹤輪播而家向邊滑（配合下面的 moveWatchCarousel 一齊改）
    @State private var watchCarouselDirection: WatchCarouselDirection = .forward
    @State private var newItemName = ""
    @State private var newItemCategory = "蔬菜"
    @State private var newItemQty = 1
    @State private var newItemUnit = "個"
    @State private var newItemPrice = ""
    @State private var newItemNotes = ""
    @State private var newItemStoreName: String? = nil
    @State private var showStoreManager = false
    @State private var storeBrowseInitialStore: String? = nil
    @State private var cheapestNearbyItem: ShoppingItem? = nil
    /// v67 「收據掃描入單」：掃描結果底頁（掃描完／由收據記錄撳入都會開）
    /// v68 價錢走勢：撳價格追蹤卡開走勢圖
    @State private var trendWatch: PriceWatch? = nil
    /// v68 到期清單：撳「就快到期」橫幅開
    @State private var showExpiryList = false
    /// v69 存貨低水位：撳淺藍色橫幅開低水位頁
    @State private var showLowStock = false
    /// v69 今日特價：撳語音欄旁邊個掣開
    @State private var showTodaySpecials = false
    /// v81 語音輸入列（直屏，頂欄下面）：重用現有 SpeechRecognizerService + VoiceShoppingDialog 解析／加入流程
    @State private var voiceSpeech = SpeechRecognizerService()
    @State private var voiceLocaleId = VoiceInputLocale.load()
    @State private var showVoiceLanguagePicker = false
    @State private var voiceWasRecording = false
    /// v81：聆聽完傳去語音對話框嘅文字同當時語言（直接撳快速新增欄咪掣開對話框就用空白文字＋而家揀嘅語言）
    @State private var voiceDialogTranscript = ""
    @State private var voiceDialogLocale = VoiceInputLocale.load()
    @State private var receiptResult: ScannedReceipt? = nil
    @State private var receiptResultImage: UIImage? = nil
    @State private var newItemCreatedDate = Date()
    @State private var newItemExpiryDate: Date? = nil
    @State private var newItemIsPurchased = false
    @State private var selectedTargetListIds: Set<String> = []
    @State private var newItemNameError = false
    @State private var showCreatedDatePicker = false
    @State private var showExpiryDatePicker = false

    private let commonUnits = ["個", "隻", "排", "包", "瓶", "盒", "份", "克", "斤", "公斤", "磅", "罐", "條", "顆"]

    /// 超市貨架底圖：先經 UIImage(named:) 搵（asset catalog 或 bundle 根目錄），再 fallback 到 bundle 路徑，確保 loose jpg 都載入到
    private var aisleBackgroundImage: Image {
        if let uiImage = UIImage(named: "supermarket_aisle_bg") {
            return Image(uiImage: uiImage)
        }
        if let path = Bundle.main.path(forResource: "supermarket_aisle_bg", ofType: "jpg"),
           let uiImage = UIImage(contentsOfFile: path) {
            return Image(uiImage: uiImage)
        }
        return Image("supermarket_aisle_bg")
    }

    var body: some View {
        let isLandscape = verticalSizeClass == .compact

        GeometryReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                // 超市貨架背景圖（同 Android 一致：圖片佔上方 46%，漸層淡入底色；v72 暗黑時漸層轉深色壓暗圖片）
                RBColor.darkEspressoBg
                    .ignoresSafeArea()
                aisleBackgroundImage
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height * 0.46)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: RBColor.darkEspressoBg.opacity(0.78), location: 0.0),
                                .init(color: RBColor.darkEspressoBg.opacity(0.14), location: 0.24),
                                .init(color: RBColor.darkEspressoBg.opacity(0.22), location: 0.52),
                                .init(color: RBColor.darkEspressoBg.opacity(0.84), location: 0.78),
                                .init(color: RBColor.darkEspressoBg, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    topIconActionRow

                    // v81 語音輸入列：直屏放喺頂欄下面（拍照上傳／掃碼搜尋 icon 行下面）；
                    // 橫屏左欄已有語音新增 bar，唔重複顯示（同 Android v54.38 一致）
                    if !isLandscape {
                        voiceInputBar
                    }

                    ScrollView {
                        ZStack(alignment: .top) {

                            if isLandscape {
                                HStack(alignment: .top, spacing: 14) {
                                    VStack(spacing: 12) {
                                        priceMonitorBanner
                                        expiryReminderBanner
                                        lowStockBanner
                                        quickAddRow
                                        // 篩選三行共用 4pt 行距（v64 收窄，原本 12pt）
                                        VStack(spacing: 4) {
                                            statusSegmentedPillBar
                                            categoryFilterStrip
                                            storeActionsStrip
                                        }
                                        listActionsStrip
                                    }
                                    .frame(width: min(proxy.size.width * 0.44, 420))

                                    VStack(spacing: 10) {
                                        activeSearchBanner
                                        categoryGroupsStack
                                    }
                                    .padding(.bottom, 88)
                                }
                                .padding(14)
                            } else {
                                VStack(spacing: 12) {
                                    quickAddRow
                                    priceMonitorBanner
                                    expiryReminderBanner
                                    lowStockBanner
                                    // 篩選三行共用 4pt 行距（v64 收窄，原本 12pt）
                                    VStack(spacing: 4) {
                                        statusSegmentedPillBar
                                        categoryFilterStrip
                                        storeActionsStrip
                                    }
                                    listActionsStrip
                                    activeSearchBanner
                                    categoryGroupsStack
                                }
                                .padding(.horizontal, 14)
                                .padding(.top, 20)
                                .padding(.bottom, 92)
                            }
                        }
                    }
                }

                // VividRedCTA Floating Action Button (#EF2B2B)
                Button {
                    openNewItemModal()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 21, weight: .bold))
                        Text(l10n.text("新增", "Add"))
                            .font(.system(size: 19, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(minWidth: 56, minHeight: 54)
                    .background(RBColor.vividRedCTA, in: Capsule())
                    .shadow(color: RBColor.vividRedCTA.opacity(0.32), radius: 12, x: 0, y: 6)
                }
                .padding(.trailing, 18)
                .padding(.bottom, 18)
            }
            .overlay {
                if let dialog = activeDialog {
                    dialogOverlay(for: dialog)
                }
            }
            .overlay {
                if showAddSheet {
                    addItemModal
                }
            }
            .overlay {
                if showStoreManager {
                    StoreManagerDialog { showStoreManager = false }
                }
            }
            .overlay {
                if showMoreMenu {
                    moreMenuOverlay(maxHeight: proxy.size.height)
                }
            }
            .overlay {
                if let watch = trendWatch {
                    PriceTrendDialog(
                        watch: watch,
                        points: vm.priceHistory[watch.id ?? ""] ?? [],
                        isAlreadyTracked: true,
                        onViewDetails: {
                            trendWatch = nil
                            activeDialog = .priceMonitor
                        },
                        backfillState: vm.opwBackfillState,
                        onAcceptBackfill: { vm.acceptOpwBackfill() },
                        onDeclineBackfill: { vm.declineOpwBackfill() },
                        onOpened: { vm.onPriceTrendOpened(watch: watch) },
                        onDismiss: { trendWatch = nil }
                    )
                }
            }
            .overlay {
                if showExpiryList {
                    ExpiryListDialog(
                        entries: vm.expiryListEntries(),
                        onEditShoppingItem: { item in
                            showExpiryList = false
                            openEditModal(for: item)
                        },
                        onEditStorageItem: { _ in
                            showExpiryList = false
                            activeDialog = .storage
                        },
                        onDismiss: { showExpiryList = false }
                    )
                }
            }
            .overlay {
                if showLowStock {
                    LowStockDialog { showLowStock = false }
                }
            }
            .overlay {
                if showTodaySpecials {
                    TodaySpecialsDialog(
                        watches: vm.priceWatches,
                        onAdd: { special, appCategory in
                            guard !vm.lists.isEmpty else {
                                showTodaySpecials = false
                                activeDialog = .newList
                                return false
                            }
                            let storeName = special.chain == .parknshop ? "百佳" : "惠康"
                            vm.addItem(
                                name: special.displayName,
                                category: appCategory,
                                price: special.price,
                                notes: "\(storeName)特價：\(special.offerText)",
                                storeName: storeName
                            )
                            return true
                        },
                        onDismiss: { showTodaySpecials = false }
                    )
                }
            }
            .overlay {
                if let receipt = receiptResult {
                    ReceiptScanResultSheet(receipt: receipt, image: receiptResultImage) {
                        receiptResult = nil
                        receiptResultImage = nil
                    }
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        // v65 「附近邊間最平」：首頁出現／商品名有變就預載 OPW 價錢（首頁唔會彈定位權限）
        .task {
            vm.checkLowStockAutoAdd()
            vm.ensureCheapestNearbyData(itemNames: vm.activeItems.map(\.name))
        }
        .onChange(of: vm.activeItems.map(\.name)) { _, names in
            vm.ensureCheapestNearbyData(itemNames: names)
        }
        // 協作清單被建立者解散：保留最後內容，由使用者揀係咪儲存為自己嘅單人清單
        .alert(
            l10n.text("協作清單已被解散", "Shared list was dissolved"),
            isPresented: Binding(
                get: { !vm.dissolvedNotices.isEmpty },
                set: { _ in }
            ),
            presenting: vm.dissolvedNotices.first
        ) { notice in
            Button(l10n.text("儲存為單人清單", "Save as personal list")) {
                vm.saveDissolvedNoticeAsPrivateList(notice)
            }
            Button(l10n.text("唔需要", "No thanks"), role: .cancel) {
                vm.discardDissolvedNotice(notice)
            }
        } message: { notice in
            Text(l10n.text(
                "「\(notice.listName)」已被建立者解散（或你已不再係成員），無法再同步。已保留最後同步嘅 \(notice.items.count) 項商品，要儲存為你自己嘅單人清單嗎？",
                "'\(notice.listName)' was dissolved by its owner (or you are no longer a member) and can no longer sync. The last synced \(notice.items.count) items were kept. Save them as your own personal list?"))
        }
        // 有成員退出咗自己建立嘅協作清單
        .alert(
            l10n.text("成員已退出", "Member left"),
            isPresented: Binding(
                get: { !vm.pendingLeftNotices.isEmpty },
                set: { _ in }
            ),
            presenting: vm.pendingLeftNotices.first
        ) { item in
            Button(l10n.text("知道", "OK")) {
                vm.acknowledgeLeftNotice(item)
            }
        } message: { item in
            Text(l10n.text(
                "「\(item.memberName)」已退出協力清單「\(item.listName)」。清單同商品會繼續保留。",
                "'\(item.memberName)' left the shared list '\(item.listName)'. The list and its items are kept."))
        }
    }

    /// 商品卡片日期行：今天／昨天／MM/dd（協作清單加埋最後更新者人名）
    private func itemMetaText(_ item: ShoppingItem) -> String {
        var text = itemDateText(item.createdAt)
        if vm.isCloudSharedList(item.listId),
           let name = item.updatedByName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            text += " · \(name)"
        }
        return text
    }

    /// v65 「附近邊間最平」綠色行文字（同 Android 一致：附近最平：百佳 $32 · 0.8km；冇定位就唔顯示距離）
    private func cheapestNearbyLineText(_ line: CheapestNearbyLine) -> String {
        let chain = chainTitle(line.chain, english: l10n.language == .en)
        let price = formatShortPrice(line.price)
        if let meters = line.distanceMeters {
            return l10n.text(
                "附近最平：\(chain) \(price) · \(formatKmDistance(meters))",
                "Cheapest nearby: \(chain) \(price) · \(formatKmDistance(meters))"
            )
        }
        return l10n.text("附近最平：\(chain) \(price)", "Cheapest nearby: \(chain) \(price)")
    }

    private func itemDateText(_ date: Date?) -> String {
        guard let date else { return l10n.text("剛剛", "Just now") }
        let cal = Calendar.current
        let time = DateFormatter()
        time.dateFormat = "HH:mm"
        let timeStr = time.string(from: date)
        if cal.isDateInToday(date) {
            return l10n.text("今天 \(timeStr)", "Today \(timeStr)")
        }
        if cal.isDateInYesterday(date) {
            return l10n.text("昨天 \(timeStr)", "Yesterday \(timeStr)")
        }
        let df = DateFormatter()
        df.dateFormat = cal.component(.year, from: date) == cal.component(.year, from: Date()) ? "MM/dd HH:mm" : "yyyy/MM/dd HH:mm"
        return df.string(from: date)
    }

    private func openNewItemModal() {
        // 未有清單時先叫用家建立清單
        guard !vm.lists.isEmpty else {
            activeDialog = .newList
            return
        }
        editingItem = nil
        newItemName = ""
        newItemCategory = vm.selectedCategory == "全部" ? "蔬菜" : vm.selectedCategory
        newItemQty = 1
        newItemUnit = "個"
        newItemPrice = ""
        newItemNotes = ""
        newItemStoreName = nil
        newItemCreatedDate = Date()
        newItemExpiryDate = nil
        newItemIsPurchased = false
        newItemNameError = false
        selectedTargetListIds = Set([vm.activeList?.id].compactMap { $0 })
        showAddSheet = true
    }

    private func openEditModal(for item: ShoppingItem) {
        editingItem = item
        newItemName = item.name
        newItemCategory = item.category
        newItemQty = max(1, item.quantity)
        newItemUnit = item.unit ?? "個"
        newItemPrice = item.price.map { String(format: "%.2f", $0).replacingOccurrences(of: ".00", with: "") } ?? ""
        newItemNotes = item.notes ?? ""
        newItemStoreName = item.storeName
        newItemCreatedDate = item.createdAt ?? Date()
        newItemExpiryDate = item.expiryDate
        newItemIsPurchased = item.isPurchased
        newItemNameError = false
        selectedTargetListIds = Set([item.listId])
        showAddSheet = true
    }

    @ViewBuilder
    private var activeSearchBanner: some View {
        let q = vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RBColor.amberSolid)
                Text(l10n.text("搜尋篩選：「\(q)」（共 \(vm.activeItems.count) 項）", "Filter: '\(q)' (\(vm.activeItems.count) items)"))
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .lineLimit(1)
                Spacer()
                Button(l10n.text("清除", "Clear")) {
                    vm.searchQuery = ""
                }
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(RBColor.closeCancelButtonBg, in: Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.amberSolid.opacity(0.6), lineWidth: 1))
        }
    }

    // MARK: - Top Row: 14 Circular Action Icons (1:1 Android ShoppingHomeScreen.kt)
    private var topIconActionRow: some View {
        let icons: [(ActiveNavDialog?, String, Color)] = [
            // v67 「收據掃描入單」：掃描收據掣放喺圖示行最前（同 Android v54.19 一致）
            (.receiptScan, "receipt", Color(hex: "#E84C8E")),
            // v74 開支統計（紅色圖表）+ 關鍵字訂閱（藍色鈴），同 Android v54.29/v54.31 一致
            (.expenseStats, "chart.bar.fill", RBColor.wellcomeRed),
            (.keywordSubscriptions, "bell.fill", RBColor.oceanBlueSolid),
            // v75 會員卡錢包（紫色卡 icon，喺訂閱鈴之後），同 Android v54.32 一致
            (.loyaltyWallet, "creditcard.fill", Color(hex: "#8B5CF6")),
            (.storage, "shippingbox.fill", Color(hex: "#12B5BC")),
            (.priceCompare, "storefront.fill", RBColor.oceanBlueSolid),
            (.storeMap, "mappin.circle.fill", RBColor.emeraldSolid),
            (.storeBrowse, "tag.fill", Color(hex: "#E31837")),
            (.aiScan, "camera.viewfinder", RBColor.stampRose),
            (.barcode, "barcode.viewfinder", RBColor.stampIndigo),
            (.priceMonitor, "bell.fill", RBColor.stampApricot),
            (.backup, "cloud.fill", RBColor.emeraldSolid),
            (.presets, "bolt.fill", Color(hex: "#E84C8E")),
            (.search, "magnifyingglass", RBColor.amberSolid),
            (.shareText, "square.and.arrow.up", RBColor.plumSolid),
            (.sharedLists, "person.2.fill", RBColor.coralCTA),
            (nil, "globe", RBColor.burntTerracotta)
        ]

        // v78 頂欄 icon 放大約 25%（圓底 28→35pt、圖示 16→20pt）；
        // icon 行照舊可橫掃，⋮ 固定喺右邊唔跟住掃
        return HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Array(icons.enumerated()), id: \.offset) { _, entry in
                        Button {
                            if let target = entry.0 {
                                if target == .priceCompare { priceCompareInitialKeyword = "" }
                                activeDialog = target
                            } else {
                                l10n.language = (l10n.language == .zhHantHK) ? .en : .zhHantHK
                            }
                        } label: {
                            Image(systemName: entry.1)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 35, height: 35)
                                .background(entry.2, in: Circle())
                        }
                        .frame(minWidth: 38, minHeight: 48)
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, 4)
                .padding(.vertical, 4)
            }

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                    showMoreMenu.toggle()
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 35, height: 35)
                    .background(Color(hex: "#868E96"), in: Circle())
            }
            .frame(minWidth: 38, minHeight: 48)
            .padding(.trailing, 10)
        }
        .background(RBColor.lightPinkTopBar)
    }

    /// ⋮ 選單帳戶列顯示名稱：Google 顯示名稱 → email → 訪客模式
    private var moreMenuAccountName: String {
        if vm.isSignedIn {
            if let name = vm.accountDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
            if let email = vm.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty { return email }
            return l10n.text("Google 帳戶", "Google Account")
        }
        return l10n.text("訪客模式", "Guest Mode")
    }

    // MARK: - 1:1 3-Dots Floating Dropdown Menu Overlay
    private func moreMenuOverlay(maxHeight: CGFloat) -> some View {
        let menuEntries: [(title: String, symbol: String, color: Color, badge: Int?, action: () -> Void)] = [
            (l10n.text("商品存放數量", "Storage Inventory"), "shippingbox.fill", Color(hex: "#12B5BC"), nil, { activeDialog = .storage }),
            (l10n.text("惠康百佳超市格價", "Supermarket Price Check"), "storefront.fill", RBColor.oceanBlueSolid, nil, {
                priceCompareInitialKeyword = ""
                activeDialog = .priceCompare
            }),
            (l10n.text("百佳惠康分店地圖", "Store Map (HK)"), "mappin.circle.fill", RBColor.emeraldSolid, nil, { activeDialog = .storeMap }),
            (l10n.text("各店舖的商品", "Items by Store"), "tag.fill", Color(hex: "#E31837"), nil, { storeBrowseInitialStore = nil; activeDialog = .storeBrowse }),
            (l10n.text("拍照或上載圖片搜尋", "Photo / Image Search"), "camera.viewfinder", RBColor.stampRose, nil, { activeDialog = .aiScan }),
            // v67 「收據掃描入單」（同 Android v54.19 一致）
            (l10n.text("掃描收據", "Scan Receipt"), "receipt", Color(hex: "#E84C8E"), nil, { activeDialog = .receiptScan }),
            (l10n.text("收據記錄", "Receipt History"), "doc.text.fill", RBColor.plumSolid, nil, { activeDialog = .receiptHistory }),
            (l10n.text("每月開支統計", "Monthly Spending"), "chart.bar.fill", RBColor.wellcomeRed, nil, { activeDialog = .expenseStats }),
            (l10n.text("關鍵字特價訂閱", "Keyword Deal Alerts"), "bell.fill", RBColor.oceanBlueSolid, nil, { activeDialog = .keywordSubscriptions }),
            (l10n.text("會員卡錢包", "Membership Card Wallet"), "creditcard.fill", Color(hex: "#8B5CF6"), nil, { activeDialog = .loyaltyWallet }),
            (l10n.text("掃描商品條碼", "Scan Product Barcode"), "barcode.viewfinder", RBColor.oceanBlueSolid, nil, { activeDialog = .barcode }),
            (l10n.text("商品價格追蹤（百佳・惠康特價）", "Price Watch (Deals & Drops)"), "bell.fill", RBColor.stampApricot, vm.priceWatches.count, { activeDialog = .priceMonitor }),
            (l10n.text("資料備份與還原（手機本機 / 雲端）", "Backup & Restore"), "cloud.fill", RBColor.emeraldSolid, nil, { activeDialog = .backup }),
            (l10n.text("一鍵常備快捷", "One-Tap Quick Presets"), "bolt.fill", Color(hex: "#E84C8E"), nil, { activeDialog = .presets }),
            (l10n.text("搜尋商品", "Search Items"), "magnifyingglass", RBColor.amberSolid, nil, { activeDialog = .search }),
            (l10n.text("分享清單", "Share List"), "square.and.arrow.up", RBColor.plumSolid, nil, { activeDialog = .shareText }),
            (l10n.text("多人即時協作", "Real-Time Collaboration"), "person.2.fill", RBColor.coralCTA, nil, { activeDialog = .sharedLists }),
            (l10n.text("外觀設定", "Appearance"), "paintpalette.fill", RBColor.coralCTA, nil, { activeDialog = .appearance }),
            (l10n.language == .zhHantHK ? "Switch to English (切換英文)" : "切換為繁體中文 (Chinese)", "globe", RBColor.burntTerracotta, nil, {
                l10n.language = (l10n.language == .zhHantHK) ? .en : .zhHantHK
            })
        ]

        return ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { showMoreMenu = false }

            VStack(spacing: 0) {
                // 帳戶列（固定置頂，唔會跟住捲走）：已登入顯示 Google 名稱（無名就顯示 email），未登入顯示訪客模式
                HStack(spacing: 10) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(RBColor.oceanBlueSolid, in: Circle())
                    Text(moreMenuAccountName)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .lineLimit(1)
                    Spacer()
                    // v65：未登入時，帳戶列最右邊加珊瑚色「登入」按鈕（同 Android v54.14 一致）；
                    // 撳落去閂選單，再用現有嘅 Google 登入流程（vm.signInWithGoogle）。
                    if !vm.isSignedIn {
                        Button {
                            showMoreMenu = false
                            Task { try? await vm.signInWithGoogle() }
                        } label: {
                            Text(l10n.text("登入", "Sign in"))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(RBColor.coralCTA, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider().overlay(RBColor.darkWarmBorder)

                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(menuEntries.enumerated()), id: \.offset) { _, entry in
                            Button {
                                showMoreMenu = false
                                entry.action()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: entry.symbol)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 26, height: 26)
                                        .background(entry.color, in: Circle())

                                    Text(entry.title)
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle(RBColor.warmIvoryText)
                                        .lineLimit(1)

                                    Spacer()

                                    if let badge = entry.badge, badge > 0 {
                                        Text("\(badge)")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 22, height: 22)
                                            .background(RBColor.stampApricot, in: Circle())
                                            .monospacedDigit()
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                        }

                        Divider().overlay(RBColor.darkWarmBorder).padding(.vertical, 4)

                        morePlainRow(title: l10n.text("管理自訂分類", "Manage Categories"), symbol: "bookmark.fill", tint: RBColor.plumSolid) {
                            activeDialog = .customCategories
                        }
                        morePlainRow(title: l10n.text("管理常備快捷項目", "Manage Quick Presets"), symbol: "slider.horizontal.3", tint: RBColor.warmSandSubtext) {
                            activeDialog = .managePresets
                        }
                        if vm.activeList != nil {
                            morePlainRow(title: l10n.text("編輯清單名稱／預算", "Edit List"), symbol: "pencil", tint: RBColor.warmSandSubtext) {
                                activeDialog = .editList
                            }
                            morePlainRow(title: l10n.text("清除已購買項目", "Clear Purchased"), symbol: "eraser.fill", tint: RBColor.warmSandSubtext) {
                                vm.clearPurchasedInActiveList()
                            }
                            morePlainRow(title: l10n.text("刪除目前清單", "Delete List"), symbol: "trash.fill", tint: RBColor.crimsonSolid) {
                                vm.deleteActiveList()
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                Divider().overlay(RBColor.darkWarmBorder)

                HStack {
                    Button {
                        showMoreMenu = false
                        activeDialog = .about
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 20))
                                .foregroundStyle(RBColor.coralCTA)
                            Text(l10n.text("關於", "About"))
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(RBColor.warmIvoryText)
                            Text("v81.0")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(RBColor.coralCTA)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(RBColor.coralCTA.opacity(0.12), in: Capsule())
                        }
                        .frame(minHeight: 44)
                    }

                    Spacer()

                    if vm.isSignedIn {
                        Button {
                            showMoreMenu = false
                            vm.signOut()
                        } label: {
                            Label(l10n.text("登出", "Sign Out"), systemImage: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(RBColor.warmSandSubtext)
                                .frame(minHeight: 44)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
            }
            .frame(maxWidth: 340, maxHeight: min(maxHeight * 0.84, 580))
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 18, x: 0, y: 8)
            .padding(.top, 52)
            .padding(.trailing, 12)
        }
    }

    private func morePlainRow(title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            showMoreMenu = false
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                Text(title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(tint == RBColor.crimsonSolid ? RBColor.crimsonSolid : RBColor.warmIvoryText)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    /// 以指定方向移動價格追蹤輪播。方向同 index 喺同一個動畫 transaction 入面一齊改，
    /// 新卡由指定方向滑入、舊卡向相反方向滑出；wrap-around（最後一張 → 第一張）
    /// 一樣向左滑，唔會跳返右邊，亦唔會用淡入淡出。
    private func moveWatchCarousel(to index: Int, direction: WatchCarouselDirection) {
        withAnimation(.easeInOut(duration: 0.35)) {
            watchCarouselDirection = direction
            watchCarouselIndex = index
        }
    }

    // MARK: - ExpiryReminderBanner (v68, Android v54.20)
    /// 就快到期橫幅：直接喺價格追蹤卡下面；冇已過期／3 日內到期就唔出現。
    @ViewBuilder
    private var expiryReminderBanner: some View {
        let entries = vm.expiryListEntries()
        let expiredCount = entries.filter { $0.daysLeft < 0 }.count
        let soonCount = entries.filter { $0.daysLeft >= 0 }.count
        if expiredCount > 0 || soonCount > 0 {
            let hasExpired = expiredCount > 0
            let accent = hasExpired ? RBColor.crimsonSolid : RBColor.amberSolid
            let headline: String = {
                if hasExpired && soonCount > 0 {
                    return l10n.text(
                        "到期提醒：\(expiredCount) 項已過期、\(soonCount) 項即將到期",
                        "Expiry Alert: \(expiredCount) expired, \(soonCount) expiring soon"
                    )
                }
                if hasExpired {
                    return l10n.text(
                        "到期提醒：\(expiredCount) 項商品已過期",
                        "Expiry Alert: \(expiredCount) item(s) expired"
                    )
                }
                return l10n.text(
                    "即將到期提醒：\(soonCount) 項商品將於 3 天內到期",
                    "Expiry Reminder: \(soonCount) item(s) expiring within 3 days"
                )
            }()
            let samples = entries.prefix(3).map { entry in
                if entry.daysLeft < 0 {
                    return l10n.text("\(entry.name) 已過期", "\(entry.name) expired")
                }
                if entry.daysLeft == 0 {
                    return l10n.text("\(entry.name) 今日到期", "\(entry.name) due today")
                }
                return l10n.text("\(entry.name) \(entry.daysLeft)日後", "\(entry.name) in \(entry.daysLeft)d")
            }
            Button {
                showExpiryList = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(accent, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .lineLimit(1)
                        if !samples.isEmpty {
                            Text(samples.joined(separator: " · "))
                                .font(.system(size: 14))
                                .foregroundStyle(RBColor.warmIvoryText)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(accent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                // v80 實色卡底（Android v54.37）：同價格追蹤卡一樣用 darkCardSurface token
                //（淺色白色、暗黑深色卡面，唔係硬編白色），14pt 圓角，橙色邊框保留
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(accent, lineWidth: 1.3))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - LowStockBanner (v69, Android v54.22)
    /// 存貨低水位橫幅：價格追蹤卡／到期橫幅下面；冇存貨去到提醒水平就唔出現。
    @ViewBuilder
    private var lowStockBanner: some View {
        let lowItems = vm.lowStockItems
        if !lowItems.isEmpty {
            let samples = lowItems.prefix(3).map { item in
                l10n.text(
                    "\(item.name) 剩\(item.quantity)\(item.unit ?? "")",
                    "\(item.name) \(item.quantity) left"
                )
            }
            Button {
                showLowStock = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "tray.full.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(RBColor.oceanBlueSolid, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l10n.text(
                            "存貨低水位：\(lowItems.count) 項就快用完",
                            "Low stock: \(lowItems.count) item(s) running low"
                        ))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RBColor.oceanBlueSolid)
                        .lineLimit(1)
                        Text(samples.joined(separator: " · "))
                            .font(.system(size: 13))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RBColor.oceanBlueSolid)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RBColor.oceanBlueSolid.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.oceanBlueSolid, lineWidth: 1.3))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - PriceMonitorBanner Carousel
    private var priceMonitorBanner: some View {
        let watches = vm.priceWatches
        let safeIndex = watches.isEmpty ? 0 : watchCarouselIndex % watches.count
        let dotCount = min(watches.count, 8)

        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                Capsule().fill(.white).frame(width: 3, height: 18)
                Image(systemName: "bell")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RBColor.stampRose)
                    .frame(width: 28, height: 28)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8))

                Text(l10n.text("價格追蹤", "Price Watch"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)

                Text(l10n.text("\(watches.count) 特價", "\(watches.count) Deals"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.24), in: Capsule())

                Spacer()

                Button {
                    activeDialog = .priceMonitor
                } label: {
                    Text(l10n.text("管理 (\(watches.count))", "Manage (\(watches.count))"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.22), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.65), lineWidth: 1))
                }
            }

            if let watch = watches.indices.contains(safeIndex) ? watches[safeIndex] : nil {
                // ZStack + clipped：將滑動卡片困喺卡位範圍內，唔會喺滑動期間露出紅色漸變背景外面
                ZStack {
                    HStack(spacing: 10) {
                        Image(systemName: "tag.fill")
                            .foregroundStyle(RBColor.stampApricot)
                            .frame(width: 44, height: 44)
                            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 10))

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(watch.productName)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .lineLimit(1)
                                Text(watch.hasActivePromo ? l10n.text("特價優惠", "Promo") : l10n.text("追蹤中", "Watching"))
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(watch.hasActivePromo ? RBColor.stampApricot : RBColor.oceanBlueSolid, in: Capsule())
                            }
                            if let lowest = watch.lastLowestPrice {
                                let rawStore = watch.lastBestStore ?? "惠康"
                                let storeLabel = l10n.language == .en
                                    ? (rawStore.contains("百佳") ? "PARKnSHOP" : "Wellcome")
                                    : rawStore
                                Text("\(storeLabel) HK$\(lowest, specifier: "%.1f")")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(RBColor.burntTerracotta)
                                    .lineLimit(1)
                            }
                            // v68 價錢走勢：有足夠本地歷史先顯示迷你走勢線＋過去 30 日最低
                            let trend = vm.priceTrendSummary(for: watch)
                            if let lowest30d = trend.lowest30d, trend.sparkPoints.count >= 2 {
                                HStack(spacing: 6) {
                                    PriceSparkline(points: trend.sparkPoints)
                                        .frame(width: 110, height: 18)
                                    Text(l10n.text(
                                        "過去30日最低 \(formatTrendPrice(lowest30d))",
                                        "Lowest in 30 days: \(formatTrendPrice(lowest30d))"
                                    ))
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(RBColor.wellcomeRed)
                                    .lineLimit(1)
                                }
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    .padding(10)
                    .background(RBColor.darkCardSurface.opacity(0.94), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.crimsonSolid.opacity(0.45), lineWidth: 1))
                    .id(safeIndex)
                    // 向左滑輪播：新卡由右邊滑入、舊卡向左邊滑出；向右滑就相反。
                    // 因為新舊卡都係同一個卡位，wrap-around（最後一張 → 第一張）
                    // 一樣係向左滑，唔會跳返去右邊。
                    .transition(.asymmetric(
                        insertion: .move(edge: watchCarouselDirection == .forward ? .trailing : .leading),
                        removal: .move(edge: watchCarouselDirection == .forward ? .leading : .trailing)
                    ))
                    // v68：撳追蹤商品開價錢走勢（管理掣仍然開價格追蹤管理）
                    .onTapGesture { trendWatch = watch }
                    .gesture(
                        DragGesture(minimumDistance: 24)
                            .onEnded { value in
                                guard watches.count > 1 else { return }
                                if value.translation.width < -40 {
                                    moveWatchCarousel(to: (safeIndex + 1) % watches.count, direction: .forward)
                                } else if value.translation.width > 40 {
                                    moveWatchCarousel(to: (safeIndex - 1 + watches.count) % watches.count, direction: .backward)
                                }
                            }
                    )
                }
                .clipped()
            } else {
                Button {
                    activeDialog = .priceMonitor
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.badge")
                            .font(.system(size: 17))
                            .foregroundStyle(.white)
                        Text(l10n.text("尚未設定追蹤商品，點此加入百佳／惠康特價監控", "No tracked items yet — tap to add Price Watch"))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.95))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                }
            }

            HStack {
                Button {
                    if !watches.isEmpty {
                        moveWatchCarousel(to: (safeIndex - 1 + watches.count) % watches.count, direction: .backward)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(RBColor.stampRose)
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.9), in: Circle())
                }
                Spacer()
                HStack(spacing: 4) {
                    if watches.count > 1 {
                        ForEach(0..<dotCount, id: \.self) { idx in
                            Capsule()
                                .fill(idx == safeIndex % dotCount ? .white : .white.opacity(0.45))
                                .frame(width: idx == safeIndex % dotCount ? 12 : 4, height: 4)
                                .onTapGesture {
                                    guard idx != safeIndex else { return }
                                    moveWatchCarousel(to: idx, direction: idx > safeIndex ? .forward : .backward)
                                }
                        }
                    }
                    Text("\(watches.isEmpty ? 0 : safeIndex + 1)/\(watches.count)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.25), in: Capsule())
                        .monospacedDigit()
                }
                Spacer()
                Button {
                    if !watches.isEmpty {
                        moveWatchCarousel(to: (safeIndex + 1) % watches.count, direction: .forward)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(RBColor.stampRose)
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.9), in: Circle())
                }
            }
        }
        .padding(12)
        .background(
            LinearGradient(
                colors: [RBColor.crimsonSolid, RBColor.stampRose.opacity(0.92)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .shadow(color: .black.opacity(0.12), radius: 10, x: 0, y: 4)
        .onReceive(Timer.publish(every: 3.5, on: .main, in: .common).autoconnect()) { _ in
            guard watches.count > 1 else { return }
            moveWatchCarousel(to: (safeIndex + 1) % watches.count, direction: .forward)
        }
    }

    // MARK: - v81 Voice Input Bar (portrait, below top icon row)
    /// 語音輸入列（同 Android v54.38 一致）：藍色咪圓掣 +「語音輸入」+ 語言牌（地球 icon + 粵語／國語／英語）。
    /// 撳咪（或中間文字）即用上次揀嘅語言開始聆聽；聆聽中咪變紅色停止掣，實時顯示辨識緊嘅文字；
    /// 聆聽完自動開語音對話框，解析結果用返現有流程加入清單。撳語言牌開選擇，揀完即用該語言開始聆聽。
    private var voiceInputBar: some View {
        let isRecording = voiceSpeech.isRecording
        let transcript = voiceSpeech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(spacing: 8) {
            Button {
                toggleVoiceInput()
            } label: {
                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(isRecording ? RBColor.crimsonSolid : .white)
                    .frame(width: 40, height: 40)
                    .background(isRecording ? .white : RBColor.oceanBlueSolid, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text(isRecording ? "停止聆聽" : "語音輸入", isRecording ? "Stop Listening" : "Voice Input"))

            Button {
                toggleVoiceInput()
            } label: {
                Text(
                    isRecording
                        ? (transcript.isEmpty ? l10n.text("聆聽中…", "Listening…") : transcript)
                        : l10n.text("語音輸入", "Voice Input")
                )
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            if let err = voiceSpeech.errorMessage, !isRecording {
                Text(err)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(RBColor.crimsonSolid)
                    .lineLimit(1)
                    .frame(maxWidth: 120)
            }

            Button {
                showVoiceLanguagePicker = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                        .font(.system(size: 13, weight: .bold))
                    Text(voiceLocaleShortLabel)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RBColor.oceanBlueSolid, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text("選擇語音語言", "Choose Voice Language"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(isRecording ? RBColor.crimsonSolid : RBColor.darkWarmBorder, lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.top, 2)
        .padding(.bottom, 8)
        .background(RBColor.lightPinkTopBar)
        .onChange(of: voiceSpeech.isRecording) { _, now in
            // 聆聽由開變停：有文字就開語音對話框做解析／加入（重用現有流程）
            if voiceWasRecording && !now {
                let text = voiceSpeech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    voiceDialogTranscript = text
                    voiceDialogLocale = voiceLocaleId
                    activeDialog = .voice
                }
            }
            voiceWasRecording = now
        }
        .sheet(isPresented: $showVoiceLanguagePicker) {
            voiceLanguagePickerSheet
        }
    }

    private var voiceLocaleShortLabel: String {
        let locale = VoiceInputLocale(rawValue: voiceLocaleId) ?? .cantonese
        return locale.shortLabel(isEnglish: l10n.language == .en)
    }

    private func toggleVoiceInput() {
        if voiceSpeech.isRecording {
            voiceSpeech.stopListening()
        } else {
            voiceSpeech.transcript = ""
            voiceSpeech.errorMessage = nil
            let locale = voiceLocaleId
            Task {
                await voiceSpeech.startListening(localeIdentifier: locale)
            }
        }
    }

    /// v81 語言選擇：粵語 zh-HK／國語 zh-TW／英語 en-US；揀完記住並即刻用該語言開始聆聽。
    private var voiceLanguagePickerSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "globe")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(l10n.text("選擇語音語言", "Choose Voice Language"))
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                Spacer()
                Button {
                    showVoiceLanguagePicker = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.onCloseCancelButton)
                        .frame(width: 34, height: 34)
                        .background(RBColor.closeCancelButtonBg, in: Circle())
                }
                .buttonStyle(.plain)
            }

            ForEach(VoiceInputLocale.allCases, id: \.self) { locale in
                Button {
                    voiceLocaleId = locale.rawValue
                    VoiceInputLocale.save(locale.rawValue)
                    showVoiceLanguagePicker = false
                    // 揀完即刻用該語言開始聆聽
                    voiceSpeech.transcript = ""
                    voiceSpeech.errorMessage = nil
                    Task {
                        await voiceSpeech.startListening(localeIdentifier: locale.rawValue)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Text(l10n.text(locale.shortLabel(isEnglish: false), locale.shortLabel(isEnglish: true)))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text("(\(locale.rawValue))")
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.warmSandSubtext)
                        Spacer()
                        if voiceLocaleId == locale.rawValue {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(RBColor.oceanBlueSolid)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(voiceLocaleId == locale.rawValue ? RBColor.oceanBlueSolid.opacity(0.14) : RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Text(l10n.text(
                "提示：如裝置唔支援所選語言，辨識可能會用返預設語言或提示未能辨識。",
                "Note: if the device does not support the chosen language, recognition may fall back to the default language or report that it is unavailable."
            ))
            .font(.system(size: 14))
            .foregroundStyle(RBColor.warmSandSubtext)

            Spacer()
        }
        .padding(18)
        .background(RBColor.darkCardSurface)
        .presentationDetents([.medium])
    }

    // MARK: - InlineQuickAddBar
    /// v69：語音／快速加入欄縮短，旁邊加橙紅色「今日特價」掣
    /// （同 Android v54.21 一致，其他 layout 不變）
    private var quickAddRow: some View {
        HStack(spacing: 8) {
            inlineQuickAddBar
            Button {
                showTodaySpecials = true
            } label: {
                VStack(spacing: 1) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 15, weight: .bold))
                    Text(l10n.text("今日特價", "Specials"))
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .frame(width: 72, height: 52)
                .background(
                    LinearGradient(
                        colors: [RBColor.coralCTA, RBColor.crimsonSolid],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var inlineQuickAddBar: some View {
        HStack(spacing: 8) {
            Button { activeDialog = .voice } label: {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(RBColor.oceanBlueSolid, in: Circle())
            }
            Button { activeDialog = .barcode } label: {
                Image(systemName: "barcode.viewfinder")
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(RBColor.oceanBlueSolid, in: Circle())
            }
            TextField(l10n.text("快速新增品項...", "Quick add item..."), text: $quickAddText)
                .font(.system(size: 17))
                .foregroundStyle(RBColor.warmIvoryText)
                .onSubmit { submitQuickAdd() }

            // v69：「加入」掣底轉圓形，同掃碼掣一樣大（36pt 圓底）
            Button {
                submitQuickAdd()
            } label: {
                Text(l10n.text("加入", "Add"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(width: 36, height: 36)
                    .background(RBColor.coralCTA, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RBColor.darkCardSurface, in: Capsule())
        .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private func submitQuickAdd() {
        let trimmed = quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // 未有清單時先叫用家建立清單，唔好靜靜哋吞咗輸入
        guard !vm.lists.isEmpty else {
            activeDialog = .newList
            return
        }
        let cat = vm.selectedCategory == "全部" ? "其他" : vm.selectedCategory
        vm.addItem(name: trimmed, category: cat)
        quickAddText = ""
    }

    // MARK: - StatusSegmentedPillBar
    private var statusSegmentedPillBar: some View {
        let allCount = vm.totalCount
        let pendingCount = vm.totalCount - vm.purchasedCount
        let boughtCount = vm.purchasedCount

        return HStack(spacing: 6) {
            ForEach(ItemFilterMode.allCases, id: \.self) { mode in
                let active = vm.filterMode == mode
                let count = mode == .all ? allCount : (mode == .pending ? pendingCount : boughtCount)
                let title = mode == .all
                    ? l10n.text("全部", "All")
                    : (mode == .pending ? l10n.text("待購買", "Pending") : l10n.text("已購買", "Bought"))
                Button {
                    vm.filterMode = mode
                } label: {
                    Text("\(title) (\(count))")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(active ? .white : RBColor.onDarkButtonNeutral)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(active ? RBColor.coralCTA : RBColor.darkButtonNeutral, in: Capsule())
                        .monospacedDigit()
                }
            }
        }
        .padding(5)
        .background(RBColor.darkCardSurface, in: Capsule())
        .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    // MARK: - Horizontal Category Filter Chips
    private var categoryFilterStrip: some View {
        let baseCats = ["全部", "蔬菜", "生果", "肉品", "海鮮", "飲料", "零食", "乾貨", "調味料", "日常用品", "冷凍", "其他"]
        let customNames = vm.customCategories.map(\.name).filter { !baseCats.contains($0) }
        let cats = baseCats + customNames
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(cats, id: \.self) { cat in
                    let palette = CategoryPalette.colors(for: cat)
                    let isSelected = vm.selectedCategory == cat
                    Button {
                        vm.selectedCategory = cat
                    } label: {
                        HStack(spacing: 5) {
                            if cat != "全部" {
                                Image(systemName: palette.sfSymbol)
                                    .font(.system(size: 14))
                            }
                            Text(l10n.category(cat))
                                .font(.system(size: 15, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .frame(minHeight: 34)
                        .background(palette.accent.opacity(isSelected ? 1.0 : 0.85), in: Capsule())
                    }
                }
            }
        }
    }

    // MARK: - List Switcher & Actions Row
    // 店舖行：各店舖按鈕（撳入去睇該店舖商品）＋建立／編輯／刪除店舖
    private var storeActionsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if vm.selectedStoreFilter != nil {
                    Button {
                        vm.selectedStoreFilter = nil
                    } label: {
                        Label(l10n.text("全部店舖", "All Stores"), systemImage: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(RBColor.warmMutedHint, in: Capsule())
                    }
                }

                ForEach(vm.storeTags) { tag in
                    let isStoreSelected = vm.selectedStoreFilter == tag.name
                    Button {
                        vm.selectedStoreFilter = isStoreSelected ? nil : tag.name
                    } label: {
                        // v70 店舖價格牌徽章（左尖右直；選中白邊跟牌形）
                        StoreTagBadge(
                            name: tag.name,
                            color: Color(hex: tag.displayColorHex),
                            height: 36,
                            fontSize: 16,
                            isSelected: isStoreSelected,
                            opacity: vm.selectedStoreFilter == nil || isStoreSelected ? 1 : 0.55
                        )
                    }
                }

                Button {
                    showStoreManager = true
                } label: {
                    Label(l10n.text("建立店舖", "New Store"), systemImage: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(RBColor.coralCTA, in: Capsule())
                }

                Button {
                    showStoreManager = true
                } label: {
                    Label(l10n.text("編輯店舖", "Edit Store"), systemImage: "pencil")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(RBColor.plumSolid, in: Capsule())
                }

                Button {
                    showStoreManager = true
                } label: {
                    Label(l10n.text("刪除店舖", "Delete Store"), systemImage: "trash")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(RBColor.crimsonSolid, in: Capsule())
                }
            }
        }
    }

    private var listActionsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(vm.lists) { list in
                    let isSelected = list.id == vm.activeList?.id
                    let displayName = (l10n.language == .en && (list.name == "日常買餸清單" || list.name == "日常購物")) ? "Daily Groceries" : list.name
                    Button {
                        vm.selectedStoreFilter = nil
                        vm.activeListId = list.id ?? ""
                        vm.updateWidgetSnapshot() // v76 小工具跟目前清單
                    } label: {
                        HStack(spacing: 6) {
                            if isSelected {
                                Circle().fill(RBColor.onDarkButtonNeutral).frame(width: 7, height: 7)
                            }
                            Text(displayName)
                                .font(.system(size: 16, weight: .bold))
                            if vm.isCloudSharedList(list.id) {
                                Image(systemName: "person.2.fill")
                                    .font(.system(size: 14, weight: .bold))
                            }
                        }
                        .foregroundStyle(isSelected ? RBColor.onDarkButtonNeutral : .white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(isSelected ? RBColor.darkButtonNeutral : RBColor.coralCTA, in: Capsule())
                    }
                }

                Button {
                    activeDialog = .newList
                } label: {
                    Text(l10n.text("+ 建立新清單", "+ New List"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(RBColor.coralCTA, in: Capsule())
                }

                // v69：編輯清單只喺有目前清單先出現（次序：建立→編輯→刪除→多人協力最後）
                if vm.activeList != nil {
                Button {
                    activeDialog = .editList
                } label: {
                    Label(l10n.text("編輯清單", "Edit"), systemImage: "pencil")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(RBColor.plumSolid, in: Capsule())
                }
                }

                // 零份清單時隱藏「刪除清單」及「多人協力」（冇清單可刪／可分享）
                if !vm.lists.isEmpty {
                    Button {
                        activeDialog = .deleteList
                    } label: {
                        Label(l10n.text("刪除清單", "Delete"), systemImage: "trash")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(RBColor.crimsonSolid, in: Capsule())
                    }

                    Button {
                        activeDialog = .sharedLists
                    } label: {
                        Label(l10n.text("多人協力", "Share"), systemImage: "person.2")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(RBColor.oceanBlueSolid, in: Capsule())
                    }
                }
            }
        }
    }

    // MARK: - CategoryAisleCard Groups
    private var categoryGroupsStack: some View {
        LazyVStack(spacing: 12) {
            if vm.lists.isEmpty {
                // 零份清單狀態（同 Android 一樣）：等用家建立第一份清單
                VStack(spacing: 14) {
                    Image(systemName: "bag.fill")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 92, height: 92)
                        .background(RBColor.coralCTA, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    Text(l10n.text("目前沒有任何清單", "No lists yet"))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Text(l10n.text("請點擊「建立新清單」或「新增」建立您的第一份清單！", "Tap \"+ New List\" or \"Add\" to create your first list!"))
                        .font(.system(size: 15.5))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
            } else if vm.groupedItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "cart.badge.plus")
                        .font(.system(size: 33))
                        .foregroundStyle(RBColor.coralCTA)
                    Text(l10n.text("此清單暫未有購物項目", "No shopping items here yet"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Text(l10n.text("可使用上方快速輸入條、語音、掃碼或點右下角「+ 新增」加入項目", "Use quick add, voice, barcode, or tap + Add below"))
                        .font(.system(size: 15.5))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            }

            ForEach(vm.groupedItems, id: \.category) { group in
                let palette = CategoryPalette.colors(for: group.category)
                let isCollapsed = vm.collapsedCategories.contains(group.category)
                let doneInGroup = group.items.filter(\.isPurchased).count

                VStack(spacing: 0) {
                    Button {
                        vm.toggleCategoryCollapse(group.category)
                    } label: {
                        HStack(spacing: 10) {
                            Capsule().fill(.white).frame(width: 3, height: 18)
                            Image(systemName: palette.sfSymbol)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .frame(width: 30, height: 30)
                                .background(.white, in: RoundedRectangle(cornerRadius: 9))
                            Text(l10n.category(group.category))
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Text("\(doneInGroup) / \(group.items.count)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(.white.opacity(0.22), in: Capsule())
                                .monospacedDigit()
                            Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(palette.accent)
                    }

                    if !isCollapsed {
                        ForEach(group.items) { item in
                            // v80 商品卡直屏 redesign (Android v54.37)：商品名全闊置頂最多兩行；
                            // 第二行 FlowLayout：分類 chip ＋ 數量／單位 pill ＋ 店舖標籤 ＋ 備註 ＋ 價錢（加粗）；
                            // 「附近邊間最平」行全闊最多兩行；底行日期（左）＋ stepper ＋ 查價／編輯／刪除（右）同一行對齊。
                            // 其餘不變：勾選圓圈喺左、已購灰字加刪除線同「已購」徽章、所有掣同行為、顏色次序。
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    Button {
                                        vm.togglePurchased(item)
                                    } label: {
                                        Image(systemName: item.isPurchased ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 27))
                                            .foregroundStyle(item.isPurchased ? RBColor.emeraldSolid : palette.accent)
                                    }

                                    Text(item.name)
                                        .font(.system(size: 16, weight: .bold))
                                        .strikethrough(item.isPurchased)
                                        .foregroundStyle(item.isPurchased ? RBColor.warmMutedHint : RBColor.warmIvoryText)
                                        .lineLimit(2)

                                    if item.isPurchased {
                                        Text(l10n.text("已購", "Bought"))
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2)
                                            .background(RBColor.warmMutedHint, in: Capsule())
                                    }
                                }

                                FlowLayout(spacing: 5) {
                                    HStack(spacing: 3) {
                                        Image(systemName: palette.sfSymbol)
                                            .font(.system(size: 13))
                                        Text(l10n.category(item.category))
                                            .font(.system(size: 14, weight: .semibold))
                                    }
                                    .foregroundStyle(item.isPurchased ? RBColor.warmMutedHint : palette.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background((item.isPurchased ? RBColor.warmMutedHint : palette.accent).opacity(0.12), in: Capsule())
                                    .overlay(Capsule().stroke(item.isPurchased ? RBColor.warmMutedHint.opacity(0.5) : palette.border, lineWidth: 1))

                                    Text("\(item.quantity) \(l10n.unit(item.unit ?? "個"))")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(item.isPurchased ? RBColor.warmMutedHint : palette.accent, in: Capsule())

                                    if let storeName = item.storeName, !storeName.isEmpty {
                                        // v70 店舖價格牌徽章
                                        StoreTagBadge(
                                            name: storeName,
                                            color: item.isPurchased ? RBColor.warmMutedHint : Color(hex: vm.storeColorHex(for: storeName)),
                                            height: 24,
                                            fontSize: 14
                                        )
                                    }

                                    if let notes = item.notes, !notes.isEmpty {
                                        Text("• \(notes)")
                                            .font(.system(size: 12))
                                            .foregroundStyle(RBColor.warmSandSubtext)
                                            .lineLimit(1)
                                    }

                                    if let price = item.price {
                                        Text("HK$\(price * Double(item.quantity), specifier: "%.0f")")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(item.isPurchased ? RBColor.warmMutedHint : palette.accent)
                                            .monospacedDigit()
                                    }
                                }
                                .padding(.leading, 37)

                                // v65 「附近邊間最平」：綠色最平價錢行（已購唔顯示；撳開比較表），全闊最多兩行
                                if !item.isPurchased, let line = vm.cheapestNearbyLine(for: item.name) {
                                    Button {
                                        cheapestNearbyItem = item
                                        activeDialog = .cheapestNearby
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "mappin.and.ellipse")
                                                .font(.system(size: 13))
                                            Text(cheapestNearbyLineText(line))
                                                .font(.system(size: 13.5, weight: .bold))
                                                .lineLimit(2)
                                        }
                                        .foregroundStyle(RBColor.emeraldSolid)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.leading, 37)
                                }

                                // v80 到期日徽章（同 Android 商品卡一致；iOS 卡之前冇）：有到期日就顯示
                                if let expiryDate = item.expiryDate {
                                    let daysLeft = StorageExpiryStore.daysUntilExpiry(expiryMillis: Int64(expiryDate.timeIntervalSince1970 * 1000))
                                    let isUrgent = !item.isPurchased && daysLeft <= 3
                                    let badgeBg: Color = {
                                        if !item.isPurchased && daysLeft < 0 { return RBColor.crimsonSolid }
                                        if !item.isPurchased && daysLeft <= 3 { return RBColor.amberSolid }
                                        return RBColor.darkCardElevated
                                    }()
                                    let badgeText: String = {
                                        if daysLeft < 0 { return l10n.text("已過期", "Expired") }
                                        if daysLeft == 0 { return l10n.text("今日到期", "Due today") }
                                        return l10n.text("\(daysLeft)日後到期", "Due in \(daysLeft)d")
                                    }()
                                    HStack(spacing: 4) {
                                        Image(systemName: "clock")
                                            .font(.system(size: 11))
                                        Text(badgeText)
                                            .font(.system(size: 11.5, weight: isUrgent ? .bold : .medium))
                                    }
                                    .foregroundStyle(isUrgent ? .white : RBColor.warmSandSubtext)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(badgeBg, in: Capsule())
                                    .overlay {
                                        if !isUrgent {
                                            Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 0.8)
                                        }
                                    }
                                    .padding(.leading, 37)
                                }

                                // 底行：日期（左）＋ 數量加減 stepper ＋ 查價／編輯／刪除（右），同一行對齊
                                HStack(spacing: 6) {
                                    // 日期（協作清單加埋最後更新者人名）
                                    HStack(spacing: 4) {
                                        Image(systemName: "calendar")
                                            .font(.system(size: 13))
                                        Text(itemMetaText(item))
                                            .font(.system(size: 14))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(RBColor.warmMutedHint)

                                    Spacer()

                                    HStack(spacing: 6) {
                                        Button {
                                            withAnimation(.easeOut(duration: 0.15)) {
                                                vm.adjustItemQuantity(item, delta: -1)
                                            }
                                        } label: {
                                            Image(systemName: "minus")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(RBColor.onDarkButtonNeutral)
                                                .frame(width: 26, height: 26)
                                                .background(RBColor.darkButtonNeutral, in: Circle())
                                        }
                                        .buttonStyle(.borderless)
                                        Text("\(item.quantity)")
                                            .font(.system(size: 16, weight: .bold))
                                            .monospacedDigit()
                                        Button {
                                            withAnimation(.easeOut(duration: 0.15)) {
                                                vm.adjustItemQuantity(item, delta: 1)
                                            }
                                        } label: {
                                            Image(systemName: "plus")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 26, height: 26)
                                                .background(palette.accent, in: Circle())
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(3)
                                    .background(RBColor.darkCardElevated, in: Capsule())

                                    HStack(spacing: 6) {
                                        Button {
                                            priceCompareInitialKeyword = item.name
                                            activeDialog = .priceCompare
                                        } label: {
                                            Image(systemName: "storefront.fill")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.white)
                                                .frame(width: 28, height: 28)
                                                .background(RBColor.oceanBlueSolid, in: Circle())
                                        }
                                        .buttonStyle(.borderless)

                                        Button {
                                            openEditModal(for: item)
                                        } label: {
                                            Image(systemName: "pencil")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.white)
                                                .frame(width: 28, height: 28)
                                                .background(RBColor.plumSolid, in: Circle())
                                        }
                                        .buttonStyle(.borderless)

                                        Button {
                                            withAnimation(.easeOut(duration: 0.2)) {
                                                vm.deleteItem(item)
                                            }
                                        } label: {
                                            Image(systemName: "trash.fill")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.white)
                                                .frame(width: 28, height: 28)
                                                .background(RBColor.crimsonSolid, in: Circle())
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                                .padding(.leading, 37)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                            .background(RBColor.darkCardSurface)

                            Divider().overlay(RBColor.darkWarmBorder)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(palette.border, lineWidth: 1.5)
                )
            }
        }
    }

    @ViewBuilder
    private func dialogOverlay(for dialog: ActiveNavDialog) -> some View {
        switch dialog {
        case .storage:
            StorageInventoryDialog { activeDialog = nil }
        case .priceCompare:
            SupermarketPriceDialog(
                initialKeyword: priceCompareInitialKeyword,
                onDismiss: { activeDialog = nil },
                onOpenPriceMonitor: { activeDialog = .priceMonitor },
                onTriggerAIScan: { activeDialog = .aiScan },
                onTriggerBarcodeScan: { activeDialog = .barcode }
            )
        case .storeMap:
            SupermarketMapDialog { activeDialog = nil }
        case .storeBrowse:
            StoreBrowseDialog(initialStore: storeBrowseInitialStore) { activeDialog = nil; storeBrowseInitialStore = nil }
        case .priceMonitor:
            PriceMonitorDialog(
                onComparePrice: { kw in
                    priceCompareInitialKeyword = kw
                    activeDialog = .priceCompare
                },
                onDismiss: { activeDialog = nil }
            )
        case .sharedLists:
            SharedListsDialog { activeDialog = nil }
        case .presets:
            QuickPresetsDialog { activeDialog = nil }
        case .managePresets:
            QuickPresetsDialog(startInManage: true) { activeDialog = nil }
        case .backup:
            BackupDialog { activeDialog = nil }
        case .aiScan:
            AIImageSearchDialog(
                onSearchPrice: { kw in
                    priceCompareInitialKeyword = kw
                    activeDialog = .priceCompare
                },
                onDismiss: { activeDialog = nil }
            )
        case .barcode:
            BarcodeScannerDialog(
                onSearchPrice: { kw in
                    priceCompareInitialKeyword = kw
                    activeDialog = .priceCompare
                },
                onDismiss: { activeDialog = nil }
            )
        case .search:
            SearchItemDialog(
                query: Binding(
                    get: { vm.searchQuery },
                    set: { vm.searchQuery = $0 }
                ),
                onDismiss: { activeDialog = nil }
            )
        case .voice:
            VoiceShoppingDialog(
                onSearchPrice: { kw in
                    priceCompareInitialKeyword = kw
                    activeDialog = .priceCompare
                },
                onSearchList: { kw in
                    vm.searchQuery = kw
                    activeDialog = nil
                },
                onDismiss: {
                    // v81：對話框入面改咗語言會記住，同步返主頁語音輸入列
                    voiceLocaleId = VoiceInputLocale.load()
                    voiceDialogTranscript = ""
                    activeDialog = nil
                },
                // v81：有聆聽文字就用聆聽時嘅語言，否則用而家揀嘅語言
                initialLocale: voiceDialogTranscript.isEmpty ? voiceLocaleId : voiceDialogLocale,
                initialTranscript: voiceDialogTranscript
            )
        case .newList:
            CreateNewListDialog { name, colorHex, typeTag, budget in
                vm.createList(name: name, colorHex: colorHex, iconName: typeTag, budget: budget)
                activeDialog = nil
            } onDismiss: {
                activeDialog = nil
            }
        case .editList:
            EditShoppingListDialog(
                lists: vm.lists,
                activeListId: vm.activeListId,
                onSave: { listId, name, colorHex, typeTag, budget in
                    vm.updateList(id: listId, name: name, colorHex: colorHex, iconName: typeTag, budget: budget)
                    activeDialog = nil
                },
                onDismiss: { activeDialog = nil }
            )
        case .deleteList:
            DeleteListsMultiDialog(
                lists: vm.lists,
                activeListId: vm.activeListId,
                onConfirmDelete: { selectedIds in
                    for targetId in selectedIds {
                        vm.deleteList(id: targetId)
                    }
                    activeDialog = nil
                },
                onDismiss: { activeDialog = nil }
            )
        case .customCategories:
            CustomCategoriesDialog { activeDialog = nil }
        case .shareText:
            ShareListDialog { activeDialog = nil }
        case .about:
            AboutDialog { activeDialog = nil }
        case .appearance:
            AppearanceDialog { activeDialog = nil }
        case .cheapestNearby:
            if let item = cheapestNearbyItem {
                CheapestNearbyDialog(item: item) {
                    activeDialog = nil
                    cheapestNearbyItem = nil
                }
            }
        case .receiptScan:
            ReceiptScanSourceDialog(
                onScanned: { receipt, image in
                    receiptResult = receipt
                    receiptResultImage = image
                    activeDialog = nil
                },
                onDismiss: { activeDialog = nil }
            )
        case .expenseStats:
            ExpenseStatsDialog(
                onScanReceipt: { activeDialog = .receiptScan },
                onDismiss: { activeDialog = nil }
            )
        case .keywordSubscriptions:
            KeywordSubscriptionsDialog { activeDialog = nil }
        case .loyaltyWallet:
            LoyaltyWalletDialog { activeDialog = nil }
        case .receiptHistory:
            ReceiptHistoryDialog(
                onOpenReceipt: { receipt in
                    receiptResult = receipt
                    receiptResultImage = ReceiptStore.loadImage(for: receipt)
                    activeDialog = nil
                },
                onDismiss: { activeDialog = nil }
            )
        }
    }

    // MARK: - 1:1 AddEditItemDialog ('新增 / 編輯購物項目')
    private var addItemModal: some View {
        let baseCats = ["蔬菜", "生果", "肉品", "海鮮", "飲料", "零食", "乾貨", "調味料", "日常用品", "冷凍", "其他"]
        let customNames = vm.customCategories.map(\.name).filter { !baseCats.contains($0) }
        let cats = baseCats + customNames
        let effectiveTargets: Set<String> = selectedTargetListIds.isEmpty
            ? Set([vm.activeList?.id].compactMap { $0 })
            : selectedTargetListIds
        let isEditing = editingItem != nil

        return ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    editingItem = nil
                    showAddSheet = false
                }

            VStack(spacing: 0) {
                HStack {
                    Text(isEditing ? l10n.text("編輯購物項目", "Edit Shopping Item") : l10n.text("新增購物項目", "Add Shopping Item"))
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Spacer()
                    Button {
                        editingItem = nil
                        showAddSheet = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        // 1. Product Name Input + Circular Blue Mic Button
                        HStack(spacing: 8) {
                            TextField(l10n.text("商品名稱 *", "Item Name *"), text: $newItemName)
                                .font(.system(size: 18))
                                .foregroundStyle(RBColor.warmIvoryText)
                                .onChange(of: newItemName) { _, next in
                                    if !next.trimmingCharacters(in: .whitespaces).isEmpty {
                                        newItemNameError = false
                                    }
                                }
                            Button {
                                showAddSheet = false
                                activeDialog = .voice
                            } label: {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(RBColor.oceanBlueSolid, in: Circle())
                            }
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 8)
                        .padding(.vertical, 8)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(newItemNameError ? RBColor.crimsonSolid : RBColor.inputLightGrayBorder, lineWidth: 1)
                        )

                        // 2. Green HK Supermarket Real-Time Price Card (#18B26B)
                        Button {
                            priceCompareInitialKeyword = newItemName.trimmingCharacters(in: .whitespacesAndNewlines)
                            showAddSheet = false
                            activeDialog = .priceCompare
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "storefront.fill")
                                    .font(.system(size: 17))
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 9))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(l10n.text("查詢香港惠康與百佳超市即時價錢", "Check HK Wellcome & PARKnSHOP Prices"))
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text(l10n.text("香港消委會連線・現價/特價/優惠一鍵套用", "Consumer Council live feed • Apply price & deals"))
                                        .font(.system(size: 15))
                                        .foregroundStyle(.white.opacity(0.9))
                                }
                                Spacer()
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(RBColor.emeraldSolid, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }

                        // 3. Blue Scan Barcode Fill Card (#1F8FEB)
                        Button {
                            showAddSheet = false
                            activeDialog = .barcode
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "barcode.viewfinder")
                                    .font(.system(size: 17))
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 9))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(l10n.text("掃描條碼填入", "Scan Barcode to Auto-Fill"))
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text(l10n.text("自動帶入名稱及格價", "Auto-fill product name & HK prices"))
                                        .font(.system(size: 15))
                                        .foregroundStyle(.white.opacity(0.9))
                                }
                                Spacer()
                                Image(systemName: "camera")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }

                        // 4. Target Lists Multi-Selection
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(l10n.text("加入清單 *（可多選）", "Add to Lists * (Multi-select)"))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                Text(l10n.text("已選 \(effectiveTargets.count) 個", "\(effectiveTargets.count) selected"))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(RBColor.oceanBlueSolid)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(RBColor.oceanBlueSolid.opacity(0.14), in: Capsule())
                                Spacer()
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(vm.lists) { list in
                                        let listId = list.id ?? ""
                                        let checked = effectiveTargets.contains(listId)
                                        Button {
                                            var updated = effectiveTargets
                                            if updated.contains(listId) {
                                                updated.remove(listId)
                                            } else {
                                                updated.insert(listId)
                                            }
                                            selectedTargetListIds = updated
                                        } label: {
                                            HStack(spacing: 5) {
                                                if checked {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 14, weight: .bold))
                                                }
                                                Text(list.name)
                                                    .font(.system(size: 16, weight: .bold))
                                            }
                                            .foregroundStyle(checked ? .white : RBColor.onDarkButtonNeutral)
                                            .padding(.horizontal, 14)
                                            .frame(minHeight: 34)
                                            .background(checked ? RBColor.oceanBlueSolid : RBColor.darkButtonNeutral, in: Capsule())
                                        }
                                    }
                                }
                            }
                        }

                        // 5. Category Tags Horizontal Strip
                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("分類標籤", "Category"))
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(RBColor.warmSandSubtext)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(cats, id: \.self) { cat in
                                        let palette = CategoryPalette.colors(for: cat)
                                        let chosen = newItemCategory == cat
                                        Button {
                                            newItemCategory = cat
                                        } label: {
                                            HStack(spacing: 5) {
                                                Image(systemName: palette.sfSymbol)
                                                    .font(.system(size: 14))
                                                Text(l10n.category(cat))
                                                    .font(.system(size: 15, weight: .bold))
                                            }
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 13)
                                            .frame(minHeight: 34)
                                            .background(palette.accent.opacity(chosen ? 1.0 : 0.85), in: Capsule())
                                            .overlay(
                                                Capsule().stroke(chosen ? RBColor.warmIvoryText : .clear, lineWidth: 1.5)
                                            )
                                        }
                                    }
                                }
                            }
                        }

                        // 6. Quantity Stepper & Horizontal Unit Picker
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(l10n.text("數量", "Qty"))
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                HStack(spacing: 8) {
                                    Button {
                                        if newItemQty > 1 { newItemQty -= 1 }
                                    } label: {
                                        Image(systemName: "minus")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(RBColor.onDarkButtonNeutral)
                                            .frame(width: 32, height: 32)
                                            .background(RBColor.darkButtonNeutral, in: Circle())
                                    }
                                    Text("\(newItemQty)")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(RBColor.warmIvoryText)
                                        .monospacedDigit()
                                        .frame(minWidth: 18)
                                    Button {
                                        if newItemQty < 999 { newItemQty += 1 }
                                    } label: {
                                        Image(systemName: "plus")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 32, height: 32)
                                            .background(RBColor.coralCTA, in: Circle())
                                    }
                                }
                                .padding(4)
                                .background(RBColor.darkCardElevated, in: Capsule())
                                .overlay(Capsule().stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text(l10n.text("單位", "Unit"))
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(commonUnits, id: \.self) { unit in
                                            let selected = newItemUnit == unit
                                            Button {
                                                newItemUnit = unit
                                            } label: {
                                                Text(l10n.unit(unit))
                                                    .font(.system(size: 16, weight: selected ? .bold : .medium))
                                                    .foregroundStyle(selected ? .white : RBColor.warmIvoryText)
                                                    .padding(.horizontal, 14)
                                                    .frame(minHeight: 36)
                                                    .background(selected ? RBColor.coralCTA : RBColor.darkButtonNeutral, in: Capsule())
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 7. Estimated Unit Price (HK$)
                        TextField(l10n.text("預估單價 (港元 HK$)", "Estimated Price (HK$)"), text: $newItemPrice)
                            .keyboardType(.decimalPad)
                            .padding(12)
                            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                        // 8. Notes / Preferred Brand
                        TextField(l10n.text("備註 / 偏好品牌 (選填)", "Notes / Preferred Brand (Optional)"), text: $newItemNotes)
                            .padding(12)
                            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                        // 8b. Store Picker（店舖名＋代表色，可管理增刪改）
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(l10n.text("店舖（選填）", "Store (Optional)"))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                Spacer()
                                Button(l10n.text("管理店舖", "Manage Stores")) {
                                    showStoreManager = true
                                }
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(RBColor.oceanBlueSolid)
                            }
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    Button {
                                        newItemStoreName = nil
                                    } label: {
                                        Text(l10n.text("無", "None"))
                                            .font(.system(size: 16, weight: newItemStoreName == nil ? .bold : .medium))
                                            .foregroundStyle(newItemStoreName == nil ? .white : RBColor.warmIvoryText)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(newItemStoreName == nil ? RBColor.warmMutedHint : RBColor.darkCardElevated, in: Capsule())
                                    }
                                    ForEach(vm.storeTags) { tag in
                                        let isSelected = newItemStoreName == tag.name
                                        Button {
                                            newItemStoreName = isSelected ? nil : tag.name
                                        } label: {
                                            // v70 店舖價格牌徽章（未選淡色、選中實色白邊）
                                            StoreTagBadge(
                                                name: tag.name,
                                                color: Color(hex: tag.displayColorHex),
                                                height: 34,
                                                fontSize: 16,
                                                isSelected: isSelected,
                                                opacity: isSelected ? 1 : 0.45
                                            )
                                        }
                                    }
                                }
                            }
                        }

                        // 9. Created Date Row (Opens 1:1 Rose-Pink DatePicker Modal)
                        Button {
                            showCreatedDatePicker = true
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 19))
                                    .foregroundStyle(RBColor.coralCTA)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(l10n.text("建立日期", "Created Date"))
                                        .font(.system(size: 14))
                                        .foregroundStyle(RBColor.warmSandSubtext)
                                    Text(newItemCreatedDate.formatted(.dateTime.year().month().day().weekday()))
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(RBColor.warmIvoryText)
                                }
                                Spacer()
                                Text(l10n.text("變更", "Edit"))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(RBColor.oceanBlueSolid, in: Capsule())
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                        }

                        // 10. Expiry Date Row (Opens 1:1 Rose-Pink DatePicker Modal)
                        HStack(spacing: 10) {
                            Button {
                                showExpiryDatePicker = true
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "clock")
                                        .font(.system(size: 19))
                                        .foregroundStyle(RBColor.oceanBlueSolid)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(l10n.text("到期 / 提醒日期", "Expiry / Reminder Date"))
                                            .font(.system(size: 14))
                                            .foregroundStyle(RBColor.warmSandSubtext)
                                        Text(newItemExpiryDate?.formatted(.dateTime.year().month().day().weekday()) ?? l10n.text("點擊選擇到期日 (可選)", "Tap to set expiry date"))
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundStyle(RBColor.warmIvoryText)
                                    }
                                    Spacer()
                                }
                            }
                            if newItemExpiryDate != nil {
                                Button(l10n.text("清除", "Clear")) {
                                    newItemExpiryDate = nil
                                }
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(RBColor.warmSandSubtext)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(RBColor.darkCardElevated, in: Capsule())
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                        // 10. Purchased Status Toggle Card
                        Button {
                            newItemIsPurchased.toggle()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: newItemIsPurchased ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 23))
                                    .foregroundStyle(newItemIsPurchased ? .white : RBColor.darkButtonNeutral)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(newItemIsPurchased
                                        ? l10n.text("已購買（方格內已加剔號 ✓）", "Purchased (Checked ✓)")
                                        : l10n.text("尚未購買（點擊在方格內加剔號）", "Not Purchased (Tap to check)"))
                                        .font(.system(size: 17, weight: .bold))
                                    Text(newItemIsPurchased
                                        ? l10n.text("商品狀態已標記為已購，金額計入累積支出", "Marked as purchased and included in total")
                                        : l10n.text("點擊即可直接標記為已購買", "Tap to mark as purchased"))
                                        .font(.system(size: 15))
                                        .opacity(0.9)
                                }
                                Spacer()
                            }
                            .foregroundStyle(newItemIsPurchased ? .white : RBColor.warmIvoryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(newItemIsPurchased ? RBColor.emeraldSolid : .white, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(newItemIsPurchased ? RBColor.emeraldSolid : RBColor.inputLightGrayBorder, lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }

                Divider().overlay(RBColor.darkWarmBorder)

                HStack(spacing: 10) {
                    Spacer()

                    Button(isEditing ? l10n.text("儲存變更", "Save Changes") : l10n.text("加入清單", "Add to List")) {
                        let name = newItemName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else {
                            newItemNameError = true
                            return
                        }
                        if let existingId = editingItem?.id {
                            vm.updateItem(
                                id: existingId,
                                name: name,
                                category: newItemCategory,
                                quantity: newItemQty,
                                unit: newItemUnit,
                                price: Double(newItemPrice),
                                notes: newItemNotes.isEmpty ? nil : newItemNotes,
                                storeName: newItemStoreName,
                                isPurchased: newItemIsPurchased,
                                createdAt: newItemCreatedDate,
                                expiryDate: newItemExpiryDate
                            )
                        } else {
                            vm.addItem(
                                name: name,
                                category: newItemCategory,
                                quantity: newItemQty,
                                unit: newItemUnit,
                                price: Double(newItemPrice),
                                notes: newItemNotes.isEmpty ? nil : newItemNotes,
                                storeName: newItemStoreName,
                                isPurchased: newItemIsPurchased,
                                createdAt: newItemCreatedDate,
                                expiryDate: newItemExpiryDate,
                                targetListIds: Array(effectiveTargets)
                            )
                        }
                        editingItem = nil
                        newItemName = ""
                        newItemPrice = ""
                        newItemNotes = ""
                        newItemIsPurchased = false
                        showAddSheet = false
                    }
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 48)
                    .background(RBColor.coralCTA, in: Capsule())
                    Button(l10n.text("關閉", "Close")) {
                        editingItem = nil
                        showAddSheet = false
                    }
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 48)
                    .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(RBColor.darkCardSurface)
            }
            .frame(maxWidth: 420)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
            .padding(16)

            if showCreatedDatePicker {
                RoseDatePickerModal(
                    title: l10n.text("選擇建立日期", "Select Created Date"),
                    selection: $newItemCreatedDate,
                    onDismiss: { showCreatedDatePicker = false }
                )
            }
            if showExpiryDatePicker {
                RoseDatePickerModal(
                    title: l10n.text("選擇到期日期", "Select Expiry Date"),
                    selection: Binding(
                        get: { newItemExpiryDate ?? Date() },
                        set: { newItemExpiryDate = $0 }
                    ),
                    onDismiss: { showExpiryDatePicker = false }
                )
            }
        }
    }
}
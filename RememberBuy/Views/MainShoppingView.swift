import SwiftUI
import Combine
import UIKit

enum ActiveNavDialog: Identifiable {
    case storage, priceCompare, storeMap, priceMonitor, sharedLists
    case presets, managePresets, barcode, aiScan, voice, search, backup, about, newList
    case editList, deleteList, customCategories, shareText, storeBrowse, cheapestNearby
    case receiptScan, receiptHistory, appearance, expenseStats, keywordSubscriptions
    case loyaltyWallet, coupons

    var id: Self { self }
}

/// 價格追蹤輪播方向：.forward = 向左滑去下一張，.backward = 向右滑去上一張
private enum WatchCarouselDirection { case forward, backward }

struct MainShoppingView: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme

    @State private var activeDialog: ActiveNavDialog?
    /// v86：每月開支統計改用浮動細視窗 overlay（Android v54.43 對齊），唔再用 v85 嗰 NavigationStack push 獨立新頁。
    @State private var showExpenseStatsPage = false
    @State private var showAddSheet = false
    @State private var editingItem: ShoppingItem? = nil
    @State private var priceCompareInitialKeyword = ""
    /// v83：格價頁「查價」目標商品（有值時套用價錢會更新佢，唔係新增）
    @State private var priceCheckTargetItem: ShoppingItem? = nil
    /// v93 四頁式 UI：目前頁（0 清單／1 價格／2 工具／3 我的）
    @State private var currentPage = 0
    @State private var showCategoryPicker = false
    @State private var showStorePicker = false
    @State private var showManageLists = false
    /// v95 清單範本：獨立 overlay，排喺 activeDialog 之前，
    /// 等管理／新增清單可以蓋住佢、返嚟範本頁唔會唔見。
    @State private var showListTemplates = false
    /// v95 清單分享做圖片
    @State private var shareImage: UIImage? = nil
    @State private var showShareImageSheet = false
    @State private var shareAlertMessage: String? = nil
    @State private var recentReceipts: [ScannedReceipt] = []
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
    /// v82：語音輸入列已由主頁移入格價頁（同 Android v54.39 一致）；主頁回復 v80 排版。
    /// voiceLocaleId 仍保留：快速新增欄咪掣開語音對話框時用而家揀嘅語言。
    @State private var voiceLocaleId = VoiceInputLocale.load()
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

    // MARK: - v93 四頁式 UI（Android v54.50 + v54.51，Stage A）
    // 共用頂頭（標題 24pt 粗體＋4 粒指示點＋n/4）＋左右撥動四頁＋底部
    // 清單／價格／[+]／工具／我的。頂頭同底欄直接用最終 IG 漸變色
    // （Android v54.60），中間「+」橙色 #F08A17（v54.61），減少 Stage B 返工。
    private var pageTitles: [(zh: String, en: String)] {
        [("購物清單", "Shopping List"), ("優惠與價格", "Deals & Prices"),
         ("掃描與工具", "Scan & Tools"), ("我的資料", "My Profile")]
    }

    private var igGradient: LinearGradient {
        let stops: [String] = colorScheme == .dark
            ? ["#5E2B97", "#8E245E", "#B02A52", "#C1272D", "#C25E1E", "#C77D0A"]
            : ["#833AB4", "#C13584", "#E1306C", "#FD1D1D", "#F77737", "#FCB045"]
        return LinearGradient(
            colors: stops.map { Color(hex: $0) },
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        let isLandscape = verticalSizeClass == .compact

        GeometryReader { proxy in
            ZStack {
                // 超市貨架背景圖（同 Android 一致：圖片佔上方 46%，漸層淡入底色）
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
                    pagerHeader(topInset: proxy.safeAreaInsets.top)

                    TabView(selection: $currentPage) {
                        pageOne(isLandscape: isLandscape, width: proxy.size.width)
                            .tag(0)
                        pageTwo
                            .tag(1)
                        pageThree
                            .tag(2)
                        pageFour
                            .tag(3)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))

                    bottomNavBar(bottomInset: proxy.safeAreaInsets.bottom)
                }
            }
            .overlay {
                if showListTemplates {
                    ListTemplatesDialog(
                        onManageLists: { showManageLists = true },
                        onDismiss: { showListTemplates = false }
                    )
                }
            }
            .overlay {
                if let dialog = activeDialog {
                    dialogOverlay(for: dialog)
                }
            }
            // 每月開支統計浮動細視窗（Android v54.43 對齊，不變）
            .overlay {
                if showExpenseStatsPage {
                    ExpenseStatsFloatingWindow(
                        onScanReceipt: {
                            showExpenseStatsPage = false
                            activeDialog = .receiptScan
                        },
                        onDismiss: { showExpenseStatsPage = false }
                    )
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
                if showCategoryPicker {
                    categoryPickerDialog
                }
            }
            .overlay {
                if showStorePicker {
                    storePickerDialog
                }
            }
            .overlay {
                if showManageLists {
                    manageListsDialog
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
        .sheet(isPresented: $showShareImageSheet) {
            if let shareImage {
                ActivityShareSheet(activityItems: [shareImage])
            }
        }
        .alert(
            l10n.text("分享清單", "Share List"),
            isPresented: Binding(
                get: { shareAlertMessage != nil },
                set: { if !$0 { shareAlertMessage = nil } }
            )
        ) {
            Button(l10n.text("關閉", "Close"), role: .cancel) { shareAlertMessage = nil }
        } message: {
            Text(shareAlertMessage ?? "")
        }
        // 通知 deep link：撳跌價通知開價格追蹤；撳優惠券提醒通知開優惠券視窗
        .onReceive(NotificationCenter.default.publisher(for: .rbOpenPriceMonitor)) { _ in
            activeDialog = .priceMonitor
        }
        .onReceive(NotificationCenter.default.publisher(for: .rbOpenCouponWallet)) { _ in
            activeDialog = .coupons
        }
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

    // MARK: - 共用頂頭＋底部導覽列
    private func pagerHeader(topInset: CGFloat) -> some View {
        HStack(spacing: 10) {
            Text(l10n.text(pageTitles[currentPage].zh, pageTitles[currentPage].en))
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { idx in
                    Circle()
                        .fill(idx == currentPage ? Color.white : Color.white.opacity(0.45))
                        .frame(width: idx == currentPage ? 9 : 7, height: idx == currentPage ? 9 : 7)
                        .onTapGesture {
                            withAnimation { currentPage = idx }
                        }
                }
            }
            Text("\(currentPage + 1)/4")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.top, topInset + 8)
        .padding(.bottom, 10)
        .background {
            igGradient.ignoresSafeArea(edges: .top)
        }
    }

    private func bottomNavBar(bottomInset: CGFloat) -> some View {
        HStack(spacing: 0) {
            navButton(page: 0, symbol: "cart.fill", zh: "清單", en: "List")
            navButton(page: 1, symbol: "tag.fill", zh: "價格", en: "Prices")
            // 中間「+」：56pt 橙色圓底白「+」白邊（Android v54.51 位置＋v54.61 顏色）
            Button {
                openNewItemModal()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Color(hex: "#F08A17"), in: Circle())
                    .overlay(Circle().stroke(Color.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)
            }
            .frame(maxWidth: .infinity)
            navButton(page: 2, symbol: "square.grid.2x2.fill", zh: "工具", en: "Tools")
            navButton(page: 3, symbol: "person.fill", zh: "我的", en: "Me")
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, bottomInset + 6)
        .background {
            igGradient.ignoresSafeArea(edges: .bottom)
        }
    }

    private func navButton(page: Int, symbol: String, zh: String, en: String) -> some View {
        let selected = currentPage == page
        return Button {
            withAnimation { currentPage = page }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .semibold))
                Text(l10n.text(zh, en))
                    .font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.75))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(selected ? Color.white.opacity(0.35) : Color.clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 第 1 頁：購物清單
    @ViewBuilder
    private func pageOne(isLandscape: Bool, width: CGFloat) -> some View {
        ScrollView {
            if isLandscape {
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 12) {
                        priceTrackingSummaryLine
                        searchRow
                        inlineQuickAddBar
                        listChipsRow
                        VStack(spacing: 4) {
                            filterRow
                            statusSegmentedPillBar
                        }
                    }
                    .frame(width: min(width * 0.44, 420))

                    VStack(spacing: 10) {
                        activeSearchBanner
                        categoryGroupsStack
                    }
                    .padding(.bottom, 24)
                }
                .padding(14)
            } else {
                VStack(spacing: 12) {
                    priceTrackingSummaryLine
                    searchRow
                    inlineQuickAddBar
                    listChipsRow
                    VStack(spacing: 4) {
                        filterRow
                        statusSegmentedPillBar
                    }
                    activeSearchBanner
                    categoryGroupsStack
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
        }
    }

    /// 價格追蹤一行摘要（撳入去第 2 頁）
    private var priceTrackingSummaryLine: some View {
        let watches = vm.priceWatches
        let promoCount = watches.filter(\.hasActivePromo).count
        return Button {
            withAnimation { currentPage = 1 }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RBColor.crimsonSolid, in: Circle())
                Text(watches.isEmpty
                    ? l10n.text("價格追蹤：尚未設定，撳入去加入", "Price Watch: none yet, tap to add")
                    : l10n.text("價格追蹤：\(watches.count) 件 · \(promoCount) 件特價中",
                                "Price Watch: \(watches.count) items · \(promoCount) on promo"))
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(RBColor.warmSandSubtext)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(RBColor.amberSolid)
            TextField(
                l10n.text("搜尋商品...", "Search items..."),
                text: Binding(
                    get: { vm.searchQuery },
                    set: { vm.searchQuery = $0 }
                )
            )
            .font(.system(size: 16))
            .foregroundStyle(RBColor.warmIvoryText)
            .autocorrectionDisabled()
            if !vm.searchQuery.isEmpty {
                Button {
                    vm.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(RBColor.warmMutedHint)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(RBColor.darkCardSurface, in: Capsule())
        .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }


    /// v95 清單分享做圖片：成張目前清單（唔受搜尋／篩選影響）畫成圖，
    /// 開系統分享頁；空清單只提示，唔開分享頁。
    private func shareCurrentListAsImage() {
        guard let list = vm.activeList, let listId = list.id else {
            shareAlertMessage = l10n.text("目前清單係空嘅，冇嘢可以分享。", "This list is empty — nothing to share.")
            return
        }
        let listItems = vm.items.filter { $0.listId == listId }
        guard !listItems.isEmpty else {
            shareAlertMessage = l10n.text("目前清單係空嘅，冇嘢可以分享。", "This list is empty — nothing to share.")
            return
        }
        guard let image = ListShareImageRenderer.render(
            listName: list.name,
            items: listItems,
            isEnglish: l10n.language == .en
        ) else {
            shareAlertMessage = l10n.text("整唔到分享圖片，請再試一次。", "Could not create the share image. Please try again.")
            return
        }
        shareImage = image
        showShareImageSheet = true
    }

    /// 清單列：只顯示清單 pills ＋ 粉紅分享掣 ＋ 藍色「+」（開管理/新增清單）
    private var listChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(vm.lists) { list in
                    let isSelected = list.id == vm.activeList?.id
                    let displayName = (l10n.language == .en && (list.name == "日常買餸清單" || list.name == "日常購物")) ? "Daily Groceries" : list.name
                    Button {
                        vm.selectedStoreFilter = nil
                        vm.activeListId = list.id ?? ""
                        vm.updateWidgetSnapshot()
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

                // 分享清單做圖片（粉紅圓掣，v95 Android v54.59 對齊）
                Button {
                    shareCurrentListAsImage()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color(hex: "#EC759F"), in: Circle())
                }
                .buttonStyle(.plain)

                // 藍色「+」開管理/新增清單
                Button {
                    showManageLists = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(RBColor.oceanBlueSolid, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 種類／商店篩選行：目前選擇 chip（實色）＋「更多」，成行置中
    private var filterRow: some View {
        let category = vm.selectedCategory
        let categoryColor = CategoryPalette.builtIn[category]?.solidDeep
            ?? CategoryPalette.colors(for: category).solidDeep
        let store = vm.selectedStoreFilter
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button {
                    if category == "全部" {
                        showCategoryPicker = true
                    } else {
                        vm.selectedCategory = "全部"
                    }
                } label: {
                    HStack(spacing: 5) {
                        if category != "全部" {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                        }
                        Text(category == "全部" ? l10n.text("全部種類", "All Categories") : l10n.category(category))
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(categoryColor, in: Capsule())
                }
                .buttonStyle(.plain)

                moreFilterButton { showCategoryPicker = true }

                Divider().frame(height: 22)

                Button {
                    if store == nil {
                        showStorePicker = true
                    } else {
                        vm.selectedStoreFilter = nil
                    }
                } label: {
                    HStack(spacing: 5) {
                        if store != nil {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                        }
                        Text(store ?? l10n.text("全部商店", "All Stores"))
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(store == nil ? Color(hex: "#8B5CF6") : Color(hex: vm.storeColorHex(for: store)), in: Capsule())
                }
                .buttonStyle(.plain)

                moreFilterButton { showStorePicker = true }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func moreFilterButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(l10n.text("更多", "More"))
                    .font(.system(size: 15, weight: .bold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(RBColor.warmIvoryText)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(RBColor.darkCardElevated, in: Capsule())
            .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var allCategoryNames: [String] {
        let baseCats = ["全部", "蔬菜", "生果", "肉品", "海鮮", "飲料", "零食", "乾貨", "調味料", "日常用品", "冷凍", "其他"]
        let customNames = vm.customCategories.map(\.name).filter { !baseCats.contains($0) }
        return baseCats + customNames
    }

    private var categoryPickerDialog: some View {
        StandardNavDialog(
            title: l10n.text("選擇種類", "Choose Category"),
            systemImage: "square.grid.2x2.fill",
            accentColor: RBColor.coralCTA,
            onDismiss: { showCategoryPicker = false }
        ) {
            FlowLayout(spacing: 8) {
                ForEach(allCategoryNames, id: \.self) { cat in
                    let color = CategoryPalette.builtIn[cat]?.solidDeep
                        ?? CategoryPalette.colors(for: cat).solidDeep
                    let isSelected = vm.selectedCategory == cat
                    Button {
                        vm.selectedCategory = cat
                        showCategoryPicker = false
                    } label: {
                        HStack(spacing: 5) {
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            Text(cat == "全部" ? l10n.text("全部種類", "All Categories") : l10n.category(cat))
                                .font(.system(size: 15, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(color, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        } footerActions: {
            // v94：「管理/新增分類」＋鉛筆 icon（Android v54.63 對齊）
            Button {
                showCategoryPicker = false
                activeDialog = .customCategories
            } label: {
                Label(l10n.text("管理/新增分類", "Manage/Add Categories"), systemImage: "pencil")
            }
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(RBColor.plumSolid, in: Capsule())
        }
    }

    private var storePickerDialog: some View {
        StandardNavDialog(
            title: l10n.text("選擇商店", "Choose Store"),
            systemImage: "storefront.fill",
            accentColor: RBColor.oceanBlueSolid,
            onDismiss: { showStorePicker = false }
        ) {
            FlowLayout(spacing: 8) {
                Button {
                    vm.selectedStoreFilter = nil
                    showStorePicker = false
                } label: {
                    HStack(spacing: 5) {
                        if vm.selectedStoreFilter == nil {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                        }
                        Text(l10n.text("全部商店", "All Stores"))
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 38)
                    .background(Color(hex: "#8B5CF6"), in: Capsule())
                }
                .buttonStyle(.plain)

                ForEach(vm.storeTags) { tag in
                    let isSelected = vm.selectedStoreFilter == tag.name
                    Button {
                        vm.selectedStoreFilter = tag.name
                        showStorePicker = false
                    } label: {
                        HStack(spacing: 5) {
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            Text(tag.name)
                                .font(.system(size: 15, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(Color(hex: tag.displayColorHex), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        } footerActions: {
            Button(l10n.text("管理/新增商店", "Manage/Add Stores")) {
                showStorePicker = false
                showStoreManager = true
            }
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(RBColor.oceanBlueSolid, in: Capsule())
        }
    }

    // MARK: - 第 2 頁：優惠與價格
    private var pageTwo: some View {
        ScrollView {
            VStack(spacing: 12) {
                todayHighlightCard
                priceMonitorBanner

                // 今日特價全闊掣
                Button {
                    showTodaySpecials = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "tag.fill")
                            .font(.system(size: 18, weight: .bold))
                        Text(l10n.text("今日特價", "Today's Specials"))
                            .font(.system(size: 18, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 56)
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

                entryCard {
                    entryRow(symbol: "storefront.fill", color: RBColor.oceanBlueSolid,
                             zh: "惠康百佳格價", en: "Wellcome & PARKnSHOP Prices",
                             subZh: "消委會即時價錢比較", subEn: "Live price comparison") {
                        priceCompareInitialKeyword = ""
                        priceCheckTargetItem = nil
                        activeDialog = .priceCompare
                    }
                    entryDivider
                    entryRow(symbol: "mappin.circle.fill", color: RBColor.emeraldSolid,
                             zh: "附近邊間最平", en: "Cheapest Nearby",
                             subZh: "分店地圖同距離", subEn: "Store map & distance") {
                        activeDialog = .storeMap
                    }
                    entryDivider
                    entryRow(symbol: "tag.fill", color: RBColor.wellcomeRed,
                             zh: "各店舖的商品", en: "Items by Store",
                             subZh: "按店舖睇清單商品", subEn: "Browse items by store") {
                        storeBrowseInitialStore = nil
                        activeDialog = .storeBrowse
                    }
                    entryDivider
                    entryRow(symbol: "bell.fill", color: RBColor.oceanBlueSolid,
                             zh: "關鍵字特價訂閱", en: "Keyword Deal Alerts",
                             subZh: "有配對特價即通知", subEn: "Get notified on matching deals") {
                        activeDialog = .keywordSubscriptions
                    }
                    entryDivider
                    entryRow(symbol: "ticket.fill", color: Color(hex: "#8B5CF6"),
                             zh: "優惠券到期提醒", en: "Coupon Expiry Reminders",
                             subZh: "優惠券到期前提醒你", subEn: "Reminders before coupons expire") {
                        activeDialog = .coupons
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
    }

    /// 今日優惠重點卡：降價 % 最大嗰件追蹤商品（基線價→最低價＋30 日最低）
    @ViewBuilder
    private var todayHighlightCard: some View {
        let candidates = vm.priceWatches.compactMap { watch -> (watch: PriceWatch, baseline: Double, lowest: Double, dropPercent: Double)? in
            guard let baseline = watch.baselinePrice, let lowest = watch.lastLowestPrice,
                  baseline > lowest, baseline > 0 else { return nil }
            return (watch, baseline, lowest, (baseline - lowest) / baseline * 100)
        }
        if let best = candidates.max(by: { $0.dropPercent < $1.dropPercent }) {
            let trend = vm.priceTrendSummary(for: best.watch)
            Button {
                trendWatch = best.watch
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(RBColor.crimsonSolid, in: Circle())
                        Text(l10n.text("今日優惠重點", "Today's Best Deal"))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Spacer()
                        Text(String(format: "-%.0f%%", best.dropPercent))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(RBColor.crimsonSolid, in: Capsule())
                    }
                    Text(best.watch.productName)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        Text(formatTrendPrice(best.baseline))
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.warmMutedHint)
                            .strikethrough()
                        Image(systemName: "arrow.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(RBColor.crimsonSolid)
                        Text(formatTrendPrice(best.lowest))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(RBColor.crimsonSolid)
                        if let lowest30d = trend.lowest30d {
                            Text(l10n.text("30日最低 \(formatTrendPrice(lowest30d))",
                                           "30-day low \(formatTrendPrice(lowest30d))"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(RBColor.warmSandSubtext)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.crimsonSolid.opacity(0.5), lineWidth: 1.2))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 第 3 頁：掃描與工具
    private var pageThree: some View {
        ScrollView {
            VStack(spacing: 12) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    toolCell(symbol: "barcode.viewfinder", color: RBColor.stampIndigo,
                             zh: "掃描條碼", en: "Scan Barcode") { activeDialog = .barcode }
                    toolCell(symbol: "receipt", color: Color(hex: "#E84C8E"),
                             zh: "掃描收據", en: "Scan Receipt") { activeDialog = .receiptScan }
                    toolCell(symbol: "camera.viewfinder", color: RBColor.stampRose,
                             zh: "圖片搜尋", en: "Image Search") { activeDialog = .aiScan }
                    toolCell(symbol: "mic.fill", color: RBColor.plumSolid,
                             zh: "語音新增", en: "Voice Add") { activeDialog = .voice }
                    toolCell(symbol: "bolt.fill", color: Color(hex: "#E84C8E"),
                             zh: "一鍵常備快捷", en: "Quick Presets") { activeDialog = .presets }
                    toolCell(symbol: "clock.fill", color: RBColor.amberSolid,
                             zh: "到期提醒", en: "Expiry Alerts") { showExpiryList = true }
                    toolCell(symbol: "bookmark.fill", color: RBColor.emeraldSolid,
                             zh: "清單範本", en: "List Templates") { showListTemplates = true }
                }

                expiryReminderBanner
                lowStockBanner

                // 最近使用紀錄（最近 5 張收據）
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(l10n.text("最近使用紀錄", "Recent Activity"))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Spacer()
                        Button(l10n.text("收據記錄", "Receipt History")) {
                            activeDialog = .receiptHistory
                        }
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(RBColor.oceanBlueSolid)
                    }
                    if recentReceipts.isEmpty {
                        Text(l10n.text("未有收據記錄，掃描收據後會顯示喺度。", "No receipts yet. Scanned receipts will appear here."))
                            .font(.system(size: 14.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    } else {
                        ForEach(recentReceipts) { receipt in
                            Button {
                                receiptResult = receipt
                                receiptResultImage = ReceiptStore.loadImage(for: receipt)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "receipt")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 32, height: 32)
                                        .background(Color(hex: "#E84C8E"), in: Circle())
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(receipt.storeName.isEmpty ? l10n.text("收據", "Receipt") : receipt.storeName)
                                            .font(.system(size: 15.5, weight: .bold))
                                            .foregroundStyle(RBColor.warmIvoryText)
                                            .lineLimit(1)
                                        Text(receipt.dateText.isEmpty ? itemDateText(receipt.createdAt) : receipt.dateText)
                                            .font(.system(size: 13))
                                            .foregroundStyle(RBColor.warmSandSubtext)
                                    }
                                    Spacer()
                                    if let total = receipt.total ?? receipt.computedTotal() {
                                        Text(String(format: "HK$%.1f", total))
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(RBColor.warmIvoryText)
                                            .monospacedDigit()
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(RBColor.warmSandSubtext)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .onAppear {
            // v96：最近收據濾走手動開支（Android v54.64 對齊）。
            recentReceipts = Array(ReceiptStore.loadRecords()
                .filter { !$0.isManual }
                .sorted { $0.createdAtMillis > $1.createdAtMillis }
                .prefix(5))
        }
    }

    private func toolCell(symbol: String, color: Color, zh: String, en: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(color, in: Circle())
                Text(l10n.text(zh, en))
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 第 4 頁：我的資料
    private var accountName: String {
        if vm.isSignedIn {
            if let name = vm.accountDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
            if let email = vm.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty { return email }
            return l10n.text("Google 帳戶", "Google Account")
        }
        return l10n.text("訪客模式", "Guest Mode")
    }

    private var monthlySavings: Double {
        vm.priceWatches.reduce(0) { sum, watch in
            guard let baseline = watch.baselinePrice, let lowest = watch.lastLowestPrice else { return sum }
            return sum + max(0, baseline - lowest)
        }
    }

    private var pageFour: some View {
        ScrollView {
            VStack(spacing: 12) {
                // 帳戶與同步卡
                HStack(spacing: 12) {
                    if vm.isSignedIn, let photoURL = vm.accountPhotoURL {
                        AsyncImage(url: photoURL) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                accountFallbackAvatar
                            }
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(Circle())
                    } else {
                        accountFallbackAvatar
                            .frame(width: 56, height: 56)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(accountName)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .lineLimit(1)
                        Text(vm.isSignedIn
                            ? (vm.accountEmail ?? l10n.text("已登入 · 雲端同步", "Signed in · Cloud sync"))
                            : l10n.text("未登入 · 資料只存手機", "Not signed in · On-device only"))
                            .font(.system(size: 13.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .lineLimit(1)
                    }
                    Spacer()
                    if vm.isSignedIn {
                        Button {
                            vm.signOut()
                        } label: {
                            Text(l10n.text("登出", "Sign Out"))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 40)
                                .background(RBColor.closeCancelButtonBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            Task { try? await vm.signInWithGoogle() }
                        } label: {
                            Text(l10n.text("登入", "Sign in"))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 40)
                                .background(RBColor.coralCTA, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                // 統計行：清單數／追蹤數／本月慳到
                HStack(spacing: 10) {
                    statCell(value: "\(vm.lists.count)", zh: "清單", en: "Lists")
                    statCell(value: "\(vm.priceWatches.count)", zh: "追蹤中", en: "Watching")
                    statCell(value: String(format: "HK$%.0f", monthlySavings), zh: "本月慳到", en: "Saved")
                }

                entryCard {
                    entryRow(symbol: "shippingbox.fill", color: Color(hex: "#12B5BC"),
                             zh: "商品存放數量", en: "Storage Inventory",
                             subZh: "家居庫存同到期日", subEn: "Home stock & expiry") {
                        activeDialog = .storage
                    }
                    entryDivider
                    entryRow(symbol: "creditcard.fill", color: Color(hex: "#8B5CF6"),
                             zh: "會員卡錢包", en: "Membership Card Wallet",
                             subZh: "會員卡條碼同 QR", subEn: "Loyalty barcodes & QR") {
                        activeDialog = .loyaltyWallet
                    }
                    entryDivider
                    entryRow(symbol: "chart.bar.fill", color: RBColor.wellcomeRed,
                             zh: "每月開支統計", en: "Monthly Spending",
                             subZh: "收據開支月結", subEn: "Receipt spending by month") {
                        showExpenseStatsPage = true
                    }
                    entryDivider
                    entryRow(symbol: "receipt", color: RBColor.plumSolid,
                             zh: "收據記錄", en: "Receipt History",
                             subZh: "掃描過嘅收據", subEn: "Scanned receipts") {
                        activeDialog = .receiptHistory
                    }
                    entryDivider
                    entryRow(symbol: "person.2.fill", color: RBColor.oceanBlueSolid,
                             zh: "多人即時協作", en: "Real-Time Collaboration",
                             subZh: "分享清單俾家人朋友", subEn: "Share lists with family") {
                        activeDialog = .sharedLists
                    }
                    entryDivider
                    entryRow(symbol: "cloud.fill", color: RBColor.emeraldSolid,
                             zh: "資料備份與還原", en: "Backup & Restore",
                             subZh: "手機本機 / 雲端", subEn: "On-device / cloud") {
                        activeDialog = .backup
                    }
                }

                entryCard {
                    entryRow(symbol: "paintpalette.fill", color: RBColor.coralCTA,
                             zh: "外觀設定", en: "Appearance",
                             subZh: "暗黑模式同主色", subEn: "Dark mode & accent") {
                        activeDialog = .appearance
                    }
                    entryDivider
                    entryRow(symbol: "globe", color: RBColor.burntTerracotta,
                             zh: "語言切換", en: "Language",
                             subZh: l10n.language == .zhHantHK ? "而家：繁體中文" : "而家：English",
                             subEn: l10n.language == .zhHantHK ? "Now: Traditional Chinese" : "Now: English") {
                        l10n.language = (l10n.language == .zhHantHK) ? .en : .zhHantHK
                    }
                    entryDivider
                    entryRow(symbol: "bookmark.fill", color: RBColor.plumSolid,
                             zh: "管理/新增分類", en: "Manage/Add Categories",
                             subZh: "自訂商品分類", subEn: "Custom categories") {
                        activeDialog = .customCategories
                    }
                    entryDivider
                    entryRow(symbol: "slider.horizontal.3", color: RBColor.warmSandSubtext,
                             zh: "自訂常備快捷", en: "Manage Quick Presets",
                             subZh: "一鍵加入常用商品", subEn: "One-tap staple items") {
                        activeDialog = .managePresets
                    }
                    entryDivider
                    entryRow(symbol: "bag.fill", color: RBColor.oceanBlueSolid,
                             zh: "管理/新增清單", en: "Manage/Add Lists",
                             subZh: "改名、刪除、多人協力", subEn: "Rename, delete, share") {
                        showManageLists = true
                    }
                    entryDivider
                    entryRow(symbol: "info.circle.fill", color: RBColor.coralCTA,
                             zh: "關於", en: "About",
                             subZh: "記住買 iOS v96.0", subEn: "RememberBuy iOS v96.0") {
                        activeDialog = .about
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
    }

    private var accountFallbackAvatar: some View {
        Image(systemName: "person.2.fill")
            .font(.system(size: 24, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 56, height: 56)
            .background(RBColor.oceanBlueSolid, in: Circle())
    }

    private func statCell(value: String, zh: String, en: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .monospacedDigit()
            Text(l10n.text(zh, en))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(RBColor.warmSandSubtext)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    // MARK: - 入口列共用元件
    private func entryCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    private var entryDivider: some View {
        Divider()
            .overlay(RBColor.darkWarmBorder)
            .padding(.leading, 64)
    }

    private func entryRow(symbol: String, color: Color, zh: String, en: String,
                          subZh: String, subEn: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(color, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(l10n.text(zh, en))
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .lineLimit(1)
                    Text(l10n.text(subZh, subEn))
                        .font(.system(size: 13))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(RBColor.warmSandSubtext)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 管理/新增清單視窗
    private var manageListsDialog: some View {
        StandardNavDialog(
            title: l10n.text("管理/新增清單", "Manage/Add Lists"),
            systemImage: "bag.fill",
            accentColor: RBColor.oceanBlueSolid,
            onDismiss: { showManageLists = false }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if vm.lists.isEmpty {
                    Text(l10n.text("目前沒有任何清單，撳下面「新增清單」建立第一份。", "No lists yet. Tap New List below to create your first."))
                        .font(.system(size: 15))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .padding(.vertical, 8)
                }
                ForEach(vm.lists) { list in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(Color(hex: list.colorHex))
                            .frame(width: 14, height: 14)
                        Button {
                            vm.selectedStoreFilter = nil
                            vm.activeListId = list.id ?? ""
                            vm.updateWidgetSnapshot()
                            showManageLists = false
                            withAnimation { currentPage = 0 }
                        } label: {
                            HStack(spacing: 6) {
                                Text(list.name)
                                    .font(.system(size: 16.5, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .lineLimit(1)
                                if vm.isCloudSharedList(list.id) {
                                    Image(systemName: "person.2.fill")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(RBColor.oceanBlueSolid)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button {
                            vm.activeListId = list.id ?? ""
                            showManageLists = false
                            activeDialog = .editList
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(RBColor.plumSolid, in: Circle())
                        }
                        .buttonStyle(.plain)
                        Button {
                            vm.activeListId = list.id ?? ""
                            showManageLists = false
                            activeDialog = .sharedLists
                        } label: {
                            Image(systemName: "person.2.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(RBColor.oceanBlueSolid, in: Circle())
                        }
                        .buttonStyle(.plain)
                        Button {
                            vm.activeListId = list.id ?? ""
                            showManageLists = false
                            activeDialog = .deleteList
                        } label: {
                            Image(systemName: "trash.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(RBColor.crimsonSolid, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RBColor.darkCardElevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
                }

                if vm.activeList != nil {
                    Button {
                        vm.clearPurchasedInActiveList()
                    } label: {
                        Label(l10n.text("清除目前清單已購買項目", "Clear purchased in current list"), systemImage: "eraser.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(.plain)
                }
            }
        } footerActions: {
            Button(l10n.text("新增清單", "New List")) {
                showManageLists = false
                activeDialog = .newList
            }
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(RBColor.coralCTA, in: Capsule())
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

    // MARK: - 語音／快速加入欄（v93：咪紫色＋語言牌＋拍照 icon，Android v54.51）
    private var voiceLocaleShortLabel: String {
        switch voiceLocaleId {
        case "zh-TW": return l10n.text("國語", "TW")
        case "en-US": return "EN"
        default: return l10n.text("粵語", "HK")
        }
    }

    private func cycleVoiceLocale() {
        let order = ["zh-HK", "zh-TW", "en-US"]
        let idx = order.firstIndex(of: voiceLocaleId) ?? 0
        voiceLocaleId = order[(idx + 1) % order.count]
        VoiceInputLocale.save(voiceLocaleId)
    }

    private var inlineQuickAddBar: some View {
        HStack(spacing: 7) {
            Button { activeDialog = .voice } label: {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(RBColor.plumSolid, in: Circle())
            }
            .buttonStyle(.plain)
            // 語言牌（紫底）：撳一下循環 粵語 → 國語 → 英語
            Button { cycleVoiceLocale() } label: {
                Text(voiceLocaleShortLabel)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 30)
                    .background(RBColor.plumSolid, in: Capsule())
            }
            .buttonStyle(.plain)
            Button { activeDialog = .barcode } label: {
                Image(systemName: "barcode.viewfinder")
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(RBColor.oceanBlueSolid, in: Circle())
            }
            .buttonStyle(.plain)
            // 拍照／圖片上傳搜尋（Android v54.51）
            Button { activeDialog = .aiScan } label: {
                Image(systemName: "camera.fill")
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(RBColor.stampRose, in: Circle())
            }
            .buttonStyle(.plain)
            TextField(l10n.text("快速新增品項...", "Quick add item..."), text: $quickAddText)
                .font(.system(size: 16))
                .foregroundStyle(RBColor.warmIvoryText)
                .onSubmit { submitQuickAdd() }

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
                    Text(l10n.text("請點擊清單列嘅藍色「+」或底部「+」建立您的第一份清單！", "Tap the blue + in the list row or the bottom + to create your first list!"))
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
                    Text(l10n.text("可使用上方快速輸入條、語音、掃碼或點底部「+」加入項目", "Use quick add, voice, barcode, or tap the bottom +"))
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
                // v94：成個分類買晒，標題列／邊框／icon 全灰（Android v54.56 對齊）
                let allDoneInGroup = !group.items.isEmpty && doneInGroup == group.items.count

                VStack(spacing: 0) {
                    Button {
                        vm.toggleCategoryCollapse(group.category)
                    } label: {
                        HStack(spacing: 10) {
                            Capsule().fill(.white).frame(width: 3, height: 18)
                            Image(systemName: palette.sfSymbol)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(allDoneInGroup ? RBColor.purchasedGrey : palette.accent)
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
                        .background(allDoneInGroup ? RBColor.purchasedGrey : palette.accent)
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
                                            .foregroundStyle(item.isPurchased ? RBColor.purchasedGrey : palette.accent)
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
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(item.isPurchased ? RBColor.warmMutedHint : palette.solidDeep, in: Capsule())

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
                                                .foregroundStyle(item.isPurchased ? Color.white : RBColor.onDarkButtonNeutral)
                                                .frame(width: 26, height: 26)
                                                .background(item.isPurchased ? RBColor.purchasedGrey : RBColor.darkButtonNeutral, in: Circle())
                                        }
                                        .buttonStyle(.borderless)
                                        Text("\(item.quantity)")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(item.isPurchased ? RBColor.purchasedGrey : RBColor.warmIvoryText)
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
                                                .background(item.isPurchased ? RBColor.purchasedGrey : palette.accent, in: Circle())
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(3)
                                    .background(RBColor.darkCardElevated, in: Capsule())

                                    HStack(spacing: 6) {
                                        Button {
                                            priceCompareInitialKeyword = item.name
                                            priceCheckTargetItem = item
                                            activeDialog = .priceCompare
                                        } label: {
                                            Image(systemName: "storefront.fill")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.white)
                                                .frame(width: 28, height: 28)
                                                .background(item.isPurchased ? RBColor.purchasedGrey : RBColor.oceanBlueSolid, in: Circle())
                                        }
                                        .buttonStyle(.borderless)

                                        Button {
                                            openEditModal(for: item)
                                        } label: {
                                            Image(systemName: "pencil")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.white)
                                                .frame(width: 28, height: 28)
                                                .background(item.isPurchased ? RBColor.purchasedGrey : RBColor.plumSolid, in: Circle())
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
                                                .background(item.isPurchased ? RBColor.purchasedGrey : RBColor.crimsonSolid, in: Circle())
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
                        .stroke(allDoneInGroup ? RBColor.purchasedGrey : palette.border, lineWidth: 1.5)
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
                onDismiss: { activeDialog = nil; priceCheckTargetItem = nil },
                targetItem: priceCheckTargetItem,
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
            // v86：開支統計改用浮動細視窗 overlay（上面），呢度保留 EmptyView（唔再經 activeDialog 開）。
            EmptyView()
        case .keywordSubscriptions:
            KeywordSubscriptionsDialog { activeDialog = nil }
        case .loyaltyWallet:
            LoyaltyWalletDialog { activeDialog = nil }
        case .coupons:
            CouponsDialog { activeDialog = nil }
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
                HStack(spacing: 12) {
                    // v94：標題前購物車紅色圓底 icon（Android v54.54 對齊，新增／編輯共用）
                    Image(systemName: "cart.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(RBColor.vividRedCTA, in: Circle())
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
                                    // v94：語音 icon 紫色底（Android v54.54 對齊）
                                    .background(RBColor.plumSolid, in: Circle())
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
                                Button(l10n.text("管理/新增商店", "Manage/Add Stores")) {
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

/// v95 系統分享頁包裝（清單分享圖片用）。
private struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

import SwiftUI

/// v69 今日特價（由 Android v54.21 移植，篩選掣顏色跟 v54.23）：
/// 搜尋百佳／惠康當日所有優惠（消委會 OPW 目錄，唔使額外請求）。
/// 篩選掣永遠用連鎖店色：百佳藍 #005EB8、惠康紅 #E31837
/// （v84：連鎖 pill 永遠全色，選中加 2pt 白邊區分；「全部」pill 不變），行內店舖徽章實色；
/// 掣文字單行唔換行。分類 chips 嚟自 OPW cat1，按優惠數排序。
/// 撳綠色 + 加入目前清單（附特價、優惠備註同店舖標籤），加完變 ✓。
struct TodaySpecialsDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    /// v70 價格追蹤（關注貨品置頂／高亮用，只計 notifyOnPromo）
    var watches: [PriceWatch] = []
    /// 加入清單：(特價列, app 分類)；回傳 false = 未有清單（父層會提示建立）
    let onAdd: (TodaySpecial, String) -> Bool
    let onDismiss: () -> Void

    @State private var specials: [TodaySpecial] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var selectedChain: TodaySpecial.Chain? = nil
    @State private var selectedCategory: String? = nil
    @State private var addedIds: Set<String> = []
    /// v70 全部特價入面配對到關注貨嘅 id（載入後計一次，唔好每行重算）
    @State private var allWatchedIds: Set<String> = []
    /// v74 關鍵字訂閱配對：特價 id → 關鍵字（載入後計一次）
    @State private var keywordBySpecialId: [String: String] = [:]

    private var parknshopCount: Int { specials.filter { $0.chain == .parknshop }.count }
    private var wellcomeCount: Int { specials.filter { $0.chain == .wellcome }.count }

    private var categories: [String] {
        var counts: [String: Int] = [:]
        for special in specials where !special.category.isEmpty {
            counts[special.category, default: 0] += 1
        }
        return counts.sorted { $0.value > $1.value }.map(\.key)
    }

    /// v70 篩選後有幾多件關注中特價（橫幅數字）
    private var watchedFilteredCount: Int {
        baseFiltered.filter { allWatchedIds.contains($0.id) }.count
    }

    /// v74 篩選後有幾多件訂閱關鍵字配對（藍色橫幅數字；關注中嗰啲唔重複計）
    private var keywordFilteredCount: Int {
        baseFiltered.filter { keywordBySpecialId[$0.id] != nil && !allWatchedIds.contains($0.id) }.count
    }

    private var filtered: [TodaySpecial] {
        let base = baseFiltered
        // 關注中置頂，其次訂閱關鍵字配對，其餘保持原有次序（stable）
        let watched = base.filter { allWatchedIds.contains($0.id) }
        let keyword = base.filter { !allWatchedIds.contains($0.id) && keywordBySpecialId[$0.id] != nil }
        let rest = base.filter { !allWatchedIds.contains($0.id) && keywordBySpecialId[$0.id] == nil }
        return watched + keyword + rest
    }

    private var baseFiltered: [TodaySpecial] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return specials.filter { special in
            if let selectedChain, special.chain != selectedChain { return false }
            if let selectedCategory, special.category != selectedCategory { return false }
            if !query.isEmpty,
               !special.displayName.lowercased().contains(query),
               !special.category.lowercased().contains(query),
               !special.searchText.contains(query) {
                return false
            }
            return true
        }
    }

    var body: some View {
        StandardNavDialog(
            title: l10n.text("今日特價", "Today's Specials"),
            systemImage: "tag.fill",
            accentColor: RBColor.coralCTA,
            onDismiss: onDismiss,
            // v92（Android v54.49 對齊）：底部掣改做「取消」（頂欄 X 本來已經係
            // 圓灰底、冇返回箭嘴；iOS 呢頁冇 Android 嗰個資料來源註腳，底部
            // 取消掣經 StandardNavDialog 固定底部行提供，唔跟內容捲）。
            dismissLabel: l10n.text("取消", "Cancel")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField(
                        l10n.text("搜尋特價商品…", "Search specials…"),
                        text: $searchText
                    )
                    .font(.system(size: 16))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .autocorrectionDisabled()
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(RBColor.darkCardElevated.opacity(0.6), in: Capsule())
                .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))

                // 連鎖店篩選掣（v84：百佳／惠康永遠全色，取消未選中 0.55 淡色；Android v54.41 對齊）
                // 選中加 2pt 白邊、未選中 1pt 同色邊區分；「全部」不變。
                HStack(spacing: 8) {
                    chainPill(
                        title: l10n.text("全部 \(specials.count)", "All \(specials.count)"),
                        chain: nil,
                        color: RBColor.coralCTA
                    )
                    chainPill(
                        title: l10n.text("百佳 \(parknshopCount)", "PARKnSHOP \(parknshopCount)"),
                        chain: .parknshop,
                        color: RBColor.parknshopBlue
                    )
                    chainPill(
                        title: l10n.text("惠康 \(wellcomeCount)", "Wellcome \(wellcomeCount)"),
                        chain: .wellcome,
                        color: RBColor.wellcomeRed
                    )
                }

                // v70 關注貨品今日有特價橫幅（冇配對就唔顯示）
                if watchedFilteredCount > 0 {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 15, weight: .bold))
                        Text(l10n.text(
                            "你關注嘅 \(watchedFilteredCount) 件今日有特價，已置頂",
                            "\(watchedFilteredCount) watched item(s) on special today, pinned to top"
                        ))
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(2)
                        Spacer()
                    }
                    .foregroundStyle(RBColor.amberWashText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RBColor.amberWash, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.amberSolid, lineWidth: 1))
                }

                // v74 訂閱關鍵字今日有特價橫幅（藍色，同關注中琥珀色分開）
                if keywordFilteredCount > 0 {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 15, weight: .bold))
                        Text(l10n.text(
                            "你訂閱嘅關鍵字有 \(keywordFilteredCount) 件今日特價，已置頂",
                            "\(keywordFilteredCount) special(s) match your subscribed keywords, pinned to top"
                        ))
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(2)
                        Spacer()
                    }
                    .foregroundStyle(RBColor.oceanBlueSolid)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RBColor.blueWash, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.oceanBlueSolid, lineWidth: 1))
                }

                if !categories.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            categoryChip(title: l10n.text("全部類別", "All categories"), category: nil)
                            ForEach(categories, id: \.self) { category in
                                categoryChip(title: category, category: category)
                            }
                        }
                    }
                }

                if isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(l10n.text("載入今日特價…", "Loading today's specials…"))
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    .padding(.vertical, 12)
                } else if filtered.isEmpty {
                    Text(l10n.text("搵唔到符合嘅特價商品。", "No matching specials."))
                        .font(.system(size: 16))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .padding(.vertical, 12)
                } else {
                    // 優惠數量多（千幾列），用 LazyVStack 避免一次過建晒
                    LazyVStack(spacing: 8) {
                        ForEach(filtered) { special in
                            specialRow(special)
                        }
                    }
                }
            }
        }
        .task {
            specials = await SupermarketPriceService.shared.loadTodaySpecials()
            allWatchedIds = Set(WatchSpecialsMatcher.matchAll(watches: watches, specials: specials).map(\.special.id))
            keywordBySpecialId = Dictionary(
                KeywordSpecialsMatcher.matchAll(
                    keywords: KeywordSubscriptionStore.loadKeywords(),
                    specials: specials
                ).map { ($0.special.id, $0.keyword) },
                uniquingKeysWith: { first, _ in first }
            )
            // v76 主頁小工具：特價總數／關注配對／訂閱配對寫入快照
            if !specials.isEmpty {
                WidgetSnapshotStore.updateSpecials(
                    total: specials.count,
                    watchMatchCount: allWatchedIds.count,
                    keywordMatchCount: keywordBySpecialId.count
                )
            }
            isLoading = false
        }
    }

    private func chainPill(title: String, chain: TodaySpecial.Chain?, color: Color) -> some View {
        let isSelected = selectedChain == chain
        // v84：連鎖 pill 永遠全色（百佳深藍 #005EB8、惠康深紅 #E31837），
        // 選中／未選中改用邊框區分：選中 2pt 白邊，未選中 1pt 同色邊。「全部」pill 不變。
        let isChainPill = chain != nil
        return Button {
            selectedChain = chain
        } label: {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(color.opacity(isChainPill || isSelected ? 1 : 0.55), in: Capsule())
                .overlay(
                    Capsule().stroke(
                        isChainPill ? (isSelected ? .white : color) : .clear,
                        lineWidth: isChainPill ? (isSelected ? 2 : 1) : 0
                    )
                )
        }
        .buttonStyle(.plain)
    }

    private func categoryChip(title: String, category: String?) -> some View {
        let isSelected = selectedCategory == category
        return Button {
            selectedCategory = category
        } label: {
            Text(title)
                .font(.system(size: 14, weight: isSelected ? .bold : .regular))
                .foregroundStyle(isSelected ? .white : RBColor.warmIvoryText)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(
                    isSelected ? RBColor.coralCTA : RBColor.darkCardElevated.opacity(0.7),
                    in: Capsule()
                )
                .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func specialRow(_ special: TodaySpecial) -> some View {
        let isParknshop = special.chain == .parknshop
        let chainColor = isParknshop ? RBColor.parknshopBlue : RBColor.wellcomeRed
        let alreadyAdded = addedIds.contains(special.id)
        let isWatched = allWatchedIds.contains(special.id)
        // v79 關注同訂閱同時配對就兩個徽章都顯示
        let subscribedKeyword = keywordBySpecialId[special.id]
        let subline = [special.brandName, special.category]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 6) {
            // v79 商品名全闊置頂（最多兩行），唔再俾標籤／價錢夾窄
            Text(special.brandName.isEmpty ? special.displayName : special.productName)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !subline.isEmpty {
                Text(subline)
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if isWatched || subscribedKeyword != nil {
                HStack(spacing: 6) {
                    if isWatched {
                        HStack(spacing: 3) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(l10n.text("關注中", "Watching"))
                                .font(.system(size: 12, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(RBColor.amberSolid, in: Capsule())
                    }
                    if let subscribedKeyword {
                        HStack(spacing: 3) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(l10n.text("訂閱：\(subscribedKeyword)", "Subscribed: \(subscribedKeyword)"))
                                .font(.system(size: 12, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(RBColor.oceanBlueSolid, in: Capsule())
                    }
                }
            }
            HStack(spacing: 8) {
                StoreTagBadge(
                    name: isParknshop
                        ? l10n.text("百佳", "PARKnSHOP")
                        : l10n.text("惠康", "Wellcome"),
                    color: chainColor,
                    height: 22,
                    fontSize: 11
                )
                if let price = special.price {
                    Text(String(format: "$%.2f", price))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.wellcomeRed)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                // v91 優惠牌唔再截斷（Android v54.48 對齊）：之前 lineLimit(1)＋後面
                // Spacer 夾窄，長優惠（例如「買2件$14.00」）截到得「買…」。
                // 而家最多兩行＋layoutPriority(1)，優惠牌優先攞位，+掣不變。
                if !special.offerText.isEmpty {
                    Text(special.offerText)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .layoutPriority(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(RBColor.coralCTA, in: Capsule())
                }
                Spacer()
                Button {
                    if onAdd(special, Self.appCategory(forOpwCategory: special.category)) {
                        addedIds.insert(special.id)
                    }
                } label: {
                    Image(systemName: alreadyAdded ? "checkmark" : "plus")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(alreadyAdded ? RBColor.warmSandSubtext : Color.green, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(alreadyAdded)
                .accessibilityLabel(l10n.text("加入清單", "Add to List"))
            }
        }
        .padding(12)
        .background(
            isWatched ? RBColor.watchedRowWash
                : (subscribedKeyword != nil ? RBColor.blueWash : RBColor.darkCardElevated.opacity(0.5)),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    isWatched ? RBColor.amberSolid
                        : (subscribedKeyword != nil ? RBColor.oceanBlueSolid : RBColor.darkWarmBorder),
                    lineWidth: (isWatched || subscribedKeyword != nil) ? 1.5 : 1
                )
        )
    }

    /// OPW cat1 分類 → app 分類（同 Android 對應表一致，唔識就「其他」）
    static func appCategory(forOpwCategory category: String) -> String {
        if category.contains("飲品") || category.contains("奶") { return "飲料" }
        if category.contains("糖果") || category.contains("餅") || category.contains("零食") { return "零食" }
        if category.contains("蔬果") || category.contains("蔬菜") { return "蔬菜" }
        if category.contains("水果") || category.contains("生果") { return "生果" }
        if category.contains("肉") { return "肉品" }
        if category.contains("海鮮") || category.contains("魚") { return "海鮮" }
        if category.contains("急凍") || category.contains("冷凍") { return "冷凍" }
        if category.contains("調味") || category.contains("醬") { return "調味料" }
        if category.contains("米") || category.contains("麵") || category.contains("糧油") || category.contains("乾貨") { return "乾貨" }
        if category.contains("家居") || category.contains("清潔") || category.contains("個人護理") { return "日常用品" }
        return "其他"
    }
}

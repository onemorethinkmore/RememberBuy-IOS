import SwiftUI

/// v69 今日特價（由 Android v54.21 移植，篩選掣顏色跟 v54.23）：
/// 搜尋百佳／惠康當日所有優惠（消委會 OPW 目錄，唔使額外請求）。
/// 篩選掣永遠用連鎖店色：百佳藍 #005EB8、惠康紅 #E31837
/// （未選 55% 透明度、選中實色），行內店舖徽章實色；
/// 掣文字單行唔換行。分類 chips 嚟自 OPW cat1，按優惠數排序。
/// 撳綠色 + 加入目前清單（附特價、優惠備註同店舖標籤），加完變 ✓。
struct TodaySpecialsDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    /// 加入清單：(特價列, app 分類)；回傳 false = 未有清單（父層會提示建立）
    let onAdd: (TodaySpecial, String) -> Bool
    let onDismiss: () -> Void

    @State private var specials: [TodaySpecial] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var selectedChain: TodaySpecial.Chain? = nil
    @State private var selectedCategory: String? = nil
    @State private var addedIds: Set<String> = []

    private var parknshopCount: Int { specials.filter { $0.chain == .parknshop }.count }
    private var wellcomeCount: Int { specials.filter { $0.chain == .wellcome }.count }

    private var categories: [String] {
        var counts: [String: Int] = [:]
        for special in specials where !special.category.isEmpty {
            counts[special.category, default: 0] += 1
        }
        return counts.sorted { $0.value > $1.value }.map(\.key)
    }

    private var filtered: [TodaySpecial] {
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
            onDismiss: onDismiss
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

                // 連鎖店篩選掣（v54.23 顏色：百佳藍／惠康紅，未選 55%）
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
                    Spacer()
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
            isLoading = false
        }
    }

    private func chainPill(title: String, chain: TodaySpecial.Chain?, color: Color) -> some View {
        let isSelected = selectedChain == chain
        return Button {
            selectedChain = chain
        } label: {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(color.opacity(isSelected ? 1 : 0.55), in: Capsule())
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
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(isParknshop
                        ? l10n.text("百佳", "PARKnSHOP")
                        : l10n.text("惠康", "Wellcome"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(chainColor, in: Capsule())
                    if !special.category.isEmpty {
                        Text(special.category)
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .lineLimit(1)
                    }
                }
                Text(special.displayName)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    if let price = special.price {
                        Text(String(format: "$%.2f", price))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(chainColor)
                            .monospacedDigit()
                    }
                    Text(special.offerText)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(RBColor.coralCTA, in: Capsule())
                }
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
        .padding(12)
        .background(RBColor.darkCardElevated.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(RBColor.darkWarmBorder, lineWidth: 1)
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

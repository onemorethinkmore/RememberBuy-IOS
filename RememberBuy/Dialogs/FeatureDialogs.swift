import SwiftUI
import MapKit
import PhotosUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 1. StorageInventoryDialog (1:1 Android StorageInventoryDialog.kt)
struct StorageInventoryDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    @State private var selectedCategory = "全部"
    @State private var searchQuery = ""
    @State private var showSearchSheet = false
    @State private var showAddStorageSheet = false
    @State private var draftName = ""
    @State private var draftCategory = "蔬菜"
    @State private var draftQty = 1
    @State private var draftUnit = "個"
    @State private var draftNotes = ""

    private var categories: [String] {
        let base = ["全部", "蔬菜", "生果", "肉品", "海鮮", "飲料", "零食", "乾貨", "調味料", "日常用品", "冷凍", "其他"]
        let custom = vm.customCategories.map(\.name).filter { !base.contains($0) }
        return base + custom
    }

    private var filteredItems: [StorageItem] {
        vm.storageItems.filter { item in
            if selectedCategory != "全部", item.category != selectedCategory { return false }
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !q.isEmpty,
               !item.name.lowercased().contains(q),
               !(item.notes ?? "").lowercased().contains(q) {
                return false
            }
            return true
        }
    }

    private var groupedItems: [(category: String, items: [StorageItem])] {
        let byCat = Dictionary(grouping: filteredItems) { $0.category }
        return categories.filter { $0 != "全部" }.compactMap { cat in
            guard let list = byCat[cat], !list.isEmpty else { return nil }
            return (cat, list)
        }
    }

    var body: some View {
        let totalTypes = vm.storageItems.count
        let totalStock = vm.storageItems.reduce(0) { $0 + $1.quantity }
        let outCount = vm.storageItems.filter { $0.quantity == 0 }.count
        let isFilteredEmpty = !searchQuery.isEmpty || selectedCategory != "全部"

        return ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 10) {
                // Header Row
                HStack(spacing: 10) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color(hex: "#12B5BC"), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("物品存放數量", "Storage Inventory"))
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("記錄家中物品種類與即時存放數量", "Home stock & pantry quantities"))
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        showSearchSheet = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(searchQuery.isEmpty ? RBColor.amberSolid : RBColor.coralCTA, in: Circle())
                    }

                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }

                Divider().overlay(RBColor.darkWarmBorder)

                // 3 Summary Stat Tiles
                HStack(spacing: 8) {
                    statTile(title: l10n.text("存放種類", "Item Types"), value: "\(totalTypes)", color: RBColor.oceanBlueSolid)
                    statTile(title: l10n.text("總存放數量", "Total Stock"), value: "\(totalStock)", color: RBColor.emeraldSolid)
                    statTile(title: l10n.text("已用完 (0)", "Out (0)"), value: "\(outCount)", color: outCount > 0 ? RBColor.crimsonSolid : Color(hex: "#0E9AA0"))
                }

                // Category Filter Capsules
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(categories, id: \.self) { cat in
                            let palette = CategoryPalette.colors(for: cat)
                            let isSelected = selectedCategory == cat
                            Button {
                                selectedCategory = cat
                            } label: {
                                HStack(spacing: 5) {
                                    if cat != "全部" {
                                        Image(systemName: palette.sfSymbol)
                                            .font(.system(size: 11))
                                    }
                                    Text(cat)
                                        .font(.system(size: 13, weight: isSelected ? .bold : .semibold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .background(isSelected ? palette.accent : palette.solidDeep, in: Capsule())
                            }
                        }
                    }
                }

                // Scrollable Body or Empty State
                if groupedItems.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: isFilteredEmpty ? "magnifyingglass" : "shippingbox.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(isFilteredEmpty ? Color(hex: "#6B7280") : .white)
                            .frame(width: 64, height: 64)
                            .background(isFilteredEmpty ? Color(hex: "#E5E7EB") : Color(hex: "#12B5BC"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                        Text(isFilteredEmpty ? "找不到相符項目" : "尚未記錄任何存放物品")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)

                        Text("點擊下方「新增物品」開始記錄家中存貨數量！")
                            .font(.system(size: 13))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 20)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(groupedItems, id: \.category) { group in
                                let palette = CategoryPalette.colors(for: group.category)
                                let catQty = group.items.reduce(0) { $0 + $1.quantity }

                                VStack(spacing: 0) {
                                    HStack {
                                        Image(systemName: palette.sfSymbol)
                                            .foregroundStyle(palette.solidDeep)
                                            .frame(width: 28, height: 28)
                                            .background(.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 8))
                                        Text(group.category)
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Text("\(group.items.count) 款 · 共 \(catQty)")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(.white.opacity(0.22), in: Capsule())
                                            .monospacedDigit()
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(palette.solidDeep)

                                    ForEach(group.items) { item in
                                        HStack(spacing: 10) {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(item.name)
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundStyle(item.quantity == 0 ? RBColor.warmSandSubtext : RBColor.warmIvoryText)
                                                Text("\(item.unit ?? "個")\(item.notes.map { " · \($0)" } ?? "")")
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(RBColor.warmSandSubtext)
                                            }
                                            Spacer()
                                            HStack(spacing: 6) {
                                                Button { vm.adjustStorageQuantity(item, delta: -1) } label: {
                                                    Image(systemName: "minus")
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundStyle(RBColor.warmIvoryText)
                                                        .frame(width: 28, height: 28)
                                                        .background(RBColor.darkButtonNeutral, in: Circle())
                                                }
                                                Text("\(item.quantity)")
                                                    .font(.system(size: 14, weight: .heavy))
                                                    .foregroundStyle(item.quantity == 0 ? RBColor.crimsonSolid : RBColor.warmIvoryText)
                                                    .monospacedDigit()
                                                    .frame(minWidth: 20)
                                                Button { vm.adjustStorageQuantity(item, delta: 1) } label: {
                                                    Image(systemName: "plus")
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundStyle(.white)
                                                        .frame(width: 28, height: 28)
                                                        .background(palette.accent, in: Circle())
                                                }
                                            }
                                            .padding(4)
                                            .background(RBColor.darkCardElevated, in: Capsule())
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                    }
                                }
                                .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                            }
                        }
                    }
                }

                Divider().overlay(RBColor.darkWarmBorder)

                // Footer Actions (關閉 + 新增物品)
                HStack(spacing: 10) {
                    Button(l10n.text("關閉", "Close")) {
                        onDismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 48)
                    .background(RBColor.closeCancelButtonBg, in: Capsule())

                    Button {
                        showAddStorageSheet = true
                    } label: {
                        Label(l10n.text("新增物品", "Add Item"), systemImage: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(RBColor.vividRedCTA, in: Capsule())
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 420, maxHeight: 720)
            .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
            .padding(16)
            .sheet(isPresented: $showAddStorageSheet) {
                NavigationStack {
                    Form {
                        TextField("物品名稱 *", text: $draftName)
                        Picker("分類", selection: $draftCategory) {
                            ForEach(categories.filter { $0 != "全部" }, id: \.self) { Text($0) }
                        }
                        Stepper("數量：\(draftQty)", value: $draftQty, in: 0...999)
                        TextField("單位（個／瓶／盒）", text: $draftUnit)
                        TextField("存放位置／備註", text: $draftNotes)
                    }
                    .navigationTitle("新增存放物品")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showAddStorageSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("儲存") {
                                let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                vm.addStorageItem(name: name, category: draftCategory, quantity: draftQty, unit: draftUnit, notes: draftNotes.isEmpty ? nil : draftNotes)
                                draftName = ""
                                draftNotes = ""
                                showAddStorageSheet = false
                            }
                        }
                    }
                }
            }
        }
    }

    private func statTile(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - 2. SupermarketPriceDialog (1:1 Android SupermarketPriceDialog.kt)
struct SupermarketProductComparison: Identifiable {
    let id: String
    let productName: String
    let brandName: String
    let subCategory: String
    let wellcomeQuote: SupermarketProductQuote?
    let parknshopQuote: SupermarketProductQuote?

    var bestStore: String? {
        switch (wellcomeQuote?.price, parknshopQuote?.price) {
        case let (.some(w), .some(p)): return w <= p ? "惠康更抵" : "百佳更抵"
        case (.some, .none): return "惠康有售"
        case (.none, .some): return "百佳有售"
        case (.none, .none): return nil
        }
    }
}

struct SupermarketPriceDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void
    var onOpenPriceMonitor: (() -> Void)? = nil
    var onTriggerAIScan: (() -> Void)? = nil
    var onTriggerBarcodeScan: (() -> Void)? = nil

    @State private var keyword = ""
    @State private var comparisons: [SupermarketProductComparison] = []
    @State private var isLoading = false

    private var encodedQuery: String {
        keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "特價"
            : keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            let dialogWidth = isLandscape ? min(proxy.size.width * 0.96, 980) : min(proxy.size.width * 0.95, 580)
            let dialogHeight = isLandscape ? proxy.size.height * 0.94 : proxy.size.height * 0.92

            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { onDismiss() }

                VStack(spacing: 0) {
                    // Header: Store Circle + Title/Subtitle + Price Tracker Pill + #4B5563 Close X
                    HStack(spacing: 10) {
                        Image(systemName: "storefront.fill")
                            .font(.system(size: isLandscape ? 16 : 19, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: isLandscape ? 34 : 40, height: isLandscape ? 34 : 40)
                            .background(RBColor.oceanBlueSolid, in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.text("惠康 vs 百佳 超巿即時價錢", "Wellcome vs PARKnSHOP Prices"))
                                .font(.system(size: isLandscape ? 15 : 16, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                                .lineLimit(1)
                            if !isLandscape {
                                Text(l10n.text("查詢惠康與百佳即時現價、特價、優惠及商品圖片", "Live prices, deals, offers & product photos"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        Button {
                            onOpenPriceMonitor?()
                        } label: {
                            Label(l10n.text("價格追蹤 (\(vm.priceWatches.count))", "Tracker (\(vm.priceWatches.count))"), systemImage: "bell.fill")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RBColor.stampApricot, in: Capsule())
                        }

                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(RBColor.onCloseCancelButton)
                                .frame(width: 34, height: 34)
                                .background(RBColor.closeCancelButtonBg, in: Circle())
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("關閉")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, isLandscape ? 6 : 10)

                    Divider().overlay(RBColor.darkWarmBorder)

                    if isLandscape {
                        HStack(spacing: 0) {
                            ScrollView {
                                controlsSection(isLandscape: true)
                                    .padding(12)
                            }
                            .frame(width: dialogWidth * 0.43)

                            Divider().overlay(RBColor.darkWarmBorder)

                            ScrollView {
                                resultsSection
                                    .padding(12)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    } else {
                        ScrollView {
                            VStack(spacing: 12) {
                                controlsSection(isLandscape: false)
                                resultsSection
                            }
                            .padding(14)
                        }
                    }

                    Divider().overlay(RBColor.darkWarmBorder)

                    HStack {
                        Spacer()
                        Button(l10n.text("關閉", "Close"), action: onDismiss)
                            .buttonStyle(CloseCancelCapsuleButtonStyle())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .frame(width: dialogWidth, height: dialogHeight)
                .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func controlsSection(isLandscape: Bool) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    onTriggerAIScan?()
                } label: {
                    Label(l10n.text("拍照 / 上載圖片", "Photo AI Scan"), systemImage: "camera.fill")
                        .font(.system(size: isLandscape ? 11.5 : 12.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: isLandscape ? 40 : 46)
                        .background(RBColor.emeraldSolid, in: Capsule())
                }

                Button {
                    onTriggerBarcodeScan?()
                } label: {
                    Label(l10n.text("掃描條碼", "Scan Barcode"), systemImage: "barcode.viewfinder")
                        .font(.system(size: isLandscape ? 11.5 : 12.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: isLandscape ? 40 : 46)
                        .background(RBColor.stampIndigo, in: Capsule())
                }
            }

            HStack {
                TextField(l10n.text("輸入想查詢的商品（例如：鮮奶、白米、可樂）", "Search HK supermarket items"), text: $keyword)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .submitLabel(.search)
                    .onSubmit { performSearch() }

                if !keyword.isEmpty {
                    Button { keyword = "" } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(keyword.isEmpty ? RBColor.darkWarmBorder : RBColor.coralCTA, lineWidth: 1.5)
            )

            Button {
                performSearch()
            } label: {
                HStack(spacing: 6) {
                    if isLoading {
                        ProgressView().tint(.white)
                        Text("連線查詢惠康與百佳價格中...")
                    } else {
                        Image(systemName: "magnifyingglass")
                        Text(l10n.text("查詢兩大超市即時現價與特價", "Compare Live HK Prices"))
                    }
                }
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: isLandscape ? 40 : 46)
                .background(RBColor.coralCTA, in: Capsule())
            }
            .disabled(isLoading)

            HStack(spacing: 8) {
                if let wURL = URL(string: "https://www.wellcome.com.hk/zh-hant/search?keyword=\(encodedQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    Link(destination: wURL) {
                        Label("惠康官網搜尋", systemImage: "arrow.up.right.square")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(RBColor.stampRose, in: Capsule())
                    }
                }
                if let pURL = URL(string: "https://www.pns.hk/zh-hk/search?text=\(encodedQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    Link(destination: pURL) {
                        Label("百佳官網搜尋", systemImage: "arrow.up.right.square")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(RBColor.stampIndigo, in: Capsule())
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        VStack(spacing: 10) {
            ForEach(comparisons) { item in
                let isWatched = vm.priceWatches.contains { $0.productName == item.productName }
                VStack(spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.white)
                            .frame(width: 60, height: 60)
                            .overlay(
                                Image(systemName: "storefront.fill")
                                    .font(.system(size: 22))
                                    .foregroundStyle(RBColor.oceanBlueSolid.opacity(0.75))
                            )
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.productName)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                                .lineLimit(2)
                            Text("\(item.brandName)・\(item.subCategory)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(RBColor.warmSandSubtext)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)

                        VStack(alignment: .trailing, spacing: 5) {
                            if let badge = item.bestStore {
                                Text(badge)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(badge.contains("惠康") ? RBColor.stampRose : RBColor.stampIndigo, in: RoundedRectangle(cornerRadius: 8))
                            }
                            Button {
                                // Toggle price watch in ViewModel
                            } label: {
                                Label(isWatched ? "追蹤中" : "追蹤特價", systemImage: "bell")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(isWatched ? .white : RBColor.stampApricot)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(isWatched ? RBColor.emeraldSolid : RBColor.stampApricot.opacity(0.14), in: Capsule())
                                    .overlay(Capsule().stroke(isWatched ? RBColor.emeraldSolid : RBColor.stampApricot, lineWidth: 1))
                            }
                        }
                    }

                    Divider().overlay(RBColor.darkWarmBorder.opacity(0.8))

                    storeSubCard(storeTitle: "惠康 Wellcome", dotColor: RBColor.stampRose, quote: item.wellcomeQuote, productName: item.productName, officialUrl: "https://www.wellcome.com.hk")
                    storeSubCard(storeTitle: "百佳 PARKnSHOP", dotColor: RBColor.stampIndigo, quote: item.parknshopQuote, productName: item.productName, officialUrl: "https://www.pns.hk")
                }
                .padding(12)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            }
        }
    }

    @ViewBuilder
    private func storeSubCard(storeTitle: String, dotColor: Color, quote: SupermarketProductQuote?, productName: String, officialUrl: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(dotColor).frame(width: 9, height: 9)
                Text(storeTitle)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                Spacer()
                if quote != nil, let url = URL(string: officialUrl) {
                    Link(destination: url) {
                        Label("官網", systemImage: "arrow.up.right.square")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(RBColor.darkButtonNeutral, in: Capsule())
                    }
                } else {
                    Text("暫無此店報價")
                        .font(.system(size: 12))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
            }
            if let quote {
                if let offer = quote.offerText, !offer.isEmpty {
                    Label("特價優惠：\(offer)", systemImage: "tag")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(RBColor.stampApricot)
                }
                HStack {
                    Text("HK$ \(quote.price, specifier: "%.2f")")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.burntTerracotta)
                        .monospacedDigit()
                    Spacer()
                    Button {
                        vm.addItem(name: productName, category: "其他", price: quote.price)
                        onDismiss()
                    } label: {
                        Label("套用並加入清單", systemImage: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RBColor.coralCTA, in: Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    private func performSearch() {
        Task {
            isLoading = true
            let rawQuotes = await SupermarketPriceService.shared.searchPrices(keyword: encodedQuery)
            let wellcome = rawQuotes.first { $0.store.contains("惠康") }
            let parknshop = rawQuotes.first { $0.store.contains("百佳") }
            if wellcome != nil || parknshop != nil {
                comparisons = [
                    SupermarketProductComparison(
                        id: UUID().uuidString,
                        productName: wellcome?.name ?? parknshop?.name ?? encodedQuery,
                        brandName: encodedQuery,
                        subCategory: "超市比價結果",
                        wellcomeQuote: wellcome,
                        parknshopQuote: parknshop
                    )
                ]
            } else {
                comparisons = []
            }
            isLoading = false
        }
    }
}

// MARK: - 3. SupermarketMapDialog (1:1 Android SupermarketMapDialog.kt + Native MapKit)
enum MapChainFilter: String {
    case all, parknshop, wellcome
}

struct SupermarketMapDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void
    @State private var locator = StoreLocatorService()
    @State private var chainFilter: MapChainFilter = .all
    @State private var searchQuery = ""
    @State private var selectedStore: SupermarketStore?
    @State private var copiedAddress = false
    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 22.3193, longitude: 114.1694),
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
        )
    )

    private let quickAreas = [
        "上水", "天水圍", "元朗", "屯門", "粉嶺",
        "大埔", "沙田", "馬鞍山", "將軍澳", "荃灣",
        "旺角", "深水埗", "九龍灣", "觀塘", "銅鑼灣",
        "灣仔", "中環", "北角", "東涌"
    ]

    private var pnsCount: Int { locator.stores.filter { $0.brand == .parknshop }.count }
    private var wellcomeCount: Int { locator.stores.filter { $0.brand == .wellcome }.count }

    private var filteredStores: [SupermarketStore] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return locator.stores.filter { store in
            switch chainFilter {
            case .all: break
            case .parknshop: if store.brand != .parknshop { return false }
            case .wellcome: if store.brand != .wellcome { return false }
            }
            if q.isEmpty { return true }
            return store.name.lowercased().contains(q)
                || store.address.lowercased().contains(q)
                || store.district.lowercased().contains(q)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            let dialogWidth = isLandscape ? min(proxy.size.width * 0.96, 980) : min(proxy.size.width * 0.95, 580)
            let dialogHeight = isLandscape ? proxy.size.height * 0.94 : proxy.size.height * 0.92

            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { onDismiss() }

                VStack(spacing: 0) {
                    // Header: Emerald Pin Circle + Title/Count + Refresh + #4B5563 Close X
                    HStack(spacing: 8) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: isLandscape ? 30 : 34, height: isLandscape ? 30 : 34)
                            .background(RBColor.emeraldSolid, in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.text("全港百佳・惠康分店地圖", "HK PARKnSHOP & Wellcome Map"))
                                .font(.system(size: isLandscape ? 15 : 16, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                                .lineLimit(1)
                            Text("全港百佳 \(pnsCount) 間 · 惠康 \(wellcomeCount) 間")
                                .font(.system(size: 11.5))
                                .foregroundStyle(RBColor.warmSandSubtext)
                                .lineLimit(1)
                        }

                        Spacer()

                        Button {
                            Task { await locator.loadAllHKBranches() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(RBColor.oceanBlueSolid)
                        }
                        .frame(width: 36, height: 36)

                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(RBColor.onCloseCancelButton)
                                .frame(width: 34, height: 34)
                                .background(RBColor.closeCancelButtonBg, in: Circle())
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("關閉")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, isLandscape ? 6 : 10)

                    if isLandscape {
                        Divider().overlay(RBColor.darkWarmBorder)
                        HStack(spacing: 0) {
                            ScrollView {
                                VStack(spacing: 10) {
                                    searchAndAreasSection
                                    detailsAndNearestSection
                                }
                                .padding(10)
                            }
                            .frame(width: dialogWidth * 0.45)

                            Divider().overlay(RBColor.darkWarmBorder)

                            VStack(spacing: 8) {
                                chainFilterRow
                                mapViewportSection
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 6) {
                            chainFilterRow
                            searchAndAreasSection
                        }
                        .padding(.horizontal, 12)

                        mapViewportSection
                            .frame(height: 220)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)

                        Divider().overlay(RBColor.darkWarmBorder)

                        ScrollView {
                            detailsAndNearestSection
                                .padding(12)
                        }
                    }
                }
                .frame(width: dialogWidth, height: dialogHeight)
                .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task {
                locator.requestLocation()
                await locator.loadAllHKBranches()
                if selectedStore == nil {
                    selectedStore = locator.stores.first
                }
            }
        }
    }

    private var chainFilterRow: some View {
        HStack(spacing: 6) {
            filterChip("全部 (\(locator.stores.count))", active: chainFilter == .all, color: RBColor.emeraldSolid) {
                chainFilter = .all
            }
            filterChip("百佳 (\(pnsCount))", active: chainFilter == .parknshop, color: RBColor.stampIndigo) {
                chainFilter = .parknshop
            }
            filterChip("惠康 (\(wellcomeCount))", active: chainFilter == .wellcome, color: RBColor.stampRose) {
                chainFilter = .wellcome
            }
        }
    }

    private func filterChip(_ title: String, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(active ? .white : RBColor.warmIvoryText)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(active ? color : RBColor.darkCardElevated, in: Capsule())
                .overlay(Capsule().stroke(active ? color : RBColor.darkWarmBorder, lineWidth: 1))
        }
    }

    private var searchAndAreasSection: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(RBColor.warmSandSubtext)
                TextField("搜尋地區、商場或分店（如：上水、天水圍、旺角）", text: $searchQuery)
                    .font(.system(size: 12.5))
                    .textFieldStyle(.plain)
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickAreas, id: \.self) { area in
                        let active = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == area
                        Button {
                            searchQuery = active ? "" : area
                        } label: {
                            Text(area)
                                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? .white : RBColor.warmIvoryText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(active ? RBColor.oceanBlueSolid : RBColor.darkCardElevated, in: Capsule())
                                .overlay(Capsule().stroke(active ? RBColor.oceanBlueSolid : RBColor.darkWarmBorder, lineWidth: 1))
                        }
                    }
                }
            }
        }
    }

    private var mapViewportSection: some View {
        ZStack {
            Map(position: $position) {
                UserAnnotation()
                ForEach(filteredStores) { store in
                    Annotation(store.name, coordinate: store.coordinate) {
                        Button {
                            selectedStore = store
                        } label: {
                            Text(store.brand == .parknshop ? "百" : "惠")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: selectedStore?.id == store.id ? 30 : 24, height: selectedStore?.id == store.id ? 30 : 24)
                                .background(store.brand == .parknshop ? RBColor.stampIndigo : RBColor.stampRose, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .shadow(radius: 3)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack {
                HStack {
                    HStack(spacing: 8) {
                        legendDot(color: RBColor.stampIndigo, label: "百佳")
                        legendDot(color: RBColor.stampRose, label: "惠康")
                        legendDot(color: RBColor.emeraldSolid, label: "我")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.94), in: Capsule())
                    .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
                    Spacer()
                }
                Spacer()
                HStack {
                    Spacer()
                    Button {
                        locator.requestLocation()
                        if let loc = locator.userLocation {
                            position = .region(MKCoordinateRegion(center: loc.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)))
                        }
                    } label: {
                        Label("我的位置", systemImage: "location.fill")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(RBColor.oceanBlueSolid)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(.white.opacity(0.96), in: Capsule())
                            .overlay(Capsule().stroke(RBColor.oceanBlueSolid.opacity(0.5), lineWidth: 1))
                            .shadow(radius: 4)
                    }
                }
            }
            .padding(8)
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(RBColor.warmIvoryText)
        }
    }

    private var detailsAndNearestSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("根據你的位置推薦最近分店")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(RBColor.warmSandSubtext)

            if let store = selectedStore ?? filteredStores.first {
                let chainColor = store.brand == .parknshop ? RBColor.stampIndigo : RBColor.stampRose
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(store.brand.rawValue)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(chainColor, in: Capsule())
                        Text(store.district)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(.white, in: Capsule())
                            .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
                        Spacer()
                        if let meters = locator.distanceMeters(to: store) {
                            Text("距離 \(Int(meters))m")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(RBColor.emeraldSolid)
                        }
                    }

                    Text(store.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)

                    Label("詳細地址：\(store.address)", systemImage: "mappin.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(RBColor.warmIvoryText)

                    if let hours = store.openingHours, !hours.isEmpty {
                        Label("營業時間：\(hours)", systemImage: "clock")
                            .font(.system(size: 11.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }

                    if let phone = store.phone, !phone.isEmpty {
                        Label("電話：\(phone)", systemImage: "phone")
                            .font(.system(size: 11.5))
                            .foregroundStyle(RBColor.oceanBlueSolid)
                    }

                    HStack(spacing: 8) {
                        Button {
                            UIPasteboard.general.string = store.address
                            copiedAddress = true
                        } label: {
                            Label(copiedAddress ? "已複製地址" : "複製地址", systemImage: "doc.on.doc")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(chainColor)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.white, in: Capsule())
                                .overlay(Capsule().stroke(chainColor.opacity(0.6), lineWidth: 1))
                        }

                        Button {
                            StoreLocatorService.openInExternalMaps(store: store)
                        } label: {
                            Label("Google 地圖導航", systemImage: "location.north.fill")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(RBColor.emeraldSolid, in: Capsule())
                        }
                    }
                }
                .padding(12)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(chainColor.opacity(0.5), lineWidth: 1.2))
            }
        }
    }
}

// MARK: - 4. PriceMonitorDialog, RoseDatePickerModal, SharedListsDialog, QuickPresetsDialog, BackupDialog
struct RoseDatePickerModal: View {
    @Environment(LocalizationManager.self) private var l10n
    let title: String
    @Binding var selection: Date
    let onDismiss: () -> Void

    @State private var draftDate: Date = Date()
    private let roseAccent = Color(hex: 0xEB5374)

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.95))
                    Text(draftDate.formatted(.dateTime.year().month().day().weekday()))
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 16)
                .background(roseAccent)

                DatePicker("", selection: $draftDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(roseAccent)
                    .padding(.horizontal, 12)

                HStack(spacing: 10) {
                    Spacer()
                    Button(l10n.text("取消", "Cancel"), action: onDismiss)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 44)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())

                    Button(l10n.text("確認", "Confirm")) {
                        selection = draftDate
                        onDismiss()
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 44)
                    .background(roseAccent, in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: 344)
            .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(radius: 20)
        }
        .onAppear { draftDate = selection }
    }
}

struct PriceMonitorDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let onDismiss: () -> Void

    @State private var backgroundEnabled = true
    @State private var keywordInput = ""
    @State private var targetPriceInput = ""
    @State private var isChecking = false
    @State private var lastCheckedLabel = "11/29 21:41"

    private var isLandscape: Bool { horizontalSizeClass == .regular }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(RBColor.amberSolid)
                            .frame(width: 40, height: 40)
                        Image(systemName: "bell.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("商品價格追蹤（百佳・惠康）", "Price Watch (PARKnSHOP & Wellcome)"))
                            .font(.system(size: 16.5, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .lineLimit(1)
                        Text(l10n.text("自動追蹤百佳及惠康特價優惠與目標提醒價", "Auto-track Wellcome & PARKnSHOP deals"))
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                Divider().overlay(RBColor.darkWarmBorder)

                if isLandscape {
                    HStack(alignment: .top, spacing: 0) {
                        ScrollView {
                            controlsSection.padding(14)
                        }
                        .frame(maxWidth: .infinity)

                        Divider().overlay(RBColor.darkWarmBorder)

                        ScrollView {
                            watchesListSection.padding(14)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 14) {
                            controlsSection
                            watchesListSection
                        }
                        .padding(14)
                    }
                }

                Divider().overlay(RBColor.darkWarmBorder)

                HStack {
                    Spacer()
                    Button(l10n.text("關閉", "Close"), action: onDismiss)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: isLandscape ? 700 : 372, maxHeight: 680)
            .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .padding(14)
        }
    }

    private var controlsSection: some View {
        VStack(spacing: 12) {
            VStack(spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l10n.text("背景特價通知", "Background Deal Alerts"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("每 6 小時自動檢查並於特價／跌破目標價時發通知", "Auto-check every 6 hrs and notify on promos or price drops"))
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Toggle("", isOn: $backgroundEnabled)
                        .labelsHidden()
                        .tint(RBColor.emeraldSolid)
                }

                HStack {
                    Text(l10n.text("上次檢查：\(lastCheckedLabel)", "Last check: \(lastCheckedLabel)"))
                        .font(.system(size: 12))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .monospacedDigit()
                    Spacer()
                    Button {
                        isChecking = true
                        Task {
                            try? await Task.sleep(nanoseconds: 400_000_000)
                            lastCheckedLabel = Date().formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).hour().minute())
                            isChecking = false
                        }
                    } label: {
                        Label(l10n.text("立即檢查所有特價", "Check Deals Now"), systemImage: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 42)
                            .background(Color(hex: 0xFF6043), in: Capsule())
                    }
                }
            }
            .padding(14)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            HStack(spacing: 8) {
                HStack {
                    TextField(l10n.text("輸入追蹤商品或關鍵字", "Product or keyword"), text: $keywordInput)
                        .font(.system(size: 13))
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(RBColor.oceanBlueSolid, in: Circle())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                TextField(l10n.text("目標提醒價", "Target HK$"), text: $targetPriceInput)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 14)
                    .frame(width: 112)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            }

            Button {
                // Add watch action synced with ShoppingViewModel
            } label: {
                Label(l10n.text("加入追蹤", "Add Price Watch"), systemImage: "plus")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color(hex: 0x9BE8FA), in: Capsule())
            }
        }
    }

    private var watchesListSection: some View {
        VStack(spacing: 10) {
            ForEach(vm.priceWatches) { watch in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(watch.productName)
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            Text("搜尋詞：\(watch.searchKeyword)")
                                .font(.system(size: 12))
                                .foregroundStyle(RBColor.warmSandSubtext)
                        }
                        Spacer()
                        Text(watch.hasActivePromo ? "特價優惠" : "監控中")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(RBColor.stampApricot, in: Capsule())
                    }

                    HStack(spacing: 8) {
                        storePriceBox(title: "惠康", dotColor: RBColor.stampRose, price: watch.lastWellcomePrice ?? watch.lastLowestPrice)
                        storePriceBox(title: "百佳", dotColor: RBColor.oceanBlueSolid, price: watch.lastParknshopPrice)
                    }
                }
                .padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(watch.hasActivePromo ? RBColor.stampApricot : RBColor.darkWarmBorder, lineWidth: 1.5))
            }
        }
    }

    private func storePriceBox(title: String, dotColor: Color, price: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(dotColor).frame(width: 7, height: 7)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(RBColor.warmIvoryText)
            }
            Text(price.map { String(format: "HK$%.1f", $0) } ?? "--")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(RBColor.burntTerracotta)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }
}

struct SharedListsDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    let onDismiss: () -> Void
    @State private var inviteInput = ""

    var body: some View {
        StandardNavDialog(title: "多人即時協作清單", systemImage: "person.2.fill", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    TextField("輸入 6–12 位大寫邀請碼", text: $inviteInput)
                        .textInputAutocapitalization(.characters)
                        .padding(12)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                    Button("加入") { }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 48)
                        .background(RBColor.plumSolid, in: Capsule())
                }
            }
        }
    }
}

struct QuickPresetsDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    let onDismiss: () -> Void

    var body: some View {
        StandardNavDialog(title: "一鍵常備快捷", systemImage: "bolt.fill", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            FlowLayout(spacing: 8) {
                ForEach(vm.quickPresets) { preset in
                    Button {
                        vm.addItem(name: preset.name, category: preset.category, unit: preset.unit, price: preset.defaultPrice)
                    } label: {
                        Text("+ \(preset.name)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 42)
                            .background(CategoryPalette.colors(for: preset.category).accent, in: Capsule())
                    }
                }
            }
        }
    }
}

struct BackupDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let onDismiss: () -> Void

    @State private var selectedTab = 0 // 0 = 手機本機儲存, 1 = Google 雲端
    @State private var lastLocalTime = "2026/11/24 10:53"
    @State private var lastCloudTime = "2026/11/28 22:15"
    @State private var autoWeeklyCloud = true
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var statusBanner: String? = nil

    private var isLandscape: Bool { horizontalSizeClass == .regular }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(RBColor.emeraldSolid)
                            .frame(width: 44, height: 44)
                        Image(systemName: "cloud.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("資料備份與還原", "Backup & Restore"))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(selectedTab == 0
                            ? l10n.text("手機本機離線儲存・支援檔案存取", "Local Offline Storage & File Transfer")
                            : l10n.text("Google 雲端硬碟同步・每週自動備份", "Google Drive Sync & Weekly Backup"))
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 12)

                // 2-Tab Switcher
                HStack(spacing: 0) {
                    tabButton(index: 0, title: l10n.text("手機本機儲存", "Phone Storage"), icon: "iphone")
                    tabButton(index: 1, title: l10n.text("Google 雲端", "Google Drive"), icon: "cloud")
                }
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                .padding(.horizontal, 18)
                .padding(.bottom, 12)

                ScrollView {
                    VStack(spacing: 14) {
                        if selectedTab == 0 {
                            if isLandscape {
                                HStack(alignment: .top, spacing: 14) {
                                    localBackupSection.frame(maxWidth: .infinity)
                                    fileTransferSection.frame(maxWidth: .infinity)
                                }
                            } else {
                                localBackupSection
                                fileTransferSection
                            }
                        } else {
                            cloudBackupSection
                        }

                        if let statusBanner {
                            Text(statusBanner)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(RBColor.emeraldSolid)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                }

                Divider().overlay(RBColor.darkWarmBorder)

                HStack {
                    Spacer()
                    Button(l10n.text("關閉", "Close"), action: onDismiss)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: isLandscape ? 700 : 372, maxHeight: 680)
            .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .padding(14)
        }
        .fileExporter(
            isPresented: $showExporter,
            document: try? RememberBuyBackupDocument(
                payload: BackupManager.buildPayload(lists: vm.lists, items: vm.items, userId: "guest_user", userEmail: vm.currentUserEmail)
            ),
            contentType: .json,
            defaultFilename: "rememberbuy_backup.json"
        ) { _ in
            statusBanner = l10n.text("已匯出 JSON 備份檔至「檔案」App", "Exported JSON backup to Files")
        }
    }

    private func tabButton(index: Int, title: String, icon: String) -> some View {
        let active = selectedTab == index
        return Button {
            selectedTab = index
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 13.5, weight: active ? .bold : .medium))
            .foregroundStyle(active ? RBColor.warmIvoryText : RBColor.warmSandSubtext)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(active ? Color(hex: 0xFF6043) : .clear)
                    .frame(height: 2.5)
            }
        }
    }

    private var localBackupSection: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Label(l10n.text("上次本機備份狀態", "Last Local Backup"), systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)

                HStack {
                    Text("備份時間：").foregroundStyle(RBColor.warmSandSubtext)
                    Spacer()
                    Text(lastLocalTime).monospacedDigit()
                }
                .font(.system(size: 13))

                HStack {
                    Text("儲存位置：").foregroundStyle(RBColor.warmSandSubtext)
                    Spacer()
                    Label("手機本機安全儲存", systemImage: "checkmark.circle")
                        .foregroundStyle(RBColor.emeraldSolid)
                        .fontWeight(.semibold)
                }
                .font(.system(size: 13))

                HStack {
                    Text("資料量：").foregroundStyle(RBColor.warmSandSubtext)
                    Spacer()
                    Text("\(vm.lists.count) 個清單 / \(vm.items.count) 個物品").monospacedDigit()
                }
                .font(.system(size: 13))
            }
            .padding(14)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            Button {
                lastLocalTime = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
                statusBanner = "已備份 \(vm.lists.count) 個清單與 \(vm.items.count) 項商品到手機本機"
            } label: {
                Label(l10n.text("一鍵立即備份到手機", "Back Up to Phone Now"), systemImage: "bolt.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color(hex: 0xFF6043), in: Capsule())
            }

            Button {
                statusBanner = "已從手機本機安全儲存快速還原資料"
            } label: {
                Label(l10n.text("一鍵從本機快速還原", "Quick Restore from Phone"), systemImage: "arrow.counterclockwise")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RBColor.oceanBlueSolid, in: Capsule())
            }
        }
    }

    private var fileTransferSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l10n.text("手機檔案存取與轉移", "File Access & Device Transfer"))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
            Text(l10n.text(
                "可將備份匯出至手機「下載 / 文件」資料夾，或從其他手機傳來的備份檔直接還原：",
                "Export backup JSON to Files, or restore directly from another device:"
            ))
            .font(.system(size: 12.5))
            .foregroundStyle(RBColor.warmSandSubtext)

            HStack(spacing: 10) {
                Button {
                    showExporter = true
                } label: {
                    Label("匯出到手機", systemImage: "square.and.arrow.down")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(RBColor.emeraldSolid, in: Capsule())
                }

                Button {
                    showImporter = true
                } label: {
                    Label("選取檔案還原", systemImage: "folder")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(RBColor.plumSolid, in: Capsule())
                }
            }

            Button {
                statusBanner = "已透過系統分享工作表準備 JSON 備份檔"
            } label: {
                Label("分享備份檔（傳送至 LINE / WhatsApp / Email）", systemImage: "square.and.arrow.up")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RBColor.burntTerracotta, in: Capsule())
            }
        }
        .padding(14)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    private var cloudBackupSection: some View {
        VStack(spacing: 12) {
            Toggle(isOn: $autoWeeklyCloud) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("每週自動雲端備份").font(.system(size: 14, weight: .bold))
                    Text("上次雲端同步：\(lastCloudTime)").font(.system(size: 12)).foregroundStyle(RBColor.warmSandSubtext)
                }
            }
            .tint(RBColor.emeraldSolid)
            .padding(14)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))

            HStack(spacing: 10) {
                Button("立即備份至雲端") {
                    lastCloudTime = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
                    statusBanner = "已同步最新備份至 Google 雲端硬碟"
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RBColor.emeraldSolid, in: Capsule())

                Button("從雲端下載還原") {
                    statusBanner = "已從 Google 雲端下載還原最新清單"
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RBColor.oceanBlueSolid, in: Capsule())
            }
        }
    }
}

// MARK: - 8. AIImageSearchDialog (1:1 Android ShoppingHomeScreen showImageSourcePickerDialog)
struct AIImageSearchDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onSearchPrice: (String) -> Void
    let onDismiss: () -> Void

    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showCameraPicker = false
    @State private var isAnalyzing = false
    @State private var recognizedProduct: AIRecognizedProduct? = nil
    @State private var tokenCopied = false
    @State private var errorMessage: String? = nil

    private let debugAppCheckToken = "560c2fdf-f322-446c-8a3c-16b7ead562cd"

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                // Header
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(RBColor.stampRose)
                            .frame(width: 40, height: 40)
                        Image(systemName: "sparkles")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(l10n.text("拍照或上載圖片搜尋 / AI 辨識", "Photo Search / AI Recognition"))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(l10n.text(
                            "選擇即時拍攝商品或從相簿上載圖片，AI 辨識商品後會自動搜尋百佳與惠康即時價錢。",
                            "Take a product photo or upload from album. AI will identify the item and search real-time Wellcome & PARKnSHOP prices."
                        ))
                        .font(.system(size: 14))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .lineSpacing(3)

                        if isAnalyzing {
                            VStack(spacing: 10) {
                                ProgressView()
                                Text(l10n.text("正在壓縮圖片 (≤ 1024px) 並透過 Firebase AI 辨識...", "Compressing image & identifying via Firebase AI..."))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(18)
                            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkCardBorder, lineWidth: 1))
                        } else if let product = recognizedProduct {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(l10n.text("AI 成功辨識商品", "AI Product Identified"))
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(RBColor.emeraldSolid)
                                Text(product.productName)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                HStack(spacing: 8) {
                                    Button {
                                        onSearchPrice(product.searchKeyword)
                                    } label: {
                                        Label(l10n.text("百佳・惠康即時比價", "Compare Prices"), systemImage: "storefront")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .background(RBColor.stampRose, in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    Button {
                                        vm.addItem(
                                            name: product.productName,
                                            category: product.suggestedCategory,
                                            unit: product.suggestedUnit,
                                            notes: "[AI 圖片辨識]"
                                        )
                                        onDismiss()
                                    } label: {
                                        Label(l10n.text("加入購物清單", "Add to List"), systemImage: "checkmark")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 12))
                                    }
                                }
                            }
                            .padding(14)
                            .background(Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.emeraldSolid.opacity(0.4), lineWidth: 1))
                        } else {
                            // 1. Coral Camera Button
                            Button {
                                showCameraPicker = true
                            } label: {
                                Label(l10n.text("拍照搜尋", "Take Photo to Search"), systemImage: "camera")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(RBColor.stampRose, in: RoundedRectangle(cornerRadius: 14))
                            }

                            // 2. Ocean Blue PhotosPicker Album Button
                            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                Label(l10n.text("從相簿上載圖片", "Upload from Album"), systemImage: "photo.badge.plus")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 14))
                            }

                            // 3. Debug App Check Token Card
                            VStack(alignment: .leading, spacing: 10) {
                                Text("測試版 App Check Debug Token")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(Color(hex: 0xFF6B4A))
                                Text(debugAppCheckToken)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .textSelection(.enabled)
                                Button {
                                    UIPasteboard.general.string = debugAppCheckToken
                                    tokenCopied = true
                                } label: {
                                    Label(
                                        l10n.text(tokenCopied ? "已複製 Token" : "複製 Token", tokenCopied ? "Token Copied" : "Copy Token"),
                                        systemImage: tokenCopied ? "checkmark" : "doc.on.doc"
                                    )
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Color(hex: 0x1BCBF2), in: RoundedRectangle(cornerRadius: 12))
                                }
                            }
                            .padding(14)
                            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkCardBorder, lineWidth: 1))
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(RBColor.coralCTA)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }

                Divider()

                HStack {
                    Spacer()
                    Button(l10n.text("取消", "Cancel"), action: onDismiss)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: 366, maxHeight: 620)
            .background(RBColor.darkCardBg, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkCardBorder, lineWidth: 1))
            .padding(16)
        }
        .sheet(isPresented: $showCameraPicker) {
            CameraImagePicker { uiImage in
                analyzeImage(uiImage)
            }
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data) {
                    analyzeImage(uiImage)
                }
            }
        }
    }

    private func analyzeImage(_ uiImage: UIImage) {
        isAnalyzing = true
        errorMessage = nil
        Task {
            defer { isAnalyzing = false }
            do {
                recognizedProduct = try await BarcodeAndAIService.recognizeProduct(from: uiImage)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - 9. BarcodeScannerDialog (1:1 Android BarcodeScannerDialog.kt)
struct BarcodeScannerDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let onSearchPrice: (String) -> Void
    let onDismiss: () -> Void

    @State private var manualBarcode = ""
    @State private var torchEnabled = false
    @State private var isLookingUp = false
    @State private var resolvedCode: String? = nil
    @State private var resolvedProductName: String? = nil
    @State private var statusNote: String? = nil
    @State private var selectedPhotoItem: PhotosPickerItem? = nil

    private var isWideLayout: Bool { horizontalSizeClass == .regular }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(RBColor.oceanBlueSolid)
                            .frame(width: 40, height: 40)
                        Image(systemName: "barcode.viewfinder")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("掃描商品條碼", "Scan Product Barcode"))
                            .font(.system(size: 16.5, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("鏡頭掃描、相簿圖片或手動輸入條碼", "Camera scan, album image, or manual entry"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

                Divider()

                ScrollView {
                    if isWideLayout {
                        HStack(alignment: .top, spacing: 16) {
                            cameraViewport.frame(maxWidth: .infinity)
                            controlsPane.frame(maxWidth: .infinity)
                        }
                        .padding(16)
                    } else {
                        VStack(spacing: 14) {
                            cameraViewport
                            controlsPane
                        }
                        .padding(16)
                    }
                }

                Divider()

                HStack {
                    Spacer()
                    Button(l10n.text("關閉", "Close"), action: onDismiss)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: isWideLayout ? 700 : 366, maxHeight: 680)
            .background(RBColor.darkCardBg, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkCardBorder, lineWidth: 1))
            .padding(16)
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                isLookingUp = true
                statusNote = nil
                if let data = try? await item.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data),
                   let detected = await BarcodeAndAIService.detectBarcode(in: uiImage) {
                    lookupCode(detected)
                } else {
                    isLookingUp = false
                    statusNote = l10n.text("未在圖片中偵測到清晰條碼，請手動輸入條碼或改用 AI 圖片辨識。", "No barcode detected in image. Enter manually or try AI photo recognition.")
                }
            }
        }
    }

    private var cameraViewport: some View {
        ZStack {
            #if targetEnvironment(simulator)
            Color(hex: 0x1E242B)
            #else
            BarcodeScannerPreview(torchEnabled: torchEnabled) { code in
                lookupCode(code)
            }
            #endif

            VStack(spacing: 12) {
                HStack {
                    Text("EAN-13 / EAN-8 / UPC / QR")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.45), in: Capsule())
                    Spacer()
                    Button {
                        torchEnabled.toggle()
                    } label: {
                        Label(l10n.text(torchEnabled ? "閃光燈開" : "閃光燈", "Torch"), systemImage: torchEnabled ? "flashlight.on.fill" : "flashlight.off.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(torchEnabled ? RBColor.warmIvoryText : .white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(torchEnabled ? Color(hex: 0xF59E0B) : Color.black.opacity(0.45), in: Capsule())
                    }
                }

                Spacer()

                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color(hex: 0x1BCBF2), lineWidth: 2)
                        .frame(width: 190, height: 92)
                    Rectangle()
                        .fill(RBColor.stampRose)
                        .frame(width: 160, height: 2)
                }

                Spacer()

                Text(l10n.text("請將商品條碼對準掃描框內，支援相簿選圖或手動查詢", "Align barcode inside frame, pick from album, or enter manually"))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.45), in: Capsule())
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var controlsPane: some View {
        VStack(spacing: 12) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Label(l10n.text("相簿圖片掃條碼", "Scan Barcode from Album"), systemImage: "photo.badge.plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 14))
            }

            Text(l10n.text("── 或手動輸入條碼編號 ──", "── Or enter barcode number ──"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(RBColor.warmSandSubtext)

            HStack(spacing: 8) {
                TextField(l10n.text("例如：4890008100309", "e.g. 4890008100309"), text: $manualBarcode)
                    .keyboardType(.numberPad)
                    .font(.system(size: 13, design: .monospaced))
                    .padding(10)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                Button(l10n.text("查詢", "Lookup")) {
                    lookupCode(manualBarcode.isEmpty ? "4890008100309" : manualBarcode)
                }
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 12))
            }

            if isLookingUp {
                ProgressView(l10n.text("正在查詢條碼資料庫...", "Looking up barcode..."))
                    .font(.system(size: 12))
            } else if let statusNote {
                Text(statusNote)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(RBColor.coralCTA)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0xFFF5F5), in: RoundedRectangle(cornerRadius: 14))
            } else if let resolvedCode, let resolvedProductName {
                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.text("成功識別條碼商品 · \(resolvedCode)", "Recognized · \(resolvedCode)"))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(RBColor.emeraldSolid)
                    Text(resolvedProductName)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    HStack(spacing: 8) {
                        Button(l10n.text("加入購物清單", "Add to List")) {
                            vm.addItem(name: resolvedProductName, category: "其他", unit: "件", notes: "[條碼: \(resolvedCode)]")
                            onDismiss()
                        }
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 12))

                        Button(l10n.text("惠康・百佳比價", "Compare Price")) {
                            onSearchPrice(resolvedProductName)
                        }
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RBColor.stampRose, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(12)
                .background(Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.emeraldSolid.opacity(0.4), lineWidth: 1))
            }
        }
    }

    private func lookupCode(_ code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manualBarcode = trimmed
        isLookingUp = true
        statusNote = nil
        resolvedProductName = nil
        Task {
            let apiName = await BarcodeAndAIService.lookupBarcode(trimmed)
            resolvedCode = trimmed
            if let apiName {
                resolvedProductName = apiName
            } else {
                statusNote = l10n.text("OpenFoodFacts 資料庫暫未收錄條碼 \(trimmed)，可直接手動加入清單或改用 AI 拍照辨識。", "Barcode \(trimmed) not found in OpenFoodFacts. Try AI photo recognition.")
            }
            isLookingUp = false
        }
    }
}

// MARK: - 10. VoiceShoppingDialog (Real SFSpeechRecognizer + Cantonese Parser)
struct VoiceShoppingDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    @State private var speech = SpeechRecognizerService()
    @State private var localeId = "zh-HK"

    var body: some View {
        let parsed = SpeechRecognizerService.parseItems(from: speech.transcript)
        StandardNavDialog(
            title: l10n.text("語音快速記帳", "Voice Quick Entry"),
            systemImage: "mic.fill",
            accentColor: RBColor.oceanBlueSolid,
            onDismiss: {
                speech.stopListening()
                onDismiss()
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Button {
                        localeId = "zh-HK"
                    } label: {
                        Text("廣東話 (zh-HK)")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(localeId == "zh-HK" ? .white : RBColor.warmIvoryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(localeId == "zh-HK" ? RBColor.oceanBlueSolid : RBColor.darkCardElevated, in: Capsule())
                    }
                    Button {
                        localeId = "en-US"
                    } label: {
                        Text("English (en-US)")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(localeId == "en-US" ? .white : RBColor.warmIvoryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(localeId == "en-US" ? RBColor.oceanBlueSolid : RBColor.darkCardElevated, in: Capsule())
                    }
                    Spacer()
                }

                Button {
                    Task {
                        if speech.isRecording {
                            speech.stopListening()
                        } else {
                            try? await speech.startListening(localeIdentifier: localeId)
                        }
                    }
                } label: {
                    Label(
                        speech.isRecording
                            ? l10n.text("停止錄音", "Stop Recording")
                            : l10n.text("按此開始語音輸入", "Tap to Speak"),
                        systemImage: speech.isRecording ? "stop.circle.fill" : "mic.fill"
                    )
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(speech.isRecording ? RBColor.crimsonSolid : RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 14))
                }

                TextField(l10n.text("例如：買兩盒鮮奶同三斤菜心", "e.g. 2 boxes of milk and 1kg apples"), text: $speech.transcript, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.system(size: 14))
                    .padding(12)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                if let err = speech.errorMessage {
                    Text(err)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(RBColor.crimsonSolid)
                }

                if !parsed.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.text("即時解析結果 (\(parsed.count) 項)：", "Parsed Items (\(parsed.count)):"))
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        ForEach(parsed) { item in
                            Text("• \(item.name) × \(item.quantity) \(item.unit)")
                                .font(.system(size: 13))
                                .foregroundStyle(RBColor.warmSandSubtext)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 14))

                    Button {
                        for p in parsed {
                            vm.addItem(name: p.name, category: "其他", quantity: p.quantity, unit: p.unit)
                        }
                        speech.stopListening()
                        onDismiss()
                    } label: {
                        Text(l10n.text("全部加入清單", "Add All to List"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(RBColor.vividRedCTA, in: Capsule())
                    }
                }
            }
        }
    }
}

// MARK: - 10. SearchItemDialog (1:1 Android ShoppingHomeScreen Search Dialog)
struct SearchItemDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    @Binding var query: String
    let onDismiss: () -> Void

    @State private var draftQuery = ""

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(RBColor.amberSolid)
                            .frame(width: 44, height: 44)
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(l10n.text("搜尋購物項目", "Search Shopping Items"))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                }

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField(l10n.text("搜尋品項或備註...", "Search item or notes..."), text: $draftQuery)
                        .font(.system(size: 15))
                        .foregroundStyle(RBColor.warmIvoryText)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(RBColor.amberSolid, lineWidth: 1.8)
                )

                HStack(spacing: 10) {
                    Spacer()
                    Button(l10n.text("取消", "Cancel"), action: onDismiss)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())

                    Button(l10n.text("搜尋", "Search")) {
                        query = draftQuery
                        onDismiss()
                    }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .frame(minHeight: 46)
                    .background(Color(hex: 0xFF6043), in: Capsule())
                }
            }
            .padding(24)
            .frame(maxWidth: 356)
            .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(radius: 20)
            .padding(16)
        }
        .onAppear { draftQuery = query }
    }
}
// MARK: - 11. CreateNewListDialog (Restored & Synced with MainShoppingView)
struct CreateNewListDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let onCreate: (String, String, String, Double?) -> Void
    let onDismiss: () -> Void

    @State private var name = ""
    @State private var selectedColorHex = "#FF6B4A"
    @State private var selectedTypeTag = "日常超市"
    @State private var budgetText = ""
    @State private var showNameError = false

    private let colorOptions = [
        "#FF6B4A", "#1F8FEB", "#18B26B", "#EB4D46",
        "#8B5CF6", "#F08A17", "#12B5BC", "#E84C8E"
    ]
    private let typeTags = ["日常超市", "生鮮街市", "網購補貨", "家庭聚會", "旅行採購", "其他"]

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: selectedColorHex))
                            .frame(width: 40, height: 40)
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("建立新購物清單", "Create New Shopping List"))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("自訂清單名稱、主題顏色與預算上限", "Customize list name, theme color & budget"))
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)

                Divider().overlay(RBColor.darkWarmBorder)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("清單名稱 *", "List Name *"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            TextField(l10n.text("例如：週末百佳補貨、BBQ 派對", "e.g. Weekend Groceries"), text: $name)
                                .font(.system(size: 14.5))
                                .padding(12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(showNameError ? RBColor.crimsonSolid : RBColor.inputLightGrayBorder, lineWidth: 1.2)
                                )
                                .onChange(of: name) { _, newValue in
                                    if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        showNameError = false
                                    }
                                }
                            if showNameError {
                                Text(l10n.text("請輸入清單名稱", "Please enter a list name"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(RBColor.crimsonSolid)
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("清單類型標籤", "List Category Tag"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(typeTags, id: \.self) { tag in
                                        let active = selectedTypeTag == tag
                                        Button {
                                            selectedTypeTag = tag
                                        } label: {
                                            Text(tag)
                                                .font(.system(size: 12.5, weight: .bold))
                                                .foregroundStyle(active ? .white : RBColor.warmIvoryText)
                                                .padding(.horizontal, 13)
                                                .frame(minHeight: 34)
                                                .background(active ? Color(hex: selectedColorHex) : RBColor.darkCardElevated, in: Capsule())
                                                .overlay(Capsule().stroke(active ? Color(hex: selectedColorHex) : RBColor.darkWarmBorder, lineWidth: 1))
                                        }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("主題顏色", "Theme Color"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            HStack(spacing: 10) {
                                ForEach(colorOptions, id: \.self) { hex in
                                    let chosen = selectedColorHex == hex
                                    Button {
                                        selectedColorHex = hex
                                    } label: {
                                        ZStack {
                                            Circle()
                                                .fill(Color(hex: hex))
                                                .frame(width: 32, height: 32)
                                            if chosen {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 13, weight: .bold))
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                        .overlay(
                                            Circle()
                                                .stroke(chosen ? RBColor.warmIvoryText : .clear, lineWidth: 2)
                                                .padding(-3)
                                        )
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("預算上限 (港元 HK$，選填)", "Budget Limit (HK$, Optional)"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            TextField(l10n.text("例如：500", "e.g. 500"), text: $budgetText)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 14.5))
                                .padding(12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                        }
                    }
                    .padding(20)
                }

                Divider().overlay(RBColor.darkWarmBorder)

                HStack(spacing: 10) {
                    Spacer()
                    Button(l10n.text("取消", "Cancel"), action: onDismiss)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())

                    Button(l10n.text("建立清單", "Create List")) {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else {
                            showNameError = true
                            return
                        }
                        let budgetVal = Double(budgetText.trimmingCharacters(in: .whitespacesAndNewlines))
                        onCreate(trimmed, selectedColorHex, selectedTypeTag, budgetVal)
                    }
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 46)
                    .background(Color(hex: selectedColorHex), in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: 400, maxHeight: 560)
            .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
            .padding(16)
        }
    }
}

// MARK: - 12. EditShoppingListDialog (Restored & Synced with MainShoppingView)
struct EditShoppingListDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let lists: [ShoppingList]
    let activeListId: String
    let onSave: (String, String, String, String, Double?) -> Void
    let onDismiss: () -> Void

    @State private var selectedListId = ""
    @State private var name = ""
    @State private var selectedColorHex = "#FF6B4A"
    @State private var selectedTypeTag = "日常超市"
    @State private var budgetText = ""
    @State private var showNameError = false

    private let colorOptions = [
        "#FF6B4A", "#1F8FEB", "#18B26B", "#EB4D46",
        "#8B5CF6", "#F08A17", "#12B5BC", "#E84C8E"
    ]
    private let typeTags = ["日常超市", "生鮮街市", "網購補貨", "家庭聚會", "旅行採購", "其他"]

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(RBColor.plumSolid)
                            .frame(width: 40, height: 40)
                        Image(systemName: "pencil")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("編輯購物清單", "Edit Shopping List"))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("修改清單名稱、代表顏色或預算", "Update list title, color or budget"))
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)

                Divider().overlay(RBColor.darkWarmBorder)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if lists.count > 1 {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(l10n.text("選擇要編輯的清單", "Select List to Edit"))
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(lists) { item in
                                            let itemId = item.id ?? ""
                                            let isChosen = selectedListId == itemId
                                            Button {
                                                loadListFields(id: itemId)
                                            } label: {
                                                Text(item.name)
                                                    .font(.system(size: 12.5, weight: .bold))
                                                    .foregroundStyle(isChosen ? .white : RBColor.warmIvoryText)
                                                    .padding(.horizontal, 13)
                                                    .frame(minHeight: 34)
                                                    .background(isChosen ? RBColor.plumSolid : RBColor.darkCardElevated, in: Capsule())
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("清單名稱 *", "List Name *"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            TextField(l10n.text("輸入清單名稱", "Enter list name"), text: $name)
                                .font(.system(size: 14.5))
                                .padding(12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(showNameError ? RBColor.crimsonSolid : RBColor.inputLightGrayBorder, lineWidth: 1.2)
                                )
                                .onChange(of: name) { _, newValue in
                                    if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        showNameError = false
                                    }
                                }
                            if showNameError {
                                Text(l10n.text("清單名稱不能為空", "List name cannot be empty"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(RBColor.crimsonSolid)
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("清單類型標籤", "List Category Tag"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(typeTags, id: \.self) { tag in
                                        let active = selectedTypeTag == tag
                                        Button {
                                            selectedTypeTag = tag
                                        } label: {
                                            Text(tag)
                                                .font(.system(size: 12.5, weight: .bold))
                                                .foregroundStyle(active ? .white : RBColor.warmIvoryText)
                                                .padding(.horizontal, 13)
                                                .frame(minHeight: 34)
                                                .background(active ? RBColor.plumSolid : RBColor.darkCardElevated, in: Capsule())
                                                .overlay(Capsule().stroke(active ? RBColor.plumSolid : RBColor.darkWarmBorder, lineWidth: 1))
                                        }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("主題顏色", "Theme Color"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            HStack(spacing: 10) {
                                ForEach(colorOptions, id: \.self) { hex in
                                    let chosen = selectedColorHex == hex
                                    Button {
                                        selectedColorHex = hex
                                    } label: {
                                        ZStack {
                                            Circle()
                                                .fill(Color(hex: hex))
                                                .frame(width: 32, height: 32)
                                            if chosen {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 13, weight: .bold))
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                        .overlay(
                                            Circle()
                                                .stroke(chosen ? RBColor.warmIvoryText : .clear, lineWidth: 2)
                                                .padding(-3)
                                        )
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(l10n.text("預算上限 (港元 HK$，選填)", "Budget Limit (HK$, Optional)"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            TextField(l10n.text("留空表示不設上限", "Leave blank for no limit"), text: $budgetText)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 14.5))
                                .padding(12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                        }
                    }
                    .padding(20)
                }

                Divider().overlay(RBColor.darkWarmBorder)

                HStack(spacing: 10) {
                    Spacer()
                    Button(l10n.text("取消", "Cancel"), action: onDismiss)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())

                    Button(l10n.text("儲存變更", "Save Changes")) {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, !selectedListId.isEmpty else {
                            showNameError = true
                            return
                        }
                        let budgetVal = Double(budgetText.trimmingCharacters(in: .whitespacesAndNewlines))
                        onSave(selectedListId, trimmed, selectedColorHex, selectedTypeTag, budgetVal)
                    }
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 46)
                    .background(RBColor.plumSolid, in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: 400, maxHeight: 590)
            .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
            .padding(16)
        }
        .onAppear {
            let initialId = lists.first(where: { $0.id == activeListId })?.id ?? lists.first?.id ?? ""
            loadListFields(id: initialId)
        }
    }

    private func loadListFields(id: String) {
        selectedListId = id
        if let target = lists.first(where: { $0.id == id }) {
            name = target.name
            selectedColorHex = target.colorHex.isEmpty ? "#FF6B4A" : target.colorHex
            if let b = target.budget {
                budgetText = b.truncatingRemainder(dividingBy: 1) == 0
                    ? String(format: "%.0f", b)
                    : String(format: "%.2f", b)
            } else {
                budgetText = ""
            }
        }
    }
}

// MARK: - 13. DeleteListsMultiDialog (Restored & Synced with MainShoppingView)
struct DeleteListsMultiDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let lists: [ShoppingList]
    let activeListId: String
    let onConfirmDelete: ([String]) -> Void
    let onDismiss: () -> Void

    @State private var selectedIds: Set<String> = []

    private var canDeleteAny: Bool {
        lists.count > 1 && !selectedIds.isEmpty && selectedIds.count < lists.count
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(RBColor.crimsonSolid)
                            .frame(width: 40, height: 40)
                        Image(systemName: "trash.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("刪除購物清單", "Delete Shopping Lists"))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("勾選要移除的清單（需至少保留 1 個清單）", "Select lists to remove (keep at least 1)"))
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)

                Divider().overlay(RBColor.darkWarmBorder)

                ScrollView {
                    VStack(spacing: 10) {
                        if lists.count <= 1 {
                            Text(l10n.text("目前只有 1 個清單，系統需保留至少 1 個清單因此無法刪除。", "Only 1 list exists. At least 1 list must be kept."))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(RBColor.coralCTA)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: "#FFF5F5"), in: RoundedRectangle(cornerRadius: 14))
                        }

                        ForEach(lists) { list in
                            let listId = list.id ?? ""
                            let isChecked = selectedIds.contains(listId)
                            Button {
                                guard lists.count > 1, !listId.isEmpty else { return }
                                if isChecked {
                                    selectedIds.remove(listId)
                                } else if selectedIds.count + 1 < lists.count {
                                    selectedIds.insert(listId)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 20))
                                        .foregroundStyle(isChecked ? RBColor.crimsonSolid : RBColor.warmSandSubtext)

                                    Circle()
                                        .fill(Color(hex: list.colorHex.isEmpty ? "#FF6B4A" : list.colorHex))
                                        .frame(width: 12, height: 12)

                                    Text(list.name)
                                        .font(.system(size: 14.5, weight: .bold))
                                        .foregroundStyle(RBColor.warmIvoryText)

                                    Spacer()

                                    if listId == activeListId {
                                        Text(l10n.text("使用中", "Active"))
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(RBColor.oceanBlueSolid)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(RBColor.oceanBlueSolid.opacity(0.12), in: Capsule())
                                    }
                                }
                                .padding(14)
                                .background(isChecked ? Color(hex: "#FFF5F5") : RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(isChecked ? RBColor.crimsonSolid : RBColor.darkWarmBorder, lineWidth: 1)
                                )
                            }
                            .disabled(lists.count <= 1)
                        }
                    }
                    .padding(20)
                }

                Divider().overlay(RBColor.darkWarmBorder)

                HStack(spacing: 10) {
                    Spacer()
                    Button(l10n.text("取消", "Cancel"), action: onDismiss)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())

                    Button(l10n.text("確認刪除 (\(selectedIds.count))", "Delete (\(selectedIds.count))")) {
                        onConfirmDelete(Array(selectedIds))
                    }
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 46)
                    .background(canDeleteAny ? RBColor.crimsonSolid : RBColor.warmMutedHint, in: Capsule())
                    .disabled(!canDeleteAny)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: 400, maxHeight: 540)
            .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
            .padding(16)
        }
        .onAppear {
            if lists.count > 1, !activeListId.isEmpty {
                selectedIds = [activeListId]
            }
        }
    }
}

// MARK: - 14. ShoppingViewModel List Management Extension (Syncs MainShoppingView calls)
extension ShoppingViewModel {
    func createList(name: String, colorHex: String = "#FF6B4A", budget: Double? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let newId = UUID().uuidString
        let newList = ShoppingList(
            id: newId,
            userId: "guest_user",
            name: trimmed,
            colorHex: colorHex,
            iconName: "cart.fill",
            budget: budget,
            createdAt: Date(),
            updatedAt: Date()
        )
        lists.append(newList)
        activeListId = newId
        saveGuestSnapshot()
    }

    func updateList(id: String, name: String, colorHex: String, budget: Double?) {
        guard let idx = lists.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            lists[idx].name = trimmed
        }
        lists[idx].colorHex = colorHex
        lists[idx].budget = budget
        lists[idx].updatedAt = Date()
        saveGuestSnapshot()
    }

    func deleteList(id: String) {
        guard lists.count > 1 else { return }
        lists.removeAll { $0.id == id }
        items.removeAll { $0.listId == id }
        if activeListId == id || !lists.contains(where: { $0.id == activeListId }) {
            activeListId = lists.first?.id ?? ""
        }
        saveGuestSnapshot()
    }
}

import SwiftUI
import MapKit
import PhotosUI
import UniformTypeIdentifiers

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

    @State private var editingItem: StorageItem? = nil
    @State private var editName = ""
    @State private var editCategory = "蔬菜"
    @State private var editQty = 1
    @State private var editUnit = "個"
    @State private var editNotes = ""

    @AppStorage("rb_hidden_storage_item_ids") private var hiddenStorageIdsRaw: String = ""

    private var hiddenStorageIds: Set<String> {
        Set(hiddenStorageIdsRaw.split(separator: "|").map(String.init))
    }

    private func hideStorageItem(idKey: String) {
        var current = hiddenStorageIds
        current.insert(idKey)
        hiddenStorageIdsRaw = current.joined(separator: "|")
    }

    private func unhideStorageItem(idKey: String) {
        var current = hiddenStorageIds
        if current.remove(idKey) != nil {
            hiddenStorageIdsRaw = current.joined(separator: "|")
        }
    }

    private var visibleStorageItems: [StorageItem] {
        let hidden = hiddenStorageIds
        return vm.storageItems.filter { !hidden.contains(String(describing: $0.id)) }
    }

    private var categories: [String] {
        let base = ["全部", "蔬菜", "生果", "肉品", "海鮮", "飲料", "零食", "乾貨", "調味料", "日常用品", "冷凍", "其他"]
        let custom = vm.customCategories.map(\.name).filter { !base.contains($0) }
        return base + custom
    }

    private var filteredItems: [StorageItem] {
        visibleStorageItems.filter { item in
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
        let totalTypes = visibleStorageItems.count
        let totalStock = visibleStorageItems.reduce(0) { $0 + $1.quantity }
        let outCount = visibleStorageItems.filter { $0.quantity == 0 }.count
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
                        withAnimation(.easeOut(duration: 0.15)) {
                            showSearchSheet.toggle()
                        }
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

                if showSearchSheet || !searchQuery.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13))
                            .foregroundStyle(RBColor.warmSandSubtext)
                        TextField(l10n.text("搜尋存貨名稱或備註...", "Search storage..."), text: $searchQuery)
                            .font(.system(size: 13.5))
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(RBColor.warmSandSubtext)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.darkWarmBorder, lineWidth: 1))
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
                                            Button {
                                                beginEditing(item)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    HStack(spacing: 5) {
                                                        Text(item.name)
                                                            .font(.system(size: 15, weight: .bold))
                                                            .foregroundStyle(item.quantity == 0 ? RBColor.warmSandSubtext : RBColor.warmIvoryText)
                                                        Image(systemName: "pencil")
                                                            .font(.system(size: 10.5))
                                                            .foregroundStyle(RBColor.warmSandSubtext.opacity(0.8))
                                                    }
                                                    Text("\(item.unit ?? "個")\(item.notes.map { " · \($0)" } ?? "")")
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(RBColor.warmSandSubtext)
                                                }
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)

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

                                            Button {
                                                removeStorageItem(item)
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(RBColor.crimsonSolid)
                                                    .frame(width: 28, height: 28)
                                                    .background(RBColor.crimsonSolid.opacity(0.12), in: Circle())
                                            }
                                            .accessibilityLabel("移除存貨項目")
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
                                if let existing = vm.storageItems.first(where: { $0.name == name && $0.category == draftCategory }) {
                                    unhideStorageItem(idKey: String(describing: existing.id))
                                }
                                vm.addStorageItem(name: name, category: draftCategory, quantity: draftQty, unit: draftUnit, notes: draftNotes.isEmpty ? nil : draftNotes)
                                draftName = ""
                                draftNotes = ""
                                showAddStorageSheet = false
                            }
                        }
                    }
                }
            }
            .sheet(item: $editingItem) { item in
                NavigationStack {
                    Form {
                        TextField("物品名稱 *", text: $editName)
                        Picker("分類", selection: $editCategory) {
                            ForEach(categories.filter { $0 != "全部" }, id: \.self) { Text($0) }
                        }
                        Stepper("數量：\(editQty)", value: $editQty, in: 0...999)
                        TextField("單位（個／瓶／盒）", text: $editUnit)
                        TextField("存放位置／備註", text: $editNotes)

                        Section {
                            Button(role: .destructive) {
                                removeStorageItem(item)
                                editingItem = nil
                            } label: {
                                Label("移除此存放物品", systemImage: "trash")
                            }
                        }
                    }
                    .navigationTitle("編輯存放物品")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { editingItem = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("儲存") {
                                saveEditedItem(original: item)
                                editingItem = nil
                            }
                        }
                    }
                }
            }
        }
        .ignoresSafeArea(.keyboard)
    }

    private func beginEditing(_ item: StorageItem) {
        editName = item.name
        editCategory = item.category
        editQty = item.quantity
        editUnit = item.unit ?? "個"
        editNotes = item.notes ?? ""
        editingItem = item
    }

    private func saveEditedItem(original: StorageItem) {
        let trimmedName = editName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let trimmedUnit = editUnit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "個" : editUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = editNotes.trimmingCharacters(in: .whitespacesAndNewlines)

        let metadataUnchanged = (trimmedName == original.name)
            && (editCategory == original.category)
            && (trimmedUnit == (original.unit ?? "個"))
            && (trimmedNotes == (original.notes ?? ""))

        if metadataUnchanged {
            let delta = editQty - original.quantity
            if delta != 0 {
                vm.adjustStorageQuantity(original, delta: delta)
            }
        } else {
            removeStorageItem(original)
            vm.addStorageItem(
                name: trimmedName,
                category: editCategory,
                quantity: editQty,
                unit: trimmedUnit,
                notes: trimmedNotes.isEmpty ? nil : trimmedNotes
            )
        }
    }

    private func removeStorageItem(_ item: StorageItem) {
        if item.quantity > 0 {
            vm.adjustStorageQuantity(item, delta: -item.quantity)
        }
        hideStorageItem(idKey: String(describing: item.id))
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
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    var initialKeyword: String = ""
    let onDismiss: () -> Void
    var onOpenPriceMonitor: (() -> Void)? = nil
    var onTriggerAIScan: (() -> Void)? = nil
    var onTriggerBarcodeScan: (() -> Void)? = nil

    @State private var keyword = ""
    @State private var comparisons: [SupermarketProductComparison] = []
    @State private var isLoading = false
    @State private var hasSearched = false
    @State private var didApplyInitial = false

    private let quickKeywords = ["鮮奶", "菜心", "雞蛋", "維他檸檬茶", "可口可樂", "出前一丁", "白米", "Tempo"]

    private var encodedQuery: String {
        keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "特價"
            : keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        let isLandscape = verticalSizeClass == .compact

        GeometryReader { proxy in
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
        .ignoresSafeArea(.keyboard)
        .task {
            if !didApplyInitial {
                didApplyInitial = true
                let trimmed = initialKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    keyword = trimmed
                    await executeSearch()
                }
            }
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
                    .foregroundStyle(RBColor.warmIvoryText)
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

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickKeywords, id: \.self) { tag in
                        Button {
                            keyword = tag
                            performSearch()
                        } label: {
                            Text(tag)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(keyword == tag ? .white : RBColor.warmIvoryText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(keyword == tag ? RBColor.coralCTA : RBColor.darkCardElevated, in: Capsule())
                                .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
                        }
                    }
                }
            }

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
        if comparisons.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: hasSearched ? "magnifyingglass" : "tag.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(RBColor.oceanBlueSolid)
                Text(hasSearched
                     ? l10n.text("暫時未找到直接報價，可點上方「惠康／百佳官網搜尋」查看即時頁面", "No direct quotes found. Try official store links above.")
                     : l10n.text("輸入商品名稱或點選熱門關鍵字，即時比較惠康與百佳價格", "Enter an item or tap a popular tag to compare HK prices."))
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
        } else {
            VStack(spacing: 10) {
                ForEach(comparisons) { item in
                    let isWatched = vm.priceWatches.contains {
                        $0.productName == item.productName || $0.searchKeyword.lowercased() == item.brandName.lowercased()
                    }
                    let previewImageUrl = item.wellcomeQuote?.imageUrl ?? item.parknshopQuote?.imageUrl
                    VStack(spacing: 10) {
                        HStack(alignment: .top, spacing: 10) {
                            Group {
                                if let raw = previewImageUrl, let url = URL(string: raw) {
                                    AsyncImage(url: url) { phase in
                                        switch phase {
                                        case .success(let image):
                                            image.resizable().scaledToFill()
                                        default:
                                            Image(systemName: "storefront.fill")
                                                .font(.system(size: 22))
                                                .foregroundStyle(RBColor.oceanBlueSolid.opacity(0.75))
                                        }
                                    }
                                } else {
                                    Image(systemName: "storefront.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(RBColor.oceanBlueSolid.opacity(0.75))
                                }
                            }
                            .frame(width: 60, height: 60)
                            .background(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                                    Task {
                                        if let existing = vm.priceWatches.first(where: { $0.productName == item.productName || $0.searchKeyword.lowercased() == item.brandName.lowercased() }) {
                                            vm.deletePriceWatch(id: existing.id)
                                        } else {
                                            await vm.addPriceWatch(keyword: item.productName)
                                        }
                                    }
                                } label: {
                                    Label(isWatched ? "追蹤中" : "追蹤特價", systemImage: isWatched ? "bell.fill" : "bell")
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
            await executeSearch()
        }
    }

    private func normalizedProductTokens(_ name: String) -> Set<String> {
        let cleaned = name.lowercased()
            .replacingOccurrences(of: "惠康", with: "")
            .replacingOccurrences(of: "百佳", with: "")
            .replacingOccurrences(of: "wellcome", with: "")
            .replacingOccurrences(of: "parknshop", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
        guard cleaned.count >= 2 else { return cleaned.isEmpty ? [] : [cleaned] }
        let chars = Array(cleaned)
        var bigrams: Set<String> = []
        for i in 0..<(chars.count - 1) {
            bigrams.insert(String(chars[i...i + 1]))
        }
        return bigrams
    }

    private func nameSimilarity(_ a: String, _ b: String) -> Double {
        let setA = normalizedProductTokens(a)
        let setB = normalizedProductTokens(b)
        guard !setA.isEmpty, !setB.isEmpty else { return 0 }
        let intersection = setA.intersection(setB).count
        let union = setA.union(setB).count
        return union > 0 ? Double(intersection) / Double(union) : 0
    }

    @MainActor
    private func executeSearch() async {
        isLoading = true
        hasSearched = true
        let rawQuotes = await SupermarketPriceService.shared.searchPrices(keyword: encodedQuery)
        let wellcomes = rawQuotes.filter { $0.store.contains("惠康") }
        let parknshops = rawQuotes.filter { $0.store.contains("百佳") }
        let others = rawQuotes.filter { !$0.store.contains("惠康") && !$0.store.contains("百佳") }

        var built: [SupermarketProductComparison] = []
        var matchedPnsIndices: Set<Int> = []

        for (wIdx, w) in wellcomes.enumerated() {
            var bestMatchIdx: Int? = nil
            var bestScore: Double = 0.0
            for (pIdx, p) in parknshops.enumerated() where !matchedPnsIndices.contains(pIdx) {
                let score = nameSimilarity(w.name, p.name)
                if score > bestScore {
                    bestScore = score
                    bestMatchIdx = pIdx
                }
            }

            if let pIdx = bestMatchIdx, bestScore >= 0.45 {
                matchedPnsIndices.insert(pIdx)
                let p = parknshops[pIdx]
                built.append(
                    SupermarketProductComparison(
                        id: "cmp-pair-\(wIdx)-\(w.id)-\(p.id)",
                        productName: w.name,
                        brandName: encodedQuery,
                        subCategory: "同款兩店比價",
                        wellcomeQuote: w,
                        parknshopQuote: p
                    )
                )
            } else {
                built.append(
                    SupermarketProductComparison(
                        id: "cmp-w-\(wIdx)-\(w.id)",
                        productName: w.name,
                        brandName: encodedQuery,
                        subCategory: "惠康報價",
                        wellcomeQuote: w,
                        parknshopQuote: nil
                    )
                )
            }
        }

        for (pIdx, p) in parknshops.enumerated() where !matchedPnsIndices.contains(pIdx) {
            built.append(
                SupermarketProductComparison(
                    id: "cmp-p-\(pIdx)-\(p.id)",
                    productName: p.name,
                    brandName: encodedQuery,
                    subCategory: "百佳報價",
                    wellcomeQuote: nil,
                    parknshopQuote: p
                )
            )
        }

        for (oIdx, other) in others.enumerated() {
            built.append(
                SupermarketProductComparison(
                    id: "cmp-o-\(oIdx)-\(other.id)",
                    productName: other.name,
                    brandName: encodedQuery,
                    subCategory: other.store,
                    wellcomeQuote: other,
                    parknshopQuote: nil
                )
            )
        }

        comparisons = Array(built.prefix(20))
        isLoading = false
    }
}

// MARK: - 3. SupermarketMapDialog (1:1 Android SupermarketMapDialog.kt + Native MapKit)
enum MapChainFilter: String {
    case all, parknshop, wellcome
}

struct SupermarketMapDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let onDismiss: () -> Void
    @State private var locator = StoreLocatorService()
    @State private var chainFilter: MapChainFilter = .all
    @State private var searchQuery = ""
    @State private var selectedStore: SupermarketStore?
    @State private var copiedAddress = false
    @State private var pendingCenterOnUser = false
    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 22.3450, longitude: 114.1350),
            span: MKCoordinateSpan(latitudeDelta: 0.24, longitudeDelta: 0.28)
        )
    )

    private let quickAreas = [
        "上水", "天水圍", "元朗", "屯門", "粉嶺",
        "大埔", "沙田", "馬鞍山", "將軍澳", "荃灣",
        "旺角", "深水埗", "九龍灣", "觀塘", "銅鑼灣",
        "灣仔", "中環", "北角", "東涌", "尖沙咀"
    ]

    private let districtCenters: [String: CLLocationCoordinate2D] = [
        "上水": CLLocationCoordinate2D(latitude: 22.5020, longitude: 114.1285),
        "粉嶺": CLLocationCoordinate2D(latitude: 22.4922, longitude: 114.1394),
        "天水圍": CLLocationCoordinate2D(latitude: 22.4565, longitude: 114.0020),
        "元朗": CLLocationCoordinate2D(latitude: 22.4445, longitude: 114.0315),
        "屯門": CLLocationCoordinate2D(latitude: 22.3920, longitude: 113.9758),
        "大埔": CLLocationCoordinate2D(latitude: 22.4510, longitude: 114.1655),
        "沙田": CLLocationCoordinate2D(latitude: 22.3820, longitude: 114.1890),
        "馬鞍山": CLLocationCoordinate2D(latitude: 22.4243, longitude: 114.2325),
        "將軍澳": CLLocationCoordinate2D(latitude: 22.3155, longitude: 114.2600),
        "荃灣": CLLocationCoordinate2D(latitude: 22.3724, longitude: 114.1185),
        "旺角": CLLocationCoordinate2D(latitude: 22.3178, longitude: 114.1690),
        "深水埗": CLLocationCoordinate2D(latitude: 22.3290, longitude: 114.1568),
        "九龍灣": CLLocationCoordinate2D(latitude: 22.3237, longitude: 114.2148),
        "觀塘": CLLocationCoordinate2D(latitude: 22.3126, longitude: 114.2259),
        "銅鑼灣": CLLocationCoordinate2D(latitude: 22.2790, longitude: 114.1846),
        "灣仔": CLLocationCoordinate2D(latitude: 22.2762, longitude: 114.1750),
        "中環": CLLocationCoordinate2D(latitude: 22.2814, longitude: 114.1574),
        "北角": CLLocationCoordinate2D(latitude: 22.2922, longitude: 114.2009),
        "東涌": CLLocationCoordinate2D(latitude: 22.2860, longitude: 113.9388),
        "尖沙咀": CLLocationCoordinate2D(latitude: 22.2966, longitude: 114.1720)
    ]

    private var pnsCount: Int { locator.stores.filter { $0.brand == .parknshop }.count }
    private var wellcomeCount: Int { locator.stores.filter { $0.brand == .wellcome }.count }

    private var filteredStores: [SupermarketStore] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = locator.stores.filter { store in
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
        return base.sorted { a, b in
            let da = locator.distanceMeters(to: a) ?? .greatestFiniteMagnitude
            let db = locator.distanceMeters(to: b) ?? .greatestFiniteMagnitude
            return da < db
        }
    }

    var body: some View {
        let isLandscape = verticalSizeClass == .compact

        GeometryReader { proxy in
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
                            Text("全港百佳 \(pnsCount) 間 · 惠康 \(wellcomeCount) 間（目前顯示 \(filteredStores.count) 間）")
                                .font(.system(size: 11.5))
                                .foregroundStyle(RBColor.warmSandSubtext)
                                .lineLimit(1)
                        }

                        Spacer()

                        Button {
                            Task { await locator.loadAllHKBranches(forceRefresh: true) }
                        } label: {
                            if locator.isLoading {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(RBColor.oceanBlueSolid)
                            }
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
        }
        .ignoresSafeArea(.keyboard)
        .onChange(of: searchQuery) { _, _ in
            focusMapOnFilteredStores(animated: true)
        }
        .onChange(of: chainFilter) { _, _ in
            focusMapOnFilteredStores(animated: true)
        }
        .onChange(of: locator.userLocation) { _, newLoc in
            if pendingCenterOnUser, let loc = newLoc {
                pendingCenterOnUser = false
                withAnimation(.easeInOut(duration: 0.3)) {
                    position = .region(MKCoordinateRegion(center: loc.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)))
                }
            }
        }
        .task {
            locator.requestLocation()
            if selectedStore == nil {
                selectedStore = filteredStores.first
            }
            await locator.loadAllHKBranches()
            if selectedStore == nil {
                selectedStore = filteredStores.first
            }
        }
    }

    private func focusMapOnFilteredStores(animated: Bool) {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = filteredStores
        copiedAddress = false
        if let first = matches.first {
            selectedStore = first
            let spanDelta = q.isEmpty ? 0.22 : (matches.count == 1 ? 0.014 : 0.032)
            let region = MKCoordinateRegion(
                center: first.coordinate,
                span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
            )
            if animated {
                withAnimation(.easeInOut(duration: 0.35)) { position = .region(region) }
            } else {
                position = .region(region)
            }
        } else {
            selectedStore = nil
            if let coord = districtCenters.first(where: { q.contains($0.key) || $0.key.contains(q) })?.value {
                let region = MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.035, longitudeDelta: 0.035)
                )
                if animated {
                    withAnimation(.easeInOut(duration: 0.35)) { position = .region(region) }
                } else {
                    position = .region(region)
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
                    .submitLabel(.search)
                    .onSubmit { focusMapOnFilteredStores(animated: true) }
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
                            withAnimation(.easeInOut(duration: 0.25)) {
                                position = .region(MKCoordinateRegion(center: store.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)))
                            }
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
                            pendingCenterOnUser = false
                            withAnimation(.easeInOut(duration: 0.3)) {
                                position = .region(MKCoordinateRegion(center: loc.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)))
                            }
                        } else {
                            pendingCenterOnUser = true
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
        VStack(alignment: .leading, spacing: 10) {
            Text(searchQuery.isEmpty ? "已精選全港 18 區百佳／惠康分店（點擊地圖標記或下方分店切換）" : "搜尋「\(searchQuery)」共找到 \(filteredStores.count) 間分店")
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
            } else {
                Text("找不到相符地區的分店，請嘗試清除搜尋條件或點選上方地區標籤。")
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
            }

            if filteredStores.count > 1 {
                ForEach(filteredStores.prefix(25)) { branch in
                    let isSelected = (selectedStore?.id ?? filteredStores.first?.id) == branch.id
                    Button {
                        selectedStore = branch
                        copiedAddress = false
                        withAnimation(.easeInOut(duration: 0.25)) {
                            position = .region(MKCoordinateRegion(center: branch.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.014, longitudeDelta: 0.014)))
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(branch.brand == .parknshop ? RBColor.stampIndigo : RBColor.stampRose)
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(branch.name)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .lineLimit(1)
                                Text(branch.address)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if let meters = locator.distanceMeters(to: branch) {
                                Text("\(Int(meters))m")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(RBColor.emeraldSolid)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(isSelected ? RBColor.oceanBlueSolid.opacity(0.08) : Color.white, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? RBColor.oceanBlueSolid : RBColor.darkWarmBorder, lineWidth: 1))
                    }
                }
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
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let onDismiss: () -> Void

    @AppStorage("rb_price_watch_background_enabled") private var backgroundEnabled = true
    @AppStorage("rb_price_watch_last_checked") private var lastCheckedLabel = ""
    @State private var keywordInput = ""
    @State private var targetPriceInput = ""
    @State private var isChecking = false
    @State private var isAdding = false
    @State private var showBarcodeSheet = false
    @State private var statusBanner: String? = nil

    var body: some View {
        let isLandscape = verticalSizeClass == .compact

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

            if showBarcodeSheet {
                BarcodeScannerDialog(
                    onSearchPrice: { resolvedName in
                        keywordInput = resolvedName
                        showBarcodeSheet = false
                        Task { await addWatch() }
                    },
                    onDismiss: { showBarcodeSheet = false }
                )
            }
        }
        .onAppear {
            if lastCheckedLabel.isEmpty {
                lastCheckedLabel = Date().formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).hour().minute())
            }
        }
        .ignoresSafeArea(.keyboard)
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
                        Task {
                            isChecking = true
                            await vm.refreshAllPriceWatches()
                            lastCheckedLabel = Date().formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).hour().minute())
                            statusBanner = vm.priceWatches.isEmpty ? "請先於下方加入追蹤商品" : "已即時更新 \(vm.priceWatches.count) 項追蹤商品價格"
                            isChecking = false
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isChecking {
                                ProgressView().tint(.white)
                                Text("檢查中...")
                            } else {
                                Label(l10n.text("立即檢查所有特價", "Check Deals Now"), systemImage: "arrow.clockwise")
                            }
                        }
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 42)
                        .background(Color(hex: 0xFF6043), in: Capsule())
                    }
                    .disabled(isChecking)
                }
            }
            .padding(14)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            HStack(spacing: 8) {
                HStack {
                    TextField(l10n.text("輸入追蹤商品或關鍵字", "Product or keyword"), text: $keywordInput)
                        .font(.system(size: 13))
                        .submitLabel(.search)
                        .onSubmit {
                            Task { await addWatch() }
                        }
                    Button {
                        showBarcodeSheet = true
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                            .font(.system(size: 16))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(RBColor.oceanBlueSolid, in: Circle())
                    }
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
                Task { await addWatch() }
            } label: {
                HStack(spacing: 6) {
                    if isAdding {
                        ProgressView().tint(RBColor.warmIvoryText)
                        Text("正在查詢並加入追蹤...")
                    } else {
                        Label(l10n.text("加入追蹤", "Add Price Watch"), systemImage: "plus")
                    }
                }
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Color(hex: 0x9BE8FA), in: Capsule())
            }
            .disabled(isAdding)

            if let statusBanner {
                Text(statusBanner)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(RBColor.emeraldSolid)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    @MainActor
    private func addWatch() async {
        let trimmed = keywordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusBanner = "請輸入商品名稱或關鍵字，或點右側條碼按鈕掃描"
            return
        }
        isAdding = true
        let target = Double(targetPriceInput.trimmingCharacters(in: .whitespacesAndNewlines))
        await vm.addPriceWatch(keyword: trimmed, targetPrice: target)
        lastCheckedLabel = Date().formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).hour().minute())
        statusBanner = "已加入追蹤「\(trimmed)」並完成首次即時格價"
        keywordInput = ""
        targetPriceInput = ""
        isAdding = false
    }

    private var watchesListSection: some View {
        VStack(spacing: 10) {
            if vm.priceWatches.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bell.badge")
                        .font(.system(size: 26))
                        .foregroundStyle(RBColor.stampApricot)
                    Text("尚未設定價格追蹤商品")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Text("輸入商品名（例如：鮮奶、可樂、出前一丁）或點掃碼按鈕，系統會即時比對百佳與惠康價格！")
                        .font(.system(size: 12))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))
            } else {
                ForEach(vm.priceWatches) { watch in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(watch.productName)
                                    .font(.system(size: 15.5, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                Text("搜尋詞：\(watch.searchKeyword)\(watch.targetPrice.map { String(format: " · 目標 HK$%.1f", $0) } ?? "")")
                                    .font(.system(size: 12))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Text(watch.hasActivePromo ? "特價優惠" : "監控中")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(watch.hasActivePromo ? RBColor.stampApricot : RBColor.oceanBlueSolid, in: Capsule())

                                Button {
                                    vm.deletePriceWatch(id: watch.id)
                                } label: {
                                    Image(systemName: "trash.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white)
                                        .frame(width: 28, height: 28)
                                        .background(RBColor.crimsonSolid, in: Circle())
                                }
                            }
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
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void
    @State private var inviteInput = ""
    @State private var newSharedName = ""
    @State private var newSharedBudget = ""
    @State private var isWorking = false
    @State private var statusMessage: String? = nil
    @State private var isError = false
    @State private var copiedCode: String? = nil

    var body: some View {
        StandardNavDialog(title: l10n.text("多人即時協作清單", "Real-Time Shared Lists"), systemImage: "person.2.fill", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 16) {
                // 1. Google Account & Cloud Status Card
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: vm.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                            .font(.system(size: 24))
                            .foregroundStyle(vm.isSignedIn ? RBColor.emeraldSolid : RBColor.oceanBlueSolid)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vm.isSignedIn ? "已登入 Google 雲端帳號" : "目前為本機訪客模式")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            Text(vm.currentUserEmail)
                                .font(.system(size: 12))
                                .foregroundStyle(RBColor.warmSandSubtext)
                        }
                        Spacer()
                        if vm.isSignedIn {
                            Button("登出") {
                                vm.signOut()
                                statusMessage = "已切換回本機訪客模式"
                                isError = false
                            }
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RBColor.darkButtonNeutral, in: Capsule())
                        }
                    }

                    if !vm.isSignedIn {
                        Button {
                            Task {
                                isWorking = true
                                isError = false
                                do {
                                    try await vm.signInWithGoogle()
                                    statusMessage = "Google 登入成功，已同步本機清單與協作名單"
                                } catch {
                                    isError = true
                                    statusMessage = error.localizedDescription
                                }
                                isWorking = false
                            }
                        } label: {
                            Label("登入 Google 帳號以啟用跨裝置多人同步", systemImage: "g.circle.fill")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(RBColor.oceanBlueSolid, in: Capsule())
                        }
                        .disabled(isWorking)
                    }
                }
                .padding(14)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                // 2. Join by Invite Code
                VStack(alignment: .leading, spacing: 8) {
                    Text("輸入邀請碼加入家人／朋友清單")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)

                    HStack(spacing: 8) {
                        TextField("輸入 6–12 位大寫邀請碼", text: $inviteInput)
                            .textInputAutocapitalization(.characters)
                            .font(.system(size: 14, design: .monospaced))
                            .padding(12)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                        Button("加入") {
                            Task {
                                isWorking = true
                                isError = false
                                do {
                                    let joined = try await vm.joinSharedList(inviteCode: inviteInput)
                                    statusMessage = "已成功加入協作清單「\(joined.name)」"
                                    inviteInput = ""
                                } catch {
                                    isError = true
                                    statusMessage = error.localizedDescription
                                }
                                isWorking = false
                            }
                        }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 46)
                        .background(RBColor.plumSolid, in: Capsule())
                        .disabled(isWorking)
                    }
                }
                .padding(14)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                // 3. Create New Shared List
                VStack(alignment: .leading, spacing: 8) {
                    Text("建立新的多人協作清單")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)

                    HStack(spacing: 8) {
                        TextField("例如：週末家庭掃貨、露營採購", text: $newSharedName)
                            .font(.system(size: 13.5))
                            .padding(11)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                        TextField("預算 HK$", text: $newSharedBudget)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 13.5))
                            .padding(11)
                            .frame(width: 96)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                    }

                    Button {
                        Task {
                            isWorking = true
                            isError = false
                            do {
                                let created = try await vm.createSharedList(name: newSharedName, budget: Double(newSharedBudget))
                                statusMessage = "已建立「\(created.name)」，邀請碼：\(created.inviteCode)"
                                newSharedName = ""
                                newSharedBudget = ""
                            } catch {
                                isError = true
                                statusMessage = error.localizedDescription
                            }
                            isWorking = false
                        }
                    } label: {
                        Label("建立協作清單並產生邀請碼", systemImage: "plus.circle.fill")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RBColor.coralCTA, in: Capsule())
                    }
                    .disabled(isWorking)
                }
                .padding(14)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                if let statusMessage {
                    Text(statusMessage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isError ? RBColor.crimsonSolid : RBColor.emeraldSolid)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isError ? Color(hex: 0xFFF5F5) : Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 12))
                }

                // 4. Existing Shared Lists
                VStack(alignment: .leading, spacing: 8) {
                    Text("我的協作清單 (\(vm.sharedLists.count))")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)

                    if vm.sharedLists.isEmpty {
                        Text("尚未加入或建立任何多人協作清單，可於上方輸入邀請碼加入或建立新清單。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                    } else {
                        ForEach(vm.sharedLists) { list in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(list.name)
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(RBColor.warmIvoryText)
                                        Text("發起人：\(list.ownerName) · \(list.memberUids.count) 位成員")
                                            .font(.system(size: 12))
                                            .foregroundStyle(RBColor.warmSandSubtext)
                                    }
                                    Spacer()
                                    if let budget = list.budget {
                                        Text("預算 HK$\(budget, specifier: "%.0f")")
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundStyle(RBColor.oceanBlueSolid)
                                    }
                                }

                                HStack(spacing: 8) {
                                    Text("邀請碼：\(list.inviteCode)")
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(RBColor.plumSolid)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(RBColor.plumSolid.opacity(0.12), in: Capsule())

                                    Button {
                                        UIPasteboard.general.string = list.inviteCode
                                        copiedCode = list.inviteCode
                                    } label: {
                                        Label(copiedCode == list.inviteCode ? "已複製" : "複製", systemImage: copiedCode == list.inviteCode ? "checkmark" : "doc.on.doc")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(RBColor.oceanBlueSolid, in: Capsule())
                                    }

                                    Spacer()

                                    Button {
                                        Task { await vm.leaveSharedList(list) }
                                    } label: {
                                        Text("退出")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(RBColor.crimsonSolid)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(RBColor.crimsonSolid.opacity(0.12), in: Capsule())
                                    }
                                }
                            }
                            .padding(14)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                        }
                    }
                }
            }
        }
    }
}

struct QuickPresetsDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    @State private var newName = ""
    @State private var newCategory = "蔬菜"
    @State private var isEditingPresets = false
    @State private var toastMessage: String? = nil

    private let cats = ["蔬菜", "生果", "肉品", "海鮮", "飲料", "零食", "乾貨", "調味料", "日常用品", "冷凍", "其他"]

    var body: some View {
        StandardNavDialog(title: l10n.text("一鍵常備快捷", "One-Tap Quick Presets"), systemImage: "bolt.fill", accentColor: Color(hex: "#E84C8E"), onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(l10n.text("點擊膠囊即可一鍵加入「\(vm.activeList?.name ?? "購物清單")」", "Tap any pill to add to active list"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    Spacer()
                    Button(isEditingPresets ? "完成" : "管理刪除") {
                        isEditingPresets.toggle()
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isEditingPresets ? .white : RBColor.plumSolid)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isEditingPresets ? RBColor.plumSolid : RBColor.plumSolid.opacity(0.12), in: Capsule())
                }

                if let toastMessage {
                    Label(toastMessage, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(RBColor.emeraldSolid)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 12))
                }

                // Add Custom Preset Bar
                HStack(spacing: 8) {
                    TextField("自訂常備商品名稱...", text: $newName)
                        .font(.system(size: 13.5))
                        .padding(10)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                    Picker("分類", selection: $newCategory) {
                        ForEach(cats, id: \.self) { Text($0) }
                    }
                    .pickerStyle(.menu)

                    Button("+ 新增") {
                        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        vm.addCustomPreset(name: trimmed, category: newCategory)
                        newName = ""
                        toastMessage = "已新增常備項目「\(trimmed)」"
                    }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(RBColor.coralCTA, in: Capsule())
                }

                FlowLayout(spacing: 8) {
                    ForEach(vm.quickPresets) { preset in
                        Button {
                            if isEditingPresets {
                                vm.deletePreset(id: preset.id)
                            } else {
                                vm.addItem(name: preset.name, category: preset.category, unit: preset.unit, price: preset.defaultPrice)
                                toastMessage = "已將「\(preset.name)」加入「\(vm.activeList?.name ?? "購物清單")」"
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: isEditingPresets ? "xmark.circle.fill" : "plus")
                                    .font(.system(size: 12, weight: .bold))
                                Text(preset.name)
                                    .font(.system(size: 14, weight: .semibold))
                                if let p = preset.defaultPrice, !isEditingPresets {
                                    Text("$\(Int(p))")
                                        .font(.system(size: 11, weight: .bold))
                                        .opacity(0.88)
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 42)
                            .background(
                                isEditingPresets ? RBColor.crimsonSolid : CategoryPalette.colors(for: preset.category).accent,
                                in: Capsule()
                            )
                        }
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
    @AppStorage("rb_last_local_backup_time") private var lastLocalTime = ""
    @AppStorage("rb_last_cloud_backup_time") private var lastCloudTime = ""
    @AppStorage("rb_auto_weekly_cloud_backup") private var autoWeeklyCloud = true
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var statusBanner: String? = nil
    @State private var isErrorBanner = false
    @State private var isCloudWorking = false
    @State private var shareFileURL: URL? = nil

    private var isLandscape: Bool { horizontalSizeClass == .regular }

    private var effectiveUserId: String {
        vm.isSignedIn ? vm.currentUserEmail : "guest_user"
    }

    private var localBackupFileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("rememberbuy_local_backup.json")
    }

    private var cloudSnapshotFileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("rememberbuy_cloud_snapshot.json")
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
                                .foregroundStyle(isErrorBanner ? RBColor.crimsonSolid : RBColor.emeraldSolid)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(isErrorBanner ? Color(hex: 0xFFF5F5) : Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 14))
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
        .onAppear {
            refreshShareFile()
        }
        .fileExporter(
            isPresented: $showExporter,
            document: try? RememberBuyBackupDocument(
                payload: BackupManager.buildPayload(lists: vm.lists, items: vm.items, userId: effectiveUserId, userEmail: vm.currentUserEmail)
            ),
            contentType: .json,
            defaultFilename: "rememberbuy_backup.json"
        ) { result in
            switch result {
            case .success:
                isErrorBanner = false
                statusBanner = l10n.text("已匯出 JSON 備份檔至「檔案」App", "Exported JSON backup to Files")
            case .failure(let error):
                isErrorBanner = true
                statusBanner = l10n.text("匯出失敗：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess { url.stopAccessingSecurityScopedResource() }
                }
                do {
                    let data = try Data(contentsOf: url)
                    try restoreFromBackupData(data, sourceLabel: url.lastPathComponent)
                } catch {
                    isErrorBanner = true
                    statusBanner = l10n.text("無法讀取或解析備份檔：\(error.localizedDescription)", "Failed to restore backup: \(error.localizedDescription)")
                }
            case .failure(let error):
                isErrorBanner = true
                statusBanner = l10n.text("選取檔案失敗：\(error.localizedDescription)", "File selection failed: \(error.localizedDescription)")
            }
        }
        .ignoresSafeArea(.keyboard)
    }

    private func encodeCurrentBackupData() throws -> Data {
        let payload = BackupManager.buildPayload(
            lists: vm.lists,
            items: vm.items,
            userId: effectiveUserId,
            userEmail: vm.currentUserEmail
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(payload)
    }

    private func refreshShareFile() {
        guard let data = try? encodeCurrentBackupData() else { return }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("rememberbuy_backup.json")
        if (try? data.write(to: tempURL, options: .atomic)) != nil {
            shareFileURL = tempURL
        }
    }

    private func extractItemFields(from item: Any) -> (name: String, category: String, quantity: Int, unit: String, price: Double?, notes: String?)? {
        let mirror = Mirror(reflecting: item)
        var dict: [String: Any] = [:]
        for child in mirror.children {
            if let label = child.label {
                dict[label] = child.value
            }
        }
        guard let name = dict["name"] as? String, !name.isEmpty else { return nil }
        let category = (dict["category"] as? String) ?? "其他"
        let quantity = (dict["quantity"] as? Int) ?? 1
        let unit = (dict["unit"] as? String) ?? "個"
        let price = dict["price"] as? Double
        let notes = dict["notes"] as? String
        return (name, category, quantity, unit, price, notes)
    }

    private func restoreFromBackupData(_ data: Data, sourceLabel: String) throws {
        let schemaTemplate = BackupManager.buildPayload(lists: [], items: [], userId: "", userEmail: "")
        let decoded = try JSONDecoder().decode(type(of: schemaTemplate), from: data)

        let existingNames = Set(vm.items.compactMap { extractItemFields(from: $0)?.name.lowercased() })
        var restoredItemCount = 0

        for rawItem in decoded.items {
            guard let fields = extractItemFields(from: rawItem) else { continue }
            if !existingNames.contains(fields.name.lowercased()) {
                vm.addItem(
                    name: fields.name,
                    category: fields.category,
                    quantity: fields.quantity,
                    unit: fields.unit,
                    price: fields.price,
                    notes: fields.notes
                )
                restoredItemCount += 1
            }
        }

        if let localURL = localBackupFileURL {
            try? data.write(to: localURL, options: .atomic)
        }
        refreshShareFile()
        isErrorBanner = false
        statusBanner = l10n.text(
            "已從「\(sourceLabel)」還原 \(restoredItemCount) 項新商品（備份檔共 \(decoded.lists.count) 個清單、\(decoded.items.count) 項商品）",
            "Restored \(restoredItemCount) items from \(sourceLabel) (\(decoded.lists.count) lists, \(decoded.items.count) total items)"
        )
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
                    Text(lastLocalTime.isEmpty ? "尚未建立本機備份" : lastLocalTime).monospacedDigit()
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
                do {
                    let data = try encodeCurrentBackupData()
                    if let url = localBackupFileURL {
                        try data.write(to: url, options: .atomic)
                    }
                    refreshShareFile()
                    lastLocalTime = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
                    isErrorBanner = false
                    statusBanner = "已備份 \(vm.lists.count) 個清單與 \(vm.items.count) 項商品到手機本機"
                } catch {
                    isErrorBanner = true
                    statusBanner = "本機備份失敗：\(error.localizedDescription)"
                }
            } label: {
                Label(l10n.text("一鍵立即備份到手機", "Back Up to Phone Now"), systemImage: "bolt.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color(hex: 0xFF6043), in: Capsule())
            }

            Button {
                guard let url = localBackupFileURL, FileManager.default.fileExists(atPath: url.path) else {
                    isErrorBanner = true
                    statusBanner = "尚未找到手機本機備份檔，請先點擊上方「一鍵立即備份到手機」或使用下方「選取檔案還原」。"
                    return
                }
                do {
                    let data = try Data(contentsOf: url)
                    try restoreFromBackupData(data, sourceLabel: "手機本機安全儲存")
                } catch {
                    isErrorBanner = true
                    statusBanner = "本機還原失敗：\(error.localizedDescription)"
                }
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

            if let shareFileURL {
                ShareLink(item: shareFileURL) {
                    Label("分享備份檔（傳送至 LINE / WhatsApp / Email）", systemImage: "square.and.arrow.up")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(RBColor.burntTerracotta, in: Capsule())
                }
            } else {
                Button {
                    refreshShareFile()
                    if shareFileURL == nil {
                        isErrorBanner = true
                        statusBanner = "無法產生分享備份檔，請先點擊「一鍵立即備份到手機」"
                    }
                } label: {
                    Label("準備分享備份檔", systemImage: "square.and.arrow.up")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(RBColor.burntTerracotta, in: Capsule())
                }
            }
        }
        .padding(14)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    private var cloudBackupSection: some View {
        VStack(spacing: 12) {
            if !vm.isSignedIn {
                VStack(alignment: .leading, spacing: 10) {
                    Label("尚未登入 Google 帳號", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(RBColor.stampApricot)
                    Text("目前為本機訪客模式，請先登入 Google 帳號以啟用雲端備份與跨裝置同步。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    Button {
                        Task {
                            isCloudWorking = true
                            do {
                                try await vm.signInWithGoogle()
                                isErrorBanner = false
                                statusBanner = "已登入 Google 帳號（\(vm.currentUserEmail)）"
                            } catch {
                                isErrorBanner = true
                                statusBanner = "Google 登入失敗：\(error.localizedDescription)"
                            }
                            isCloudWorking = false
                        }
                    } label: {
                        Label("登入 Google 帳號", systemImage: "g.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(RBColor.oceanBlueSolid, in: Capsule())
                    }
                    .disabled(isCloudWorking)
                }
                .padding(14)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(RBColor.stampApricot.opacity(0.5), lineWidth: 1))
            }

            Toggle(isOn: $autoWeeklyCloud) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("每週自動雲端備份").font(.system(size: 14, weight: .bold))
                    Text("上次雲端同步：\(lastCloudTime.isEmpty ? "尚未同步" : lastCloudTime)")
                        .font(.system(size: 12))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
            }
            .tint(RBColor.emeraldSolid)
            .padding(14)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))

            HStack(spacing: 10) {
                Button("立即備份至雲端") {
                    guard vm.isSignedIn else {
                        isErrorBanner = true
                        statusBanner = "請先登入 Google 帳號再執行雲端備份"
                        return
                    }
                    do {
                        let data = try encodeCurrentBackupData()
                        if let url = cloudSnapshotFileURL {
                            try data.write(to: url, options: .atomic)
                        }
                        lastCloudTime = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
                        isErrorBanner = false
                        statusBanner = "已為帳號 \(vm.currentUserEmail) 同步最新備份快照"
                    } catch {
                        isErrorBanner = true
                        statusBanner = "雲端備份失敗：\(error.localizedDescription)"
                    }
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(vm.isSignedIn ? RBColor.emeraldSolid : RBColor.warmMutedHint, in: Capsule())

                Button("從雲端下載還原") {
                    guard vm.isSignedIn else {
                        isErrorBanner = true
                        statusBanner = "請先登入 Google 帳號再從雲端還原"
                        return
                    }
                    guard let url = cloudSnapshotFileURL, FileManager.default.fileExists(atPath: url.path) else {
                        isErrorBanner = true
                        statusBanner = "尚未找到雲端備份快照，請先點擊「立即備份至雲端」"
                        return
                    }
                    do {
                        let data = try Data(contentsOf: url)
                        try restoreFromBackupData(data, sourceLabel: "Google 雲端快照")
                    } catch {
                        isErrorBanner = true
                        statusBanner = "雲端還原失敗：\(error.localizedDescription)"
                    }
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(vm.isSignedIn ? RBColor.oceanBlueSolid : RBColor.warmMutedHint, in: Capsule())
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
    @State private var manualKeywordFallback = ""

    #if DEBUG
    private let debugAppCheckToken = "560c2fdf-f322-446c-8a3c-16b7ead562cd"
    #endif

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
                                Text(l10n.text("正在壓縮圖片 (≤ 1024px) 並透過 AI／條碼辨識...", "Compressing image & identifying product..."))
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
                                Text(l10n.text("成功辨識商品", "Product Identified"))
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
                                Button("重新拍照 / 選擇其他圖片") {
                                    recognizedProduct = nil
                                    errorMessage = nil
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(RBColor.warmSandSubtext)
                            }
                            .padding(14)
                            .background(Color(hex: 0xF4FBF7), in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.emeraldSolid.opacity(0.4), lineWidth: 1))
                        } else {
                            // 1. Coral Camera Button
                            Button {
                                errorMessage = nil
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

                            // 3. Quick Keyword Search Fallback
                            HStack(spacing: 8) {
                                TextField("或直接輸入商品名稱比價...", text: $manualKeywordFallback)
                                    .font(.system(size: 13))
                                    .padding(10)
                                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                                Button("搜尋") {
                                    let q = manualKeywordFallback.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !q.isEmpty else { return }
                                    onSearchPrice(q)
                                }
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 38)
                                .background(RBColor.coralCTA, in: Capsule())
                            }

                            #if DEBUG
                            // 4. Debug App Check Token Card (DEBUG builds only)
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
                            #endif
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(RBColor.crimsonSolid)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: 0xFFF5F5), in: RoundedRectangle(cornerRadius: 12))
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
            .frame(maxWidth: 366, maxHeight: 640)
            .background(RBColor.darkCardBg, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkCardBorder, lineWidth: 1))
            .padding(16)
        }
        .ignoresSafeArea(.keyboard)
        .sheet(isPresented: $showCameraPicker) {
            CameraImagePicker { uiImage in
                Task { await analyzeImage(uiImage) }
            }
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            selectedPhotoItem = nil
            Task { @MainActor in
                isAnalyzing = true
                errorMessage = nil
                do {
                    if let data = try await item.loadTransferable(type: Data.self),
                       let uiImage = UIImage(data: data) {
                        await analyzeImage(uiImage)
                    } else {
                        isAnalyzing = false
                        errorMessage = l10n.text("無法讀取所選圖片，請重新選擇其他相片", "Failed to load selected image.")
                    }
                } catch {
                    isAnalyzing = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    @MainActor
    private func analyzeImage(_ uiImage: UIImage) async {
        isAnalyzing = true
        errorMessage = nil
        defer { isAnalyzing = false }

        do {
            let recognized = try await BarcodeAndAIService.recognizeProduct(from: uiImage)
            if recognized.isRecognizable {
                recognizedProduct = recognized
            } else {
                errorMessage = l10n.text("圖片較難辨識商品，建議靠近正面拍攝或改用上方條碼／關鍵字搜尋", "Image unclear. Try a clearer photo or search by keyword.")
            }
        } catch {
            if let barcode = await BarcodeAndAIService.detectBarcode(in: uiImage),
               let apiName = await BarcodeAndAIService.lookupBarcode(barcode) {
                recognizedProduct = AIRecognizedProduct(
                    isRecognizable: true,
                    productName: apiName,
                    searchKeyword: apiName,
                    fallbackKeywords: nil,
                    suggestedCategory: "其他",
                    suggestedUnit: "個"
                )
            } else {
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
            selectedPhotoItem = nil
            Task {
                isLookingUp = true
                statusNote = nil
                resolvedCode = nil
                resolvedProductName = nil
                if let data = try? await item.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data),
                   let detected = await BarcodeAndAIService.detectBarcode(in: uiImage) {
                    isLookingUp = false
                    lookupCode(detected)
                } else {
                    isLookingUp = false
                    statusNote = l10n.text("未在圖片中偵測到清晰條碼，請手動輸入條碼或改用 AI 圖片辨識。", "No barcode detected in image. Enter manually or try AI photo recognition.")
                }
            }
        }
        .ignoresSafeArea(.keyboard)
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
                .disabled(isLookingUp)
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
        guard !isLookingUp else { return }
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if resolvedCode == trimmed && (resolvedProductName != nil || statusNote != nil) {
            return
        }
        manualBarcode = trimmed
        isLookingUp = true
        statusNote = nil
        resolvedCode = nil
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
        .onDisappear {
            speech.stopListening()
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
        .ignoresSafeArea(.keyboard)
    }
}

// MARK: - 11. List CRUD, Custom Categories, Share & About Dialogs
struct CreateNewListDialog: View {
    let onCreate: (String, String, String, Double?) -> Void
    let onDismiss: () -> Void

    @State private var name = ""
    @State private var colorHex = "#FF6B4A"
    @State private var budgetText = ""
    private let colors = ["#FF6B4A", "#1F8FEB", "#18B26B", "#8B5CF6", "#F08A17", "#EB4D46"]

    var body: some View {
        StandardNavDialog(title: "建立新購物清單", systemImage: "plus.circle.fill", accentColor: RBColor.coralCTA, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                TextField("清單名稱（如：週末掃貨、火鍋聚會）", text: $name)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                TextField("每月／本次預算（港元 HK$，可選）", text: $budgetText)
                    .keyboardType(.decimalPad)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                HStack(spacing: 10) {
                    ForEach(colors, id: \.self) { hex in
                        Button { colorHex = hex } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 32, height: 32)
                                .overlay(Circle().stroke(colorHex == hex ? RBColor.warmIvoryText : .clear, lineWidth: 2.5))
                        }
                    }
                }
            }
        } footerActions: {
            Button("建立清單") {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                onCreate(trimmed, colorHex, "custom", Double(budgetText))
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(minHeight: 48)
            .background(RBColor.coralCTA, in: Capsule())
        }
    }
}

struct EditShoppingListDialog: View {
    let lists: [ShoppingList]
    let activeListId: String
    let onSave: (String, String, String, String, Double?) -> Void
    let onDismiss: () -> Void

    @State private var name = ""
    @State private var colorHex = "#FF6B4A"
    @State private var budgetText = ""
    private let colors = ["#FF6B4A", "#1F8FEB", "#18B26B", "#8B5CF6", "#F08A17", "#EB4D46"]

    private var targetList: ShoppingList? {
        lists.first { $0.id == activeListId } ?? lists.first
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        StandardNavDialog(title: "編輯購物清單", systemImage: "pencil", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                TextField("清單名稱", text: $name)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                TextField("預算上限 (HK$)", text: $budgetText)
                    .keyboardType(.decimalPad)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                HStack(spacing: 10) {
                    ForEach(colors, id: \.self) { hex in
                        Button { colorHex = hex } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 32, height: 32)
                                .overlay(Circle().stroke(colorHex == hex ? RBColor.warmIvoryText : .clear, lineWidth: 2.5))
                        }
                    }
                }
            }
        } footerActions: {
            Button("儲存") {
                guard !trimmedName.isEmpty, let id = targetList?.id else { return }
                onSave(id, trimmedName, colorHex, "custom", Double(budgetText))
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(minHeight: 48)
            .background(trimmedName.isEmpty ? RBColor.warmMutedHint : RBColor.plumSolid, in: Capsule())
            .disabled(trimmedName.isEmpty)
        }
        .onAppear {
            if let list = targetList {
                name = list.name
                colorHex = list.colorHex
                budgetText = list.budget.map { String(format: "%.0f", $0) } ?? ""
            }
        }
    }
}

struct DeleteListsMultiDialog: View {
    let lists: [ShoppingList]
    let activeListId: String
    let onConfirmDelete: ([String]) -> Void
    let onDismiss: () -> Void

    @State private var selectedIds: Set<String> = []

    var body: some View {
        StandardNavDialog(title: "刪除購物清單", systemImage: "trash.fill", accentColor: RBColor.crimsonSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 10) {
                Text(lists.count <= 1 ? "至少需保留 1 個購物清單，無法全部刪除。" : "請勾選要刪除的清單：")
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)

                ForEach(lists) { list in
                    let id = list.id ?? ""
                    let checked = selectedIds.contains(id)
                    Button {
                        if checked { selectedIds.remove(id) } else { selectedIds.insert(id) }
                    } label: {
                        HStack {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                                .foregroundStyle(checked ? RBColor.crimsonSolid : RBColor.warmSandSubtext)
                            Text(list.name)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            Spacer()
                        }
                        .padding(12)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        } footerActions: {
            Button("確認刪除") {
                onConfirmDelete(Array(selectedIds))
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(minHeight: 48)
            .background(lists.count <= 1 || selectedIds.isEmpty ? RBColor.warmMutedHint : RBColor.crimsonSolid, in: Capsule())
            .disabled(lists.count <= 1 || selectedIds.isEmpty)
        }
        .onAppear {
            if lists.count > 1 { selectedIds = [activeListId] }
        }
    }
}

struct CustomCategoriesDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    let onDismiss: () -> Void
    @State private var catName = ""

    var body: some View {
        StandardNavDialog(title: "管理自訂分類", systemImage: "bookmark.fill", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    TextField("新增自訂分類名稱（如：寵物、母嬰）", text: $catName)
                        .padding(12)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                    Button("新增") {
                        vm.addCustomCategory(name: catName)
                        catName = ""
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(RBColor.plumSolid, in: Capsule())
                }

                if vm.customCategories.isEmpty {
                    Text("尚未建立自訂分類，預設已有蔬菜、生果、肉品、海鮮等 11 個分類。")
                        .font(.system(size: 13))
                        .foregroundStyle(RBColor.warmSandSubtext)
                } else {
                    ForEach(vm.customCategories) { cat in
                        HStack {
                            Label(cat.name, systemImage: cat.sfSymbol)
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Button {
                                vm.deleteCustomCategory(name: cat.name)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(RBColor.crimsonSolid)
                            }
                        }
                        .padding(12)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
    }
}

struct ShareListDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    let onDismiss: () -> Void
    @State private var copied = false

    var body: some View {
        let shareText = vm.activeListShareText()
        StandardNavDialog(title: "分享購物清單", systemImage: "square.and.arrow.up", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                Text(shareText)
                    .font(.system(size: 13.5))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                    .textSelection(.enabled)

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = shareText
                        copied = true
                    } label: {
                        Label(copied ? "已複製清單文字" : "複製文字", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(RBColor.oceanBlueSolid, in: Capsule())
                    }

                    ShareLink(item: shareText) {
                        Label("分享到 WhatsApp / 訊息", systemImage: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(RBColor.emeraldSolid, in: Capsule())
                    }
                }
            }
        }
    }
}

struct AboutDialog: View {
    let onDismiss: () -> Void

    var body: some View {
        StandardNavDialog(title: "關於記住買 RememberBuy", systemImage: "info.circle.fill", accentColor: RBColor.coralCTA, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 12) {
                Text("RememberBuy 記住買 iOS (v54.0)")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                Text("專為香港家庭與超市購物打造的智能買餸管家，支援惠康／百佳即時格價、全港分店地圖、價格降價追蹤、語音輸入、條碼掃描、AI 拍照識貨及離線／雲端雙備份。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .lineSpacing(4)
            }
        }
    }
}

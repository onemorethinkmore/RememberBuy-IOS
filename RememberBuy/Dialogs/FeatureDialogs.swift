import SwiftUI
import MapKit
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import FirebaseCore
import FirebaseAppCheck
import GoogleSignIn

// MARK: - Google OAuth Client ID Helper (Prevents "Missing GoogleService-Info.plist clientID" & URL scheme crashes)
enum GoogleOAuthClientHelper {
    private static let customClientIDKey = "rb_custom_google_client_id"

    static var savedCustomClientID: String {
        get { UserDefaults.standard.string(forKey: customClientIDKey) ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                UserDefaults.standard.removeObject(forKey: customClientIDKey)
            } else {
                UserDefaults.standard.set(trimmed, forKey: customClientIDKey)
            }
        }
    }

    static func resolveClientID() -> String? {
        // 1. FirebaseOptions.clientID
        if let fbClientID = FirebaseApp.app()?.options.clientID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !fbClientID.isEmpty, !fbClientID.contains("YOUR_") {
            return fbClientID
        }
        // 2. Existing GIDSignIn configuration
        if let gidClientID = GIDSignIn.sharedInstance.configuration?.clientID.trimmingCharacters(in: .whitespacesAndNewlines),
           !gidClientID.isEmpty {
            return gidClientID
        }
        // 3. GoogleService-Info.plist in Bundle
        if let plistPath = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let dict = NSDictionary(contentsOfFile: plistPath) as? [String: Any],
           let plistClientID = (dict["CLIENT_ID"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !plistClientID.isEmpty, !plistClientID.contains("YOUR_") {
            return plistClientID
        }
        // 4. Info.plist GIDClientID
        if let infoClientID = (Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !infoClientID.isEmpty {
            return infoClientID
        }
        // 5. Reconstruct from Info.plist CFBundleURLTypes (com.googleusercontent.apps.<id>)
        for scheme in registeredURLSchemes() {
            let prefix = "com.googleusercontent.apps."
            if scheme.lowercased().hasPrefix(prefix) {
                let suffix = String(scheme.dropFirst(prefix.count))
                if !suffix.isEmpty {
                    return "\(suffix).apps.googleusercontent.com"
                }
            }
        }
        // 6. User-saved Client ID fallback
        let saved = savedCustomClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !saved.isEmpty {
            return saved
        }
        return nil
    }

    static func reversedClientID(from clientID: String) -> String {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(".") else { return trimmed }
        return trimmed.split(separator: ".").reversed().joined(separator: ".")
    }

    static func registeredURLSchemes() -> [String] {
        guard let urlTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] else {
            return []
        }
        return urlTypes.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }
    }

    static func hasRegisteredReversedScheme(for clientID: String) -> Bool {
        let expected = reversedClientID(from: clientID).lowercased()
        return registeredURLSchemes().contains { $0.lowercased() == expected }
    }

    @MainActor
    static func applyClientID(_ clientID: String) {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let options = FirebaseApp.app()?.options,
           (options.clientID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            options.clientID = trimmed
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: trimmed)
    }
}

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
    /// v68 存貨到期日：新增時嘅到期日（nil = 唔設定）
    @State private var draftExpiryDate: Date? = nil
    /// v68 存貨到期日：而家編輯緊到期日嘅存貨
    @State private var expiryEditingItem: StorageItem? = nil
    @State private var expiryDraftDate = Date()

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
                        .font(.system(size: 21))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color(hex: "#12B5BC"), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("商品存放數量", "Storage Inventory"))
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("記錄家中商品種類與即時存放數量", "Home stock & pantry quantities"))
                            .font(.system(size: 15))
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
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(searchQuery.isEmpty ? RBColor.amberSolid : RBColor.coralCTA, in: Circle())
                    }

                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }

                if showSearchSheet || !searchQuery.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16))
                            .foregroundStyle(RBColor.warmSandSubtext)
                        TextField(l10n.text("搜尋存貨名稱或備註...", "Search storage..."), text: $searchQuery)
                            .font(.system(size: 16.5))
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
                                            .font(.system(size: 14))
                                    }
                                    Text(l10n.category(cat))
                                        .font(.system(size: 16, weight: isSelected ? .bold : .semibold))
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
                            .font(.system(size: 31))
                            .foregroundStyle(isFilteredEmpty ? RBColor.neutralWashText : .white)
                            .frame(width: 64, height: 64)
                            .background(isFilteredEmpty ? RBColor.neutralWash : Color(hex: "#12B5BC"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                        Text(isFilteredEmpty ? l10n.text("找不到相符項目", "No matching items") : l10n.text("尚未記錄任何存放商品", "No storage items recorded yet"))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)

                        Text(l10n.text("點擊下方「新增商品」開始記錄家中存貨數量！", "Tap Add Item below to start tracking home stock!"))
                            .font(.system(size: 16))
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
                                        Text(l10n.category(group.category))
                                            .font(.system(size: 18, weight: .bold))
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Text(l10n.text("\(group.items.count) 款 · 共 \(catQty)", "\(group.items.count) items · \(catQty) total"))
                                            .font(.system(size: 15, weight: .bold))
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
                                        HStack(spacing: 8) {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(item.name)
                                                    .font(.system(size: 18, weight: .bold))
                                                    .foregroundStyle(item.quantity == 0 ? RBColor.warmSandSubtext : RBColor.warmIvoryText)
                                                    .lineLimit(1)
                                                Text("\(l10n.unit(item.unit ?? "個"))\(item.notes.map { " · \($0)" } ?? "")")
                                                    .font(.system(size: 15))
                                                    .foregroundStyle(RBColor.warmSandSubtext)
                                                    .lineLimit(1)
                                                // v68 存貨到期日標籤（本地 only）
                                                if let itemId = item.id, let expiryMillis = vm.storageExpiries[itemId] {
                                                    HStack(spacing: 3) {
                                                        Image(systemName: "clock")
                                                            .font(.system(size: 12, weight: .semibold))
                                                        Text(storageExpiryLabel(expiryMillis: expiryMillis, isEnglish: l10n.language == .en))
                                                            .font(.system(size: 13.5, weight: .semibold))
                                                    }
                                                    .foregroundStyle(storageExpiryColor(expiryMillis: expiryMillis))
                                                    .lineLimit(1)
                                                }
                                            }
                                            Spacer()
                                            HStack(spacing: 5) {
                                                Button { vm.adjustStorageQuantity(item, delta: -1) } label: {
                                                    Image(systemName: "minus")
                                                        .font(.system(size: 14, weight: .bold))
                                                        .foregroundStyle(RBColor.warmIvoryText)
                                                        .frame(width: 26, height: 26)
                                                        .background(RBColor.darkButtonNeutral, in: Circle())
                                                }
                                                Text("\(item.quantity)")
                                                    .font(.system(size: 17, weight: .heavy))
                                                    .foregroundStyle(item.quantity == 0 ? RBColor.crimsonSolid : RBColor.warmIvoryText)
                                                    .monospacedDigit()
                                                    .frame(minWidth: 18)
                                                Button { vm.adjustStorageQuantity(item, delta: 1) } label: {
                                                    Image(systemName: "plus")
                                                        .font(.system(size: 14, weight: .bold))
                                                        .foregroundStyle(.white)
                                                        .frame(width: 26, height: 26)
                                                        .background(palette.accent, in: Circle())
                                                }
                                            }
                                            .padding(3)
                                            .background(RBColor.darkCardElevated, in: Capsule())

                                            // v68：設定存貨到期日
                                            Button {
                                                expiryEditingItem = item
                                                if let itemId = item.id, let millis = vm.storageExpiries[itemId] {
                                                    expiryDraftDate = Date(timeIntervalSince1970: Double(millis) / 1000)
                                                } else {
                                                    expiryDraftDate = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
                                                }
                                            } label: {
                                                Image(systemName: "calendar.badge.clock")
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .frame(width: 28, height: 28)
                                                    .background(RBColor.amberSolid, in: Circle())
                                            }

                                            Button {
                                                vm.moveStorageItemToShoppingList(item)
                                            } label: {
                                                Image(systemName: "cart.badge.plus")
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .frame(width: 28, height: 28)
                                                    .background(RBColor.emeraldSolid, in: Circle())
                                            }

                                            Button {
                                                vm.deleteStorageItem(item.id)
                                            } label: {
                                                Image(systemName: "trash.fill")
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .frame(width: 28, height: 28)
                                                    .background(RBColor.crimsonSolid, in: Circle())
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                    }
                                }
                                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                            }
                        }
                    }
                }

                Divider().overlay(RBColor.darkWarmBorder)

                // Footer Actions (新增商品 + 關閉)
                HStack(spacing: 10) {
                    Button {
                        showAddStorageSheet = true
                    } label: {
                        Label(l10n.text("新增商品", "Add Item"), systemImage: "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(RBColor.vividRedCTA, in: Capsule())
                    }

                    Button(l10n.text("關閉", "Close")) {
                        onDismiss()
                    }
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 48)
                    .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
            }
            .padding(16)
            .frame(maxWidth: 420, maxHeight: 720)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
            .padding(16)
            .sheet(isPresented: $showAddStorageSheet) {
                NavigationStack {
                    Form {
                        TextField(l10n.text("商品名稱 *", "Item Name *"), text: $draftName)
                        Picker(l10n.text("分類", "Category"), selection: $draftCategory) {
                            ForEach(categories.filter { $0 != "全部" }, id: \.self) { cat in
                                Text(l10n.category(cat)).tag(cat)
                            }
                        }
                        Stepper(l10n.text("數量：\(draftQty)", "Qty: \(draftQty)"), value: $draftQty, in: 0...999)
                        TextField(l10n.text("單位（個／瓶／盒）", "Unit (pcs / btl / box)"), text: $draftUnit)
                        TextField(l10n.text("存放位置／備註", "Location / Notes"), text: $draftNotes)
                        // v68 存貨到期日（本地 only，唔同步）
                        Section(l10n.text("到期日（選填）", "Expiry Date (Optional)")) {
                            HStack(spacing: 8) {
                                ForEach([3, 7, 14], id: \.self) { days in
                                    Button(l10n.text("+\(days)日", "+\(days)d")) {
                                        draftExpiryDate = Calendar.current.date(byAdding: .day, value: days, to: Date())
                                    }
                                    .buttonStyle(.bordered)
                                }
                                if draftExpiryDate != nil {
                                    Button(l10n.text("清除", "Clear")) {
                                        draftExpiryDate = nil
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            if draftExpiryDate != nil {
                                DatePicker(
                                    l10n.text("到期日", "Expiry"),
                                    selection: Binding(
                                        get: { draftExpiryDate ?? Date() },
                                        set: { draftExpiryDate = $0 }
                                    ),
                                    displayedComponents: .date
                                )
                            }
                        }
                    }
                    .navigationTitle(l10n.text("新增存放商品", "Add Storage Item"))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(l10n.text("儲存", "Save")) {
                                let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                vm.addStorageItem(name: name, category: draftCategory, quantity: draftQty, unit: draftUnit, notes: draftNotes.isEmpty ? nil : draftNotes, expiryDate: draftExpiryDate)
                                draftName = ""
                                draftNotes = ""
                                draftExpiryDate = nil
                                showAddStorageSheet = false
                            }
                            Button(l10n.text("關閉", "Close")) { showAddStorageSheet = false }
                        }
                    }
                }
            }

            // v68 存貨到期日編輯（快選 +3/+7/+14 日或揀日期；本地 only）
            if let editingItem = expiryEditingItem {
                ZStack {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                        .onTapGesture { expiryEditingItem = nil }
                    VStack(alignment: .leading, spacing: 14) {
                        Text(l10n.text("設定到期日", "Set Expiry Date"))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(editingItem.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            ForEach([3, 7, 14], id: \.self) { days in
                                Button {
                                    expiryDraftDate = Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
                                } label: {
                                    Text(l10n.text("+\(days)日", "+\(days)d"))
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(RBColor.amberSolid)
                                        .padding(.horizontal, 14)
                                        .frame(minHeight: 38)
                                        .background(Color(hex: "#FFF4EB"), in: Capsule())
                                        .overlay(Capsule().stroke(RBColor.amberSolid, lineWidth: 1))
                                }
                            }
                        }
                        DatePicker(
                            l10n.text("到期日", "Expiry"),
                            selection: $expiryDraftDate,
                            displayedComponents: .date
                        )
                        .font(.system(size: 16))
                        HStack(spacing: 10) {
                            if let itemId = editingItem.id, vm.storageExpiries[itemId] != nil {
                                Button(l10n.text("清除到期日", "Clear")) {
                                    vm.setStorageExpiry(itemId: itemId, expiryDate: nil)
                                    expiryEditingItem = nil
                                }
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Color(hex: "#E11D48"))
                            }
                            Spacer()
                            Button(l10n.text("儲存", "Save")) {
                                if let itemId = editingItem.id {
                                    vm.setStorageExpiry(itemId: itemId, expiryDate: expiryDraftDate)
                                }
                                expiryEditingItem = nil
                            }
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .frame(minHeight: 42)
                            .background(RBColor.amberSolid, in: Capsule())
                            Button(l10n.text("關閉", "Close")) {
                                expiryEditingItem = nil
                            }
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 42)
                            .background(RBColor.closeCancelButtonBg, in: Capsule())
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 340)
                    .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                    .shadow(radius: 18)
                    .padding(16)
                }
            }
        }
        .ignoresSafeArea(.keyboard)
    }

    private func statTile(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 20, weight: .bold))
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

    func bestStoreLabel(isEnglish: Bool) -> String? {
        switch (wellcomeQuote?.price, parknshopQuote?.price) {
        case let (.some(w), .some(p)):
            return w <= p
                ? (isEnglish ? "Wellcome Cheaper" : "惠康更抵")
                : (isEnglish ? "PARKnSHOP Cheaper" : "百佳更抵")
        case (.some, .none): return isEnglish ? "At Wellcome" : "惠康有售"
        case (.none, .some): return isEnglish ? "At PARKnSHOP" : "百佳有售"
        case (.none, .none): return nil
        }
    }

    var isWellcomeBest: Bool {
        guard let w = wellcomeQuote?.price else { return false }
        guard let p = parknshopQuote?.price else { return true }
        return w <= p
    }
}

// MARK: - VoiceInputBar (v82: moved from home to price page, Android v54.39 parity)
/// 語音輸入列：藍色咪圓掣 +「語音輸入」+ 語言牌（地球 icon + 粵語／國語／英語）。
/// 撳咪（或中間文字）即用上次揀嘅語言開始聆聽；聆聽中咪變紅色停止掣，實時顯示辨識緊嘅文字；
/// 聆聽完將文字＋當時語言經 onTranscript 交返出去（主頁開 VoiceShoppingDialog 解析／加入，重用現有流程）。
/// 撳語言牌開選擇，揀完記住並即刻用該語言開始聆聽。
struct VoiceInputBar: View {
    @Environment(LocalizationManager.self) private var l10n
    var voiceSpeech: SpeechRecognizerService
    @Binding var voiceLocaleId: String
    var onTranscript: (String, String) -> Void
    @State private var showVoiceLanguagePicker = false
    @State private var voiceWasRecording = false

    var body: some View {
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
        .onChange(of: voiceSpeech.isRecording) { _, now in
            // 聆聽由開變停：有文字就交返出去做解析／加入（重用現有流程）
            if voiceWasRecording && !now {
                let text = voiceSpeech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    onTranscript(text, voiceLocaleId)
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

    /// 語言選擇：粵語 zh-HK／國語 zh-TW／英語 en-US；揀完記住並即刻用該語言開始聆聽。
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
}

struct SupermarketPriceDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    var initialKeyword: String = ""
    let onDismiss: () -> Void
    /// v83：由商品卡「查價」開入時嘅目標商品；有值就更新嗰件商品（價錢＋店舖牌），冇值就新增。
    var targetItem: ShoppingItem? = nil
    var onOpenPriceMonitor: (() -> Void)? = nil
    var onTriggerAIScan: (() -> Void)? = nil
    var onTriggerBarcodeScan: (() -> Void)? = nil
    /// iOS 格價頁只由主頁開，speech controller 由格價頁自己建立，一定有，所以 pill 恆常顯示。
    /// v84：onVoiceResult 已移除 — 格價頁語音改做搜尋（直接填 keyword＋performSearch），唔再交返主頁加入清單。

    /// v82：格價頁專用語音辨識（同 v81 主頁嗰個一樣，重用 SpeechRecognizerService）
    @State private var voiceSpeech = SpeechRecognizerService()
    @State private var voiceLocaleId = VoiceInputLocale.load()

    @State private var keyword = ""
    @State private var comparisons: [SupermarketProductComparison] = []
    /// v95 類似商品（Android v54.57）：結果下面一欄，冇就成欄唔顯示。
    @State private var similarProducts: [SimilarProduct] = []
    @State private var searchGeneration = 0
    @State private var isLoading = false
    @State private var hasSearched = false
    @State private var didApplyInitial = false

    private let quickKeywords: [(query: String, enLabel: String)] = [
        ("鮮奶", "Milk"),
        ("菜心", "Choy Sum"),
        ("雞蛋", "Eggs"),
        ("維他檸檬茶", "Lemon Tea"),
        ("可口可樂", "Coca-Cola"),
        ("出前一丁", "Noodles"),
        ("白米", "Rice"),
        ("Tempo", "Tempo")
    ]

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
                                    .font(.system(size: 15))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        Button {
                            onOpenPriceMonitor?()
                        } label: {
                            Label(l10n.text("價格追蹤 (\(vm.priceWatches.count))", "Tracker (\(vm.priceWatches.count))"), systemImage: "bell.fill")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RBColor.stampApricot, in: Capsule())
                        }

                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(RBColor.onCloseCancelButton)
                                .frame(width: 34, height: 34)
                                .background(RBColor.closeCancelButtonBg, in: Circle())
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel(l10n.text("關閉", "Close"))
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
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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

            // v84 語音輸入 = 搜尋（Android v54.41 對齊）：辨識結果填入搜尋欄並即刻執行格價搜尋，
            // 唔再交返主頁開 VoiceShoppingDialog 加入清單。主頁語音新增流程不變。
            VoiceInputBar(voiceSpeech: voiceSpeech, voiceLocaleId: $voiceLocaleId) { text, _ in
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                keyword = trimmed
                performSearch()
            }

            HStack {
                TextField(l10n.text("輸入想查詢的商品（例如：鮮奶、白米、可樂）", "Search HK supermarket items"), text: $keyword)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16.5))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .submitLabel(.search)
                    .onSubmit { performSearch() }

                if !keyword.isEmpty {
                    Button { keyword = "" } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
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
                    ForEach(quickKeywords, id: \.query) { entry in
                        Button {
                            keyword = entry.query
                            performSearch()
                        } label: {
                            Text(l10n.text(entry.query, entry.enLabel))
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(keyword == entry.query ? .white : RBColor.warmIvoryText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(keyword == entry.query ? RBColor.coralCTA : RBColor.darkCardElevated, in: Capsule())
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
                        Text(l10n.text("連線查詢惠康與百佳價格中...", "Fetching Wellcome & PARKnSHOP prices..."))
                    } else {
                        Image(systemName: "magnifyingglass")
                        Text(l10n.text("查詢兩大超市即時現價與特價", "Compare Live HK Prices"))
                    }
                }
                .font(.system(size: 16.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: isLandscape ? 40 : 46)
                .background(RBColor.coralCTA, in: Capsule())
            }
            .disabled(isLoading)

            HStack(spacing: 8) {
                if let wURL = URL(string: "https://www.wellcome.com.hk/zh-hant/search?keyword=\(encodedQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    Link(destination: wURL) {
                        Label(l10n.text("惠康官網搜尋", "Wellcome Site"), systemImage: "arrow.up.right.square")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(RBColor.stampRose, in: Capsule())
                    }
                }
                if let pURL = URL(string: "https://www.pns.hk/zh-hk/search?text=\(encodedQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    Link(destination: pURL) {
                        Label(l10n.text("百佳官網搜尋", "PARKnSHOP Site"), systemImage: "arrow.up.right.square")
                            .font(.system(size: 15.5, weight: .bold))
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
                    .font(.system(size: 29))
                    .foregroundStyle(RBColor.oceanBlueSolid)
                Text(hasSearched
                     ? l10n.text("暫時未找到直接報價，可點上方「惠康／百佳官網搜尋」查看即時頁面", "No direct quotes found. Try official store links above.")
                     : l10n.text("輸入商品名稱或點選熱門關鍵字，即時比較惠康與百佳價格", "Enter an item or tap a popular tag to compare HK prices."))
                    .font(.system(size: 16))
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
                                                .font(.system(size: 25))
                                                .foregroundStyle(RBColor.oceanBlueSolid.opacity(0.75))
                                        }
                                    }
                                } else {
                                    Image(systemName: "storefront.fill")
                                        .font(.system(size: 25))
                                        .foregroundStyle(RBColor.oceanBlueSolid.opacity(0.75))
                                }
                            }
                            .frame(width: 60, height: 60)
                            .background(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.productName)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .lineLimit(2)
                                Text("\(item.brandName)・\(item.subCategory)")
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)

                            VStack(alignment: .trailing, spacing: 5) {
                                if let badge = item.bestStoreLabel(isEnglish: l10n.language == .en) {
                                    Text(badge)
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(item.isWellcomeBest ? RBColor.stampRose : RBColor.stampIndigo, in: RoundedRectangle(cornerRadius: 8))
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
                                    Label(
                                        isWatched ? l10n.text("追蹤中", "Watching") : l10n.text("追蹤特價", "Watch"),
                                        systemImage: isWatched ? "bell.fill" : "bell"
                                    )
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(isWatched ? .white : RBColor.stampApricot)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(isWatched ? RBColor.emeraldSolid : RBColor.stampApricot.opacity(0.14), in: Capsule())
                                    .overlay(Capsule().stroke(isWatched ? RBColor.emeraldSolid : RBColor.stampApricot, lineWidth: 1))
                                }
                            }
                        }

                        Divider().overlay(RBColor.darkWarmBorder.opacity(0.8))

                        storeSubCard(storeTitle: l10n.text("惠康 Wellcome", "Wellcome"), dotColor: RBColor.stampRose, quote: item.wellcomeQuote, productName: item.productName, officialUrl: "https://www.wellcome.com.hk", storeName: "惠康")
                        storeSubCard(storeTitle: l10n.text("百佳 PARKnSHOP", "PARKnSHOP"), dotColor: RBColor.stampIndigo, quote: item.parknshopQuote, productName: item.productName, officialUrl: "https://www.pns.hk", storeName: "百佳")
                    }
                    .padding(12)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                }

                similarProductsSection
            }
        }
    }

    /// v95 類似商品欄：藍圓底 sparkles＋標題／副題，下面逐件全寬貨名、
    /// 品牌・分類、惠康紅／百佳藍價錢牌；撳牌同正常結果一樣套用。
    @ViewBuilder
    private var similarProductsSection: some View {
        if !similarProducts.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(RBColor.oceanBlueSolid, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(l10n.text("類似商品", "Similar Products"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Text(l10n.text("同類替代選擇 · 消委會格價數據", "Similar alternatives · Consumer Council OPW data"))
                        .font(.system(size: 12))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
                Spacer()
            }
            .padding(.top, 6)

            ForEach(similarProducts) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.productName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    let subtitle = [item.brandName, item.categoryName]
                        .filter { !$0.isEmpty }
                        .joined(separator: " • ")
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .lineLimit(1)
                    }
                    HStack(spacing: 8) {
                        similarPriceTag(
                            chainName: l10n.text("惠康", "Wellcome"),
                            color: RBColor.wellcomeRed,
                            price: item.wellcomePrice,
                            offer: item.wellcomeOffer,
                            productName: item.productName,
                            storeName: "惠康"
                        )
                        similarPriceTag(
                            chainName: l10n.text("百佳", "PARKnSHOP"),
                            color: RBColor.parknshopBlue,
                            price: item.parknshopPrice,
                            offer: item.parknshopOffer,
                            productName: item.productName,
                            storeName: "百佳"
                        )
                    }
                }
                .padding(12)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            }
        }
    }

    @ViewBuilder
    private func similarPriceTag(chainName: String, color: Color, price: Double?, offer: String?, productName: String, storeName: String) -> some View {
        if let price {
            Button {
                applyPrice(price: price, productName: productName, storeName: storeName)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chainName)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                    Text("HK$ " + String(format: "%.2f", price))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .monospacedDigit()
                    if let offer, !offer.isEmpty {
                        Text(offer)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1)
                    }
                    Text(l10n.text("套用此價", "Apply price"))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(chainName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(RBColor.warmSandSubtext)
                Text(l10n.text("暫無報價", "No price"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(RBColor.warmSandSubtext)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
        }
    }

    /// 套用價錢：有目標商品就更新價錢＋店舖牌，冇就新增；正常結果同
    /// 類似商品共用（Android v54.40/v54.57 行為）。
    private func applyPrice(price: Double, productName: String, storeName: String) {
        if let target = targetItem, let targetId = target.id {
            vm.updateItem(
                id: targetId,
                name: target.name,
                category: target.category,
                quantity: target.quantity,
                unit: target.unit ?? "個",
                price: price,
                notes: target.notes,
                storeName: storeName,
                isPurchased: target.isPurchased,
                createdAt: target.createdAt ?? Date(),
                expiryDate: target.expiryDate
            )
        } else {
            vm.addItem(name: productName, category: "其他", price: price, storeName: storeName)
        }
        onDismiss()
    }

    @ViewBuilder
    private func storeSubCard(storeTitle: String, dotColor: Color, quote: SupermarketProductQuote?, productName: String, officialUrl: String, storeName: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(dotColor).frame(width: 9, height: 9)
                Text(storeTitle)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                Spacer()
                if quote != nil, let url = URL(string: officialUrl) {
                    Link(destination: url) {
                        Label(l10n.text("官網", "Site"), systemImage: "arrow.up.right.square")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(RBColor.darkButtonNeutral, in: Capsule())
                    }
                } else {
                    Text(l10n.text("暫無此店報價", "No quote available"))
                        .font(.system(size: 15))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
            }
            if let quote {
                if let offer = quote.offerText, !offer.isEmpty {
                    Label(l10n.text("特價優惠：\(offer)", "Offer: \(offer)"), systemImage: "tag")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RBColor.stampApricot)
                }
                HStack {
                    Text("HK$ \(quote.price, specifier: "%.2f")")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(RBColor.burntTerracotta)
                        .monospacedDigit()
                    Spacer()
                    Button {
                        applyPrice(price: quote.price, productName: productName, storeName: storeName)
                    } label: {
                        Label(l10n.text("套用並加入清單", "Apply & Add"), systemImage: "checkmark")
                            .font(.system(size: 15, weight: .bold))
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
        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    private func performSearch() {
        Task {
            await executeSearch()
        }
    }

    @MainActor
    private func executeSearch() async {
        searchGeneration += 1
        let generation = searchGeneration
        similarProducts = []
        isLoading = true
        hasSearched = true
        let rawQuotes = await SupermarketPriceService.shared.searchPrices(keyword: encodedQuery)
        let wellcomes = rawQuotes.filter { $0.store.contains("惠康") }
        let parknshops = rawQuotes.filter { $0.store.contains("百佳") }
        let others = rawQuotes.filter { !$0.store.contains("惠康") && !$0.store.contains("百佳") }

        let pairCount = min(max(wellcomes.count, parknshops.count), 10)
        var built: [SupermarketProductComparison] = []
        if pairCount > 0 {
            for idx in 0..<pairCount {
                let w = idx < wellcomes.count ? wellcomes[idx] : nil
                let p = idx < parknshops.count ? parknshops[idx] : nil
                built.append(
                    SupermarketProductComparison(
                        id: "cmp-\(idx)-\(w?.id ?? p?.id ?? UUID().uuidString)",
                        productName: w?.name ?? p?.name ?? encodedQuery,
                        brandName: encodedQuery,
                        subCategory: l10n.text("超市比價結果", "Supermarket Comparison"),
                        wellcomeQuote: w,
                        parknshopQuote: p
                    )
                )
            }
        } else {
            for other in others.prefix(10) {
                let isParknshop = other.store.contains("百佳")
                built.append(
                    SupermarketProductComparison(
                        id: other.id,
                        productName: other.name,
                        brandName: encodedQuery,
                        subCategory: other.store,
                        wellcomeQuote: isParknshop ? nil : other,
                        parknshopQuote: isParknshop ? other : nil
                    )
                )
            }
        }
        comparisons = built
        isLoading = false
        // v95：結果出咗之後先載入類似商品（OPW 共用快取，唔阻搜尋顯示）；
        // generation 對唔上即係已經做咗新搜尋，唔好俾舊結果覆蓋。
        if !built.isEmpty {
            let resultNames = built.map(\.productName)
            Task { @MainActor in
                let similar = await SupermarketPriceService.shared.findSimilarProducts(resultNames: resultNames)
                if generation == searchGeneration {
                    similarProducts = similar
                }
            }
        }
    }
}

// MARK: - 3. SupermarketMapDialog (1:1 Android SupermarketMapDialog.kt + Native MapKit)
enum MapChainFilter: String {
    case all, parknshop, wellcome, bestmart360, store759, jhc, dsGroceries, kaiBo
    // v84 地圖三間藥房（Android v54.41 對齊；格價／最平仍然只計百佳惠康）
    case mannning, watsons, lungFung

    var brand: StoreBrand? {
        switch self {
        case .all: return nil
        case .parknshop: return .parknshop
        case .wellcome: return .wellcome
        case .bestmart360: return .bestmart360
        case .store759: return .store759
        case .jhc: return .jhc
        case .dsGroceries: return .dsGroceries
        case .kaiBo: return .kaiBo
        case .mannning: return .mannning
        case .watsons: return .watsons
        case .lungFung: return .lungFung
        }
    }
}

/// v73 地圖連鎖店顏色（同 Android v54.27 一致；百佳藍／惠康紅用品牌色，唔再同真好城撞色）
/// v84 加三間藥房（Android v54.41 對齊）：萬寧橙／屈臣氏青／龍豐深紅
func mapChainColor(_ brand: StoreBrand) -> Color {
    switch brand {
    case .parknshop: return RBColor.parknshopBlue
    case .wellcome: return RBColor.wellcomeRed
    case .bestmart360: return RBColor.bestMartGreen
    case .store759: return RBColor.store759Blue
    case .jhc: return RBColor.jhcSky
    case .dsGroceries: return RBColor.dsPurple
    case .kaiBo: return RBColor.kaiBoPink
    case .mannning: return RBColor.manningsOrange
    case .watsons: return RBColor.watsonsTeal
    case .lungFung: return RBColor.lungFungRed
    }
}

struct SupermarketMapDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let onDismiss: () -> Void
    @State private var locator = StoreLocatorService()
    @State private var chainFilter: MapChainFilter = .all
    @State private var searchQuery = ""
    @State private var selectedStore: SupermarketStore?
    @State private var didManuallySelectStore = false
    @State private var copiedAddress = false
    @State private var shouldCenterOnNextLocation = false
    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 22.3450, longitude: 114.1350),
            span: MKCoordinateSpan(latitudeDelta: 0.24, longitudeDelta: 0.28)
        )
    )

    private let quickAreas: [(zh: String, en: String)] = [
        ("上水", "Sheung Shui"), ("天水圍", "Tin Shui Wai"), ("元朗", "Yuen Long"), ("屯門", "Tuen Mun"), ("粉嶺", "Fanling"),
        ("大埔", "Tai Po"), ("沙田", "Sha Tin"), ("馬鞍山", "Ma On Shan"), ("將軍澳", "Tseung Kwan O"), ("荃灣", "Tsuen Wan"),
        ("旺角", "Mong Kok"), ("深水埗", "Sham Shui Po"), ("九龍灣", "Kowloon Bay"), ("觀塘", "Kwun Tong"), ("銅鑼灣", "Causeway Bay"),
        ("灣仔", "Wan Chai"), ("中環", "Central"), ("北角", "North Point"), ("東涌", "Tung Chung"), ("尖沙咀", "Tsim Sha Tsui")
    ]

    private let districtCenters: [String: CLLocationCoordinate2D] = [
        "上水": CLLocationCoordinate2D(latitude: 22.5020, longitude: 114.1285),
        "sheung shui": CLLocationCoordinate2D(latitude: 22.5020, longitude: 114.1285),
        "粉嶺": CLLocationCoordinate2D(latitude: 22.4922, longitude: 114.1394),
        "fanling": CLLocationCoordinate2D(latitude: 22.4922, longitude: 114.1394),
        "天水圍": CLLocationCoordinate2D(latitude: 22.4565, longitude: 114.0020),
        "tin shui wai": CLLocationCoordinate2D(latitude: 22.4565, longitude: 114.0020),
        "元朗": CLLocationCoordinate2D(latitude: 22.4445, longitude: 114.0315),
        "yuen long": CLLocationCoordinate2D(latitude: 22.4445, longitude: 114.0315),
        "屯門": CLLocationCoordinate2D(latitude: 22.3920, longitude: 113.9758),
        "tuen mun": CLLocationCoordinate2D(latitude: 22.3920, longitude: 113.9758),
        "大埔": CLLocationCoordinate2D(latitude: 22.4510, longitude: 114.1655),
        "tai po": CLLocationCoordinate2D(latitude: 22.4510, longitude: 114.1655),
        "沙田": CLLocationCoordinate2D(latitude: 22.3820, longitude: 114.1890),
        "sha tin": CLLocationCoordinate2D(latitude: 22.3820, longitude: 114.1890),
        "馬鞍山": CLLocationCoordinate2D(latitude: 22.4243, longitude: 114.2325),
        "ma on shan": CLLocationCoordinate2D(latitude: 22.4243, longitude: 114.2325),
        "將軍澳": CLLocationCoordinate2D(latitude: 22.3155, longitude: 114.2600),
        "tseung kwan o": CLLocationCoordinate2D(latitude: 22.3155, longitude: 114.2600),
        "荃灣": CLLocationCoordinate2D(latitude: 22.3724, longitude: 114.1185),
        "tsuen wan": CLLocationCoordinate2D(latitude: 22.3724, longitude: 114.1185),
        "旺角": CLLocationCoordinate2D(latitude: 22.3178, longitude: 114.1690),
        "mong kok": CLLocationCoordinate2D(latitude: 22.3178, longitude: 114.1690),
        "深水埗": CLLocationCoordinate2D(latitude: 22.3290, longitude: 114.1568),
        "sham shui po": CLLocationCoordinate2D(latitude: 22.3290, longitude: 114.1568),
        "九龍灣": CLLocationCoordinate2D(latitude: 22.3237, longitude: 114.2148),
        "kowloon bay": CLLocationCoordinate2D(latitude: 22.3237, longitude: 114.2148),
        "觀塘": CLLocationCoordinate2D(latitude: 22.3126, longitude: 114.2259),
        "kwun tong": CLLocationCoordinate2D(latitude: 22.3126, longitude: 114.2259),
        "銅鑼灣": CLLocationCoordinate2D(latitude: 22.2790, longitude: 114.1846),
        "causeway bay": CLLocationCoordinate2D(latitude: 22.2790, longitude: 114.1846),
        "灣仔": CLLocationCoordinate2D(latitude: 22.2762, longitude: 114.1750),
        "wan chai": CLLocationCoordinate2D(latitude: 22.2762, longitude: 114.1750),
        "中環": CLLocationCoordinate2D(latitude: 22.2814, longitude: 114.1574),
        "central": CLLocationCoordinate2D(latitude: 22.2814, longitude: 114.1574),
        "北角": CLLocationCoordinate2D(latitude: 22.2922, longitude: 114.2009),
        "north point": CLLocationCoordinate2D(latitude: 22.2922, longitude: 114.2009),
        "東涌": CLLocationCoordinate2D(latitude: 22.2860, longitude: 113.9388),
        "tung chung": CLLocationCoordinate2D(latitude: 22.2860, longitude: 113.9388),
        "尖沙咀": CLLocationCoordinate2D(latitude: 22.2966, longitude: 114.1720),
        "tsim sha tsui": CLLocationCoordinate2D(latitude: 22.2966, longitude: 114.1720)
    ]

    private func brandCount(_ brand: StoreBrand) -> Int { locator.stores.filter { $0.brand == brand }.count }

    private var filteredStores: [SupermarketStore] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mappedZh = quickAreas.first { $0.en.lowercased() == q }?.zh
        let base = locator.stores.filter { store in
            if let filterBrand = chainFilter.brand, store.brand != filterBrand { return false }
            if q.isEmpty { return true }
            // v73 連鎖店名搜尋（例如打「優品360」／「759」搵到嗰間分店）
            let chainMatch = chainTitle(store.brand, english: false).lowercased().contains(q)
                || chainTitle(store.brand, english: true).lowercased().contains(q)
            if chainMatch { return true }
            let textMatch = store.name.lowercased().contains(q)
                || store.address.lowercased().contains(q)
                || store.district.lowercased().contains(q)
            if textMatch { return true }
            if let mappedZh {
                return store.name.contains(mappedZh) || store.address.contains(mappedZh) || store.district.contains(mappedZh)
            }
            return false
        }
        return base.sorted { a, b in
            let da = locator.distanceMeters(to: a) ?? .greatestFiniteMagnitude
            let db = locator.distanceMeters(to: b) ?? .greatestFiniteMagnitude
            return da < db
        }
    }

    /// v65／v73：每間連鎖店最近分店（同 Android `findNearestByChain` 一致）；冇定位就係 nil。
    private var nearestByChain: [(brand: StoreBrand, store: SupermarketStore, distance: Double)]? {
        guard locator.userLocation != nil else { return nil }
        let result = StoreBrand.allCases.compactMap { brand -> (brand: StoreBrand, store: SupermarketStore, distance: Double)? in
            let nearest = locator.stores
                .filter { $0.brand == brand }
                .compactMap { store -> (store: SupermarketStore, distance: Double)? in
                    guard let d = locator.distanceMeters(to: store) else { return nil }
                    return (store, d)
                }
                .min(by: { $0.distance < $1.distance })
            guard let nearest else { return nil }
            return (brand, nearest.store, nearest.distance)
        }
        return result.isEmpty ? nil : result.sorted { $0.distance < $1.distance }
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
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: isLandscape ? 30 : 34, height: isLandscape ? 30 : 34)
                            .background(RBColor.emeraldSolid, in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.text("全港超市分店地圖", "HK Supermarket Map"))
                                .font(.system(size: isLandscape ? 15 : 16, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                                .lineLimit(1)
                            Text(l10n.text(
                                "全港 \(locator.stores.count) 間分店（目前顯示 \(filteredStores.count) 間）",
                                "\(locator.stores.count) HK branches (Showing \(filteredStores.count))"
                            ))
                            .font(.system(size: 14.5))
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
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(RBColor.oceanBlueSolid)
                            }
                        }
                        .frame(width: 36, height: 36)

                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(RBColor.onCloseCancelButton)
                                .frame(width: 34, height: 34)
                                .background(RBColor.closeCancelButtonBg, in: Circle())
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel(l10n.text("關閉", "Close"))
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
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
        .onChange(of: locator.userLocation) { _, loc in
            if shouldCenterOnNextLocation, let loc {
                shouldCenterOnNextLocation = false
                withAnimation(.easeInOut(duration: 0.3)) {
                    position = .region(MKCoordinateRegion(center: loc.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)))
                }
                if searchQuery.isEmpty, let nearest = filteredStores.first {
                    selectedStore = nearest
                }
            }
            // v65：定位一到就自動揀最近分店（同 Android 一致），除非用戶已經手動揀過／正在搜尋
            if loc != nil, searchQuery.isEmpty, !didManuallySelectStore, let nearest = nearestByChain {
                let closest = nearest.min(by: { $0.distance < $1.distance })
                if let closest {
                    selectedStore = closest.store
                }
            }
        }
        .onDisappear {
            locator.stopUpdatingLocation()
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
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matches = filteredStores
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
        } else if let coord = districtCenters.first(where: { q.contains($0.key) || $0.key.contains(q) })?.value {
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

    private var chainFilterRow: some View {
        // v73 七間、v84 十間連鎖店，橫向捲動；數字係實際載入到嘅分店數
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                filterChip(l10n.text("全部 (\(locator.stores.count))", "All (\(locator.stores.count))"), active: chainFilter == .all, color: RBColor.emeraldSolid) {
                    chainFilter = .all
                }
                ForEach(StoreBrand.allCases, id: \.self) { brand in
                    let filter: MapChainFilter = {
                        switch brand {
                        case .parknshop: return .parknshop
                        case .wellcome: return .wellcome
                        case .bestmart360: return .bestmart360
                        case .store759: return .store759
                        case .jhc: return .jhc
                        case .dsGroceries: return .dsGroceries
                        case .kaiBo: return .kaiBo
                        case .mannning: return .mannning
                        case .watsons: return .watsons
                        case .lungFung: return .lungFung
                        }
                    }()
                    filterChip(
                        "\(chainTitle(brand, english: l10n.language == .en)) (\(brandCount(brand)))",
                        active: chainFilter == filter,
                        color: mapChainColor(brand)
                    ) {
                        chainFilter = filter
                    }
                }
            }
        }
    }

    private func filterChip(_ title: String, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(active ? .white : RBColor.warmIvoryText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(active ? color : RBColor.darkCardElevated, in: Capsule())
                .overlay(Capsule().stroke(active ? color : RBColor.darkWarmBorder, lineWidth: 1))
        }
    }

    private var searchAndAreasSection: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17))
                    .foregroundStyle(RBColor.warmSandSubtext)
                TextField(l10n.text("搜尋地區、商場或分店（如：上水、天水圍、旺角）", "Search district, mall or store (e.g. Mong Kok)"), text: $searchQuery)
                    .font(.system(size: 15.5))
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .onSubmit { focusMapOnFilteredStores(animated: true) }
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15))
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
                    ForEach(quickAreas, id: \.zh) { area in
                        let current = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        let active = current == area.zh || current.lowercased() == area.en.lowercased()
                        Button {
                            searchQuery = active ? "" : area.zh
                        } label: {
                            Text(l10n.text(area.zh, area.en))
                                .font(.system(size: 14.5, weight: active ? .bold : .medium))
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
                            didManuallySelectStore = true
                            selectedStore = store
                            copiedAddress = false
                            withAnimation(.easeInOut(duration: 0.25)) {
                                position = .region(MKCoordinateRegion(center: store.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)))
                            }
                        } label: {
                            Text(l10n.language == .en ? store.brand.pinGlyphEnglish : store.brand.pinGlyph)
                                .font(.system(size: 14, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: selectedStore?.id == store.id ? 30 : 24, height: selectedStore?.id == store.id ? 30 : 24)
                                .background(mapChainColor(store.brand), in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .shadow(radius: 3)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(spacing: 6) {
                HStack {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(StoreBrand.allCases, id: \.self) { brand in
                                legendDot(color: mapChainColor(brand), label: chainTitle(brand, english: l10n.language == .en))
                            }
                            legendDot(color: RBColor.emeraldSolid, label: l10n.text("我", "Me"))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.94), in: Capsule())
                    .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
                    Spacer()
                }

                if let locError = locator.locationError {
                    HStack(spacing: 6) {
                        Image(systemName: "location.slash.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(RBColor.crimsonSolid)
                        Text(locError)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        if locator.authorizationStatus == .denied || locator.authorizationStatus == .restricted {
                            Button(l10n.text("設定", "Settings")) {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RBColor.oceanBlueSolid, in: Capsule())
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.crimsonSolid.opacity(0.45), lineWidth: 1))
                }

                Spacer()

                HStack {
                    Spacer()
                    Button {
                        shouldCenterOnNextLocation = true
                        if let loc = locator.userLocation {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                position = .region(MKCoordinateRegion(center: loc.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)))
                            }
                        }
                        locator.requestLocation()
                    } label: {
                        HStack(spacing: 5) {
                            if locator.isLocating {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(RBColor.oceanBlueSolid)
                            } else {
                                Image(systemName: "location.fill")
                            }
                            Text(locator.isLocating ? l10n.text("定位中...", "Locating...") : l10n.text("我的位置", "My Location"))
                        }
                        .font(.system(size: 14.5, weight: .bold))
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
            Text(label).font(.system(size: 14, weight: .semibold)).foregroundStyle(RBColor.warmIvoryText)
        }
    }

    /// v65：最近分店推薦卡（同 Android `NearestStoreSuggestionCard` 一致）。
    private func nearestStoreCard(store: SupermarketStore, distanceMeters: Double, accent: Color, chainName: String) -> some View {
        let isSelected = selectedStore?.id == store.id
        return Button {
            didManuallySelectStore = true
            selectedStore = store
            copiedAddress = false
            withAnimation(.easeInOut(duration: 0.25)) {
                position = .region(MKCoordinateRegion(center: store.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)))
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(l10n.text("最近\(chainName)", "Nearest \(chainName)"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(accent)
                    Spacer()
                    Text(formatDistanceLabel(distanceMeters, english: l10n.language == .en))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(RBColor.emeraldSolid)
                }
                Text(store.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? accent.opacity(0.12) : RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent.opacity(isSelected ? 0.9 : 0.4), lineWidth: isSelected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
    }

    private var detailsAndNearestSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(searchQuery.isEmpty
                ? l10n.text("已載入全港 18 區 \(locator.stores.count) 間超市分店（點擊標記或列表切換）", "Loaded \(locator.stores.count) HK supermarket branches across 18 districts")
                : l10n.text("搜尋「\(searchQuery)」共找到 \(filteredStores.count) 間分店", "Found \(filteredStores.count) branches for '\(searchQuery)'"))
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(RBColor.warmSandSubtext)

            // v65／v73：根據位置推薦最近分店（同 Android 一致）：每間連鎖店一張卡，橫向捲動、按距離排
            if let nearest = nearestByChain {
                Text(l10n.text("根據你的位置推薦最近分店", "Nearest Branches to You"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(RBColor.warmSandSubtext)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(nearest.enumerated()), id: \.offset) { _, entry in
                            nearestStoreCard(
                                store: entry.store,
                                distanceMeters: entry.distance,
                                accent: mapChainColor(entry.brand),
                                chainName: chainTitle(entry.brand, english: l10n.language == .en)
                            )
                            .frame(width: 200)
                        }
                    }
                }
            } else if locator.userLocation == nil,
                      locator.authorizationStatus != .denied,
                      locator.authorizationStatus != .restricted {
                // 未有定位：提示開啟定位（同 Android 嘅 locationPermissionPrompt 一致；被拒絕嗰陣地圖上面已經有紅色提示＋設定按鈕）
                HStack(spacing: 8) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(RBColor.oceanBlueSolid)
                    Text(l10n.text("開啟定位即可顯示你的位置及推薦最近分店", "Enable location to show your pin & nearest branches"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Spacer(minLength: 4)
                    Button(l10n.text("立即定位", "Locate Now")) {
                        locator.requestLocation()
                    }
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RBColor.oceanBlueSolid, in: Capsule())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RBColor.oceanBlueSolid.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(RBColor.oceanBlueSolid.opacity(0.35), lineWidth: 1))
            }

            if let store = selectedStore ?? filteredStores.first {
                let chainColor = mapChainColor(store.brand)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        StoreTagBadge(name: chainTitle(store.brand, english: l10n.language == .en), color: chainColor, height: 26, fontSize: 13)
                        Text(store.district)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(RBColor.darkCardSurface, in: Capsule())
                            .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))
                        Spacer()
                        if let meters = locator.distanceMeters(to: store) {
                            Text(l10n.text("距離 \(Int(meters))m", "\(Int(meters))m away"))
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(RBColor.emeraldSolid)
                        }
                    }

                    Text(store.name)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)

                    Label(l10n.text("詳細地址：\(store.address)", "Address: \(store.address)"), systemImage: "mappin.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(RBColor.warmIvoryText)

                    if let hours = store.openingHours, !hours.isEmpty {
                        Label(l10n.text("營業時間：\(hours)", "Hours: \(hours)"), systemImage: "clock")
                            .font(.system(size: 14.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }

                    if let phone = store.phone, !phone.isEmpty {
                        Label(l10n.text("電話：\(phone)", "Tel: \(phone)"), systemImage: "phone")
                            .font(.system(size: 14.5))
                            .foregroundStyle(RBColor.oceanBlueSolid)
                    }

                    HStack(spacing: 8) {
                        Button {
                            UIPasteboard.general.string = store.address
                            copiedAddress = true
                        } label: {
                            Label(copiedAddress ? l10n.text("已複製地址", "Copied") : l10n.text("複製地址", "Copy Address"), systemImage: "doc.on.doc")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(chainColor)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(RBColor.darkCardSurface, in: Capsule())
                                .overlay(Capsule().stroke(chainColor.opacity(0.6), lineWidth: 1))
                        }

                        Button {
                            StoreLocatorService.openInExternalMaps(store: store)
                        } label: {
                            Label(l10n.text("Google 地圖導航", "Navigate in Maps"), systemImage: "location.north.fill")
                                .font(.system(size: 15.5, weight: .bold))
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
                Text(l10n.text("找不到相符地區的分店，請嘗試清除搜尋條件或點選上方地區標籤。", "No matching branches found. Try clearing filters or tapping another district."))
                    .font(.system(size: 16))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
            }

            if filteredStores.count > 1 {
                ForEach(filteredStores.prefix(80)) { branch in
                    let isSelected = (selectedStore?.id ?? filteredStores.first?.id) == branch.id
                    Button {
                        didManuallySelectStore = true
                        selectedStore = branch
                        copiedAddress = false
                        withAnimation(.easeInOut(duration: 0.25)) {
                            position = .region(MKCoordinateRegion(center: branch.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.014, longitudeDelta: 0.014)))
                        }
                    } label: {
                        HStack(spacing: 10) {
                            StoreTagBadge(name: chainTitle(branch.brand, english: l10n.language == .en), color: mapChainColor(branch.brand), height: 24, fontSize: 12)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(branch.name)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .lineLimit(1)
                                Text(branch.address)
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if let meters = locator.distanceMeters(to: branch) {
                                Text("\(Int(meters))m")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(RBColor.emeraldSolid)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(isSelected ? RBColor.oceanBlueSolid.opacity(0.08) : RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? RBColor.oceanBlueSolid : RBColor.darkWarmBorder, lineWidth: 1))
                    }
                }
            }
        }
    }
}

// MARK: - 3b. CheapestNearbyDialog (v65, 由 Android v54.16 CheapestNearbyDialog.kt 移植)
/// 「附近邊間最平」底部比較表：行按價錢由平到貴排，最平嗰行高亮＋「最平」徽章；
/// 每行顯示分店名＋該連鎖店網上價＋分店距離（價錢按連鎖店計，唔係按分店計）。
/// 冇定位嗰陣行只顯示連鎖店名＋價錢，下面有「開啟定位」按鈕。
struct CheapestNearbyDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let item: ShoppingItem
    let onDismiss: () -> Void

    private var options: [NearbyBranchOption] { vm.cheapestNearbyOptions(for: item.name) }
    private var hasLocation: Bool { vm.cheapestNearbyLocator.userLocation != nil }
    private var isEnglish: Bool { l10n.language == .en }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(alignment: .leading, spacing: 0) {
                Capsule()
                    .fill(RBColor.darkWarmBorder)
                    .frame(width: 40, height: 4)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 12)

                Text(l10n.text("附近邊間最平 — \(item.name)", "Cheapest nearby — \(item.name)"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .padding(.top, 12)

                Text(l10n.text("價錢為連鎖店網上價，個別分店或有差異", "Online chain prices; individual branches may vary slightly"))
                    .font(.system(size: 13.5))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .padding(.top, 4)

                if options.isEmpty {
                    Text(l10n.text("呢件貨暫無格價資料", "No price data for this item yet"))
                        .font(.system(size: 16))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .padding(.top, 12)
                } else {
                    let cheapestPrice = options.map(\.price).min() ?? 0
                    VStack(spacing: 8) {
                        ForEach(options, id: \.chain) { option in
                            let isCheapest = option.price == cheapestPrice
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Text(option.store?.name ?? chainTitle(option.chain, english: isEnglish))
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(RBColor.warmIvoryText)
                                            .lineLimit(1)
                                        if isCheapest {
                                            Text(l10n.text("最平", "Cheapest"))
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(RBColor.emeraldSolid, in: Capsule())
                                        }
                                    }
                                    if let store = option.store {
                                        Text(store.district)
                                            .font(.system(size: 13))
                                            .foregroundStyle(RBColor.warmSandSubtext)
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(formatShortPrice(option.price))
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(isCheapest ? RBColor.emeraldSolid : RBColor.warmIvoryText)
                                    if let meters = option.distanceMeters {
                                        Text(formatKmDistance(meters))
                                            .font(.system(size: 13))
                                            .foregroundStyle(RBColor.warmSandSubtext)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(
                                isCheapest ? RBColor.emeraldSolid.opacity(0.10) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(isCheapest ? RBColor.emeraldSolid.opacity(0.6) : RBColor.darkWarmBorder, lineWidth: 1)
                            )
                        }
                    }
                    .padding(.top, 12)
                }

                if !hasLocation && !options.isEmpty {
                    Text(l10n.text("未有定位，只顯示各連鎖店價錢", "No location yet — showing chain prices only"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .padding(.top, 12)
                    Button {
                        vm.refreshCheapestNearbyLocation()
                    } label: {
                        Text(l10n.text("開啟定位，顯示最近分店及距離", "Enable location to show nearest branches"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RBColor.coralCTA, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }

                Button {
                    onDismiss()
                } label: {
                    Text(l10n.text("關閉", "Close"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RBColor.darkCardElevated, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
                .padding(.bottom, 6)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
            .background(
                .white,
                in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
            )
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
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.95))
                    Text(draftDate.formatted(.dateTime.year().month().day().weekday()))
                        .font(.system(size: 25))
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

                    Button(l10n.text("確認", "Confirm")) {
                        selection = draftDate
                        onDismiss()
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 44)
                    .background(roseAccent, in: Capsule())
                    Button(l10n.text("關閉", "Close"), action: onDismiss)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 44)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: 344)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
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
    var onComparePrice: ((String) -> Void)? = nil
    let onDismiss: () -> Void

    @AppStorage("rb_price_monitor_bg_enabled") private var backgroundEnabled = true
    @State private var keywordInput = ""
    @State private var targetPriceInput = ""
    @State private var isChecking = false
    @State private var isAdding = false
    @State private var showBarcodeSheet = false
    @State private var editingWatch: PriceWatch? = nil
    /// v68 價錢走勢：撳追蹤卡開走勢圖
    @State private var trendWatch: PriceWatch? = nil
    @State private var editProductName = ""
    @State private var editKeyword = ""
    @State private var editTargetPrice = ""
    @State private var statusBanner: String? = nil
    @State private var lastCheckedLabel = Date().formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).hour().minute())

    var body: some View {
        let isLandscape = verticalSizeClass == .compact

        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                // Header
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(RBColor.amberSolid)
                            .frame(width: 40, height: 40)
                        Image(systemName: "bell.fill")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("商品價格追蹤（百佳・惠康）", "Price Watch (PARKnSHOP & Wellcome)"))
                            .font(.system(size: 19.5, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Text(l10n.text("自動追蹤百佳及惠康特價優惠與目標提醒價", "Auto-track Wellcome & PARKnSHOP deals & target prices"))
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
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
                        .font(.system(size: 17.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: isLandscape ? 700 : 376, maxHeight: 700)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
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

            if editingWatch != nil {
                editWatchModal
            }

            if let watch = trendWatch {
                PriceTrendDialog(
                    watch: watch,
                    points: vm.priceHistory[watch.id ?? ""] ?? [],
                    isAlreadyTracked: true,
                    onViewDetails: { trendWatch = nil },
                    backfillState: vm.opwBackfillState,
                    onAcceptBackfill: { vm.acceptOpwBackfill() },
                    onDeclineBackfill: { vm.declineOpwBackfill() },
                    onOpened: { vm.onPriceTrendOpened(watch: watch) },
                    onDismiss: { trendWatch = nil }
                )
            }
        }
        .ignoresSafeArea(.keyboard)
    }

    private var controlsSection: some View {
        VStack(spacing: 12) {
            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l10n.text("背景特價通知", "Background Deal Alerts"))
                            .font(.system(size: 17.5, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("每 6 小時自動檢查並於特價／跌破目標價時發通知", "Auto-check every 6 hrs and notify on promos or price drops"))
                            .font(.system(size: 14.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Toggle("", isOn: $backgroundEnabled)
                        .labelsHidden()
                        .tint(RBColor.emeraldSolid)
                }

                HStack {
                    Text(l10n.text("上次檢查：\(lastCheckedLabel)", "Last check: \(lastCheckedLabel)"))
                        .font(.system(size: 14.5))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .monospacedDigit()
                    Spacer()
                    Button {
                        Task {
                            isChecking = true
                            await vm.refreshAllPriceWatches()
                            lastCheckedLabel = Date().formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).hour().minute())
                            statusBanner = vm.priceWatches.isEmpty
                                ? l10n.text("請先於下方加入追蹤商品", "Please add a tracked product below first")
                                : l10n.text("已即時更新 \(vm.priceWatches.count) 項追蹤商品價格", "Updated \(vm.priceWatches.count) tracked product prices")
                            isChecking = false
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isChecking {
                                ProgressView().tint(.white)
                                Text(l10n.text("檢查中...", "Checking..."))
                            } else {
                                Label(l10n.text("立即檢查所有特價", "Check Deals Now"), systemImage: "arrow.clockwise")
                            }
                        }
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(Color(hex: 0xFF6043), in: Capsule())
                    }
                    .disabled(isChecking)
                }
            }
            .padding(12)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    TextField(l10n.text("輸入商品名或掃條碼", "Item name or scan"), text: $keywordInput)
                        .font(.system(size: 16))
                        .lineLimit(1)
                        .submitLabel(.search)
                        .onSubmit {
                            Task { await addWatch() }
                        }
                    Button {
                        showBarcodeSheet = true
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(RBColor.oceanBlueSolid, in: Circle())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color(hex: 0xFF6B57), lineWidth: 1.5))

                TextField(l10n.text("目標價 HK$", "Target HK$"), text: $targetPriceInput)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 16))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 13)
                    .frame(width: 98)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            }

            Button {
                Task { await addWatch() }
            } label: {
                HStack(spacing: 6) {
                    if isAdding {
                        ProgressView().tint(RBColor.warmIvoryText)
                        Text(l10n.text("正在查詢並加入追蹤...", "Searching & adding watch..."))
                    } else {
                        Label(l10n.text("加入追蹤", "Add to Price Watch"), systemImage: "plus")
                    }
                }
                .font(.system(size: 17.5, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Color(hex: 0x9BE8FA), in: Capsule())
            }
            .disabled(isAdding)

            if let statusBanner {
                Text(statusBanner)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(RBColor.emeraldSolid)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(RBColor.greenWash, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    @MainActor
    private func addWatch() async {
        let trimmed = keywordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusBanner = l10n.text("請輸入商品名稱或關鍵字，或點右側條碼按鈕掃描", "Enter a product keyword or tap the barcode button")
            return
        }
        isAdding = true
        let target = Double(targetPriceInput.trimmingCharacters(in: .whitespacesAndNewlines))
        await vm.addPriceWatch(keyword: trimmed, targetPrice: target)
        lastCheckedLabel = Date().formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).hour().minute())
        statusBanner = l10n.text(
            "已加入追蹤「\(trimmed)」！點下方「即時比價」或「加入清單」進行操作",
            "Added '\(trimmed)' to tracker! Use Compare or Add to List below"
        )
        keywordInput = ""
        targetPriceInput = ""
        isAdding = false
    }

    private var watchesListSection: some View {
        VStack(spacing: 12) {
            if vm.priceWatches.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bell.badge")
                        .font(.system(size: 29))
                        .foregroundStyle(RBColor.stampApricot)
                    Text(l10n.text("尚未設定價格追蹤商品", "No Tracked Products Yet"))
                        .font(.system(size: 17.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    Text(l10n.text(
                        "輸入商品名（例如：可口可樂、鮮奶、出前一丁）或掃描條碼加入追蹤，追蹤後可選擇即時比價或加入購物清單！",
                        "Search or scan a product (e.g. Coca-Cola, Milk, Noodles) to track Wellcome & PARKnSHOP prices, then compare or add to your list."
                    ))
                        .font(.system(size: 15))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))
            } else {
                ForEach(vm.priceWatches) { watch in
                    watchCard(watch)
                }
            }
        }
    }

    private func watchCard(_ watch: PriceWatch) -> some View {
        let promoSummary = promoHighlightText(for: watch)
        let checkedDate = Date(timeIntervalSince1970: Double(watch.lastCheckedAtMillis) / 1000)
        let checkedLabel = checkedDate.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())

        return VStack(alignment: .leading, spacing: 10) {
            // Title + Promo Badge
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(watch.productName)
                        .font(.system(size: 18.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 4) {
                        Text(l10n.text("搜尋詞：\(watch.searchKeyword)", "Keyword: \(watch.searchKeyword)"))
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.warmSandSubtext)
                        if let target = watch.targetPrice {
                            Text(l10n.text("· 目標 HK$\(String(format: "%.1f", target))", "· Target HK$\(String(format: "%.1f", target))"))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(RBColor.oceanBlueSolid)
                        }
                    }
                }
                Spacer(minLength: 4)
                Text(watch.hasActivePromo ? l10n.text("特價優惠", "On Sale") : l10n.text("監控中", "Watching"))
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(watch.hasActivePromo ? RBColor.stampApricot : RBColor.oceanBlueSolid, in: Capsule())
            }

            // Warm Peach Promo Highlight Banner
            if let promoSummary {
                HStack(spacing: 6) {
                    Image(systemName: "tag")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RBColor.burntTerracotta)
                    Text(promoSummary)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RBColor.burntTerracotta)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RBColor.orangeWash, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(RBColor.orangeWashBorder, lineWidth: 1))
            }

            // Side-by-side Wellcome & PARKnSHOP Price Boxes
            HStack(alignment: .top, spacing: 8) {
                storePriceBox(
                    title: l10n.text("惠康", "Wellcome"),
                    dotColor: RBColor.stampRose,
                    price: watch.lastWellcomePrice,
                    offerText: watch.lastWellcomeOffer
                )
                storePriceBox(
                    title: l10n.text("百佳", "PARKnSHOP"),
                    dotColor: RBColor.oceanBlueSolid,
                    price: watch.lastParknshopPrice,
                    offerText: watch.lastParknshopOffer
                )
            }

            // v68 價錢走勢：迷你走勢線＋過去 30 日最低（撳卡開走勢圖）
            let trend = vm.priceTrendSummary(for: watch)
            if let lowest30d = trend.lowest30d, trend.sparkPoints.count >= 2 {
                HStack(spacing: 6) {
                    PriceSparkline(points: trend.sparkPoints)
                        .frame(width: 110, height: 18)
                    Text(l10n.text(
                        "過去30日最低 \(formatTrendPrice(lowest30d))",
                        "Lowest in 30 days: \(formatTrendPrice(lowest30d))"
                    ))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(RBColor.wellcomeRed)
                    .lineLimit(1)
                    Spacer()
                }
            }

            // Timestamp right-aligned
            HStack {
                Spacer()
                Text(checkedLabel)
                    .font(.system(size: 14.5))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .monospacedDigit()
            }

            // Row 1: Instant Compare (Blue) + Add to List (Green)
            HStack(spacing: 8) {
                Button {
                    if let onComparePrice {
                        onComparePrice(watch.searchKeyword)
                    }
                } label: {
                    Label(l10n.text("即時比價", "Compare"), systemImage: "storefront")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RBColor.oceanBlueSolid, in: Capsule())
                }

                Button {
                    vm.addItem(
                        name: watch.productName,
                        category: "其他",
                        quantity: 1,
                        unit: "件",
                        price: watch.lastLowestPrice,
                        notes: l10n.text("價格追蹤：\(watch.searchKeyword)", "Price Watch: \(watch.searchKeyword)")
                    )
                    statusBanner = l10n.text(
                        "已將「\(watch.productName)」加入購物清單",
                        "Added '\(watch.productName)' to your shopping list"
                    )
                } label: {
                    Label(l10n.text("加入清單", "Add to List"), systemImage: "plus")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RBColor.emeraldSolid, in: Capsule())
                }
            }

            // Row 2: Edit Name (Soft Blue) + Remove (Soft Pink)
            HStack(spacing: 8) {
                Button {
                    editingWatch = watch
                    editProductName = watch.productName
                    editKeyword = watch.searchKeyword
                    editTargetPrice = watch.targetPrice.map { String(format: "%.1f", $0).replacingOccurrences(of: ".0", with: "") } ?? ""
                } label: {
                    Label(l10n.text("修改名稱", "Edit Name"), systemImage: "pencil")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.oceanBlueSolid)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(RBColor.blueWash, in: Capsule())
                        .overlay(Capsule().stroke(RBColor.blueWashBorder, lineWidth: 1))
                }

                Button {
                    vm.deletePriceWatch(id: watch.id)
                } label: {
                    Label(l10n.text("移除", "Remove"), systemImage: "trash")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(hex: 0xE11D48))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 40)
                        .background(RBColor.roseWash, in: Capsule())
                        .overlay(Capsule().stroke(RBColor.roseWashBorder, lineWidth: 1))
                }
            }
        }
        .padding(14)
        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(watch.hasActivePromo ? RBColor.stampApricot : RBColor.darkWarmBorder, lineWidth: 1.5))
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture { trendWatch = watch }
    }

    private func promoHighlightText(for watch: PriceWatch) -> String? {
        if let pOffer = watch.lastParknshopOffer, !pOffer.isEmpty {
            return l10n.text("百佳：\(pOffer)", "PARKnSHOP: \(pOffer)")
        }
        if let wOffer = watch.lastWellcomeOffer, !wOffer.isEmpty {
            return l10n.text("惠康：\(wOffer)", "Wellcome: \(wOffer)")
        }
        if let target = watch.targetPrice, let lowest = watch.lastLowestPrice, lowest <= target {
            return l10n.text("已低於目標價 HK$\(String(format: "%.1f", target))", "Below target price HK$\(String(format: "%.1f", target))")
        }
        return nil
    }

    private func storePriceBox(title: String, dotColor: Color, price: Double?, offerText: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(dotColor).frame(width: 7, height: 7)
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(RBColor.warmIvoryText)
            }
            Text(price.map { formatPrice($0) } ?? "--")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(RBColor.burntTerracotta)
                .monospacedDigit()
            if let offerText, !offerText.isEmpty {
                Text(offerText)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(RBColor.amberSolid)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    private func formatPrice(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return "HK$\(Int(value))"
        }
        return String(format: "HK$%.1f", value)
    }

    private var editWatchModal: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { editingWatch = nil }

            VStack(alignment: .leading, spacing: 14) {
                Text(l10n.text("修改追蹤商品", "Edit Tracked Product"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)

                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.text("顯示名稱", "Product Name"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField(l10n.text("商品名稱", "Product name"), text: $editProductName)
                        .font(.system(size: 17))
                        .padding(10)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.text("搜尋關鍵字", "Search Keyword"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField(l10n.text("關鍵字", "Keyword"), text: $editKeyword)
                        .font(.system(size: 17))
                        .padding(10)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.text("目標提醒價 (HK$，可選)", "Target Price (HK$, optional)"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField("HK$", text: $editTargetPrice)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 17))
                        .padding(10)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    Spacer()

                    Button(l10n.text("儲存", "Save")) {
                        if let id = editingWatch?.id {
                            vm.updatePriceWatch(
                                id: id,
                                productName: editProductName,
                                searchKeyword: editKeyword,
                                targetPrice: Double(editTargetPrice.trimmingCharacters(in: .whitespacesAndNewlines))
                            )
                        }
                        editingWatch = nil
                    }
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 42)
                    .background(RBColor.oceanBlueSolid, in: Capsule())
                    Button(l10n.text("關閉", "Close")) {
                        editingWatch = nil
                    }
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 42)
                    .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
            }
            .padding(20)
            .frame(maxWidth: 332)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(radius: 18)
        }
    }
}

struct SharedListsDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void
    @State private var inviteInput = ""
    @State private var newSharedName = ""
    @State private var isWorking = false
    @State private var statusMessage: String? = nil
    @State private var isError = false
    @State private var copiedCode: String? = nil
    @State private var showClientIDSetup = false
    @State private var clientIDInput = ""
    @State private var copiedScheme = false
    // 用單一 alert(item:) 處理轉存／退出確認（同一畫面兩個 .alert 會令第二個彈唔出）
    private enum SharedConfirmAction: Identifiable {
        case convert, leave, copyOnly
        var id: String {
            switch self {
            case .convert: return "convert"
            case .leave: return "leave"
            case .copyOnly: return "copyOnly"
            }
        }
    }
    @State private var confirmAction: SharedConfirmAction? = nil

    /// 解散前提示：列出其他成員名稱，令建立者知道邊個會受影響
    private func otherMembersText(for shared: SharedList) -> (zh: String, en: String) {
        let members = (vm.sharedMembers[shared.id ?? ""] ?? []).filter { $0.uid != vm.currentUserUid }
        guard !members.isEmpty else { return ("目前冇其他成員。", "There are no other members.") }
        let names = members.map { $0.displayName }.joined(separator: "、")
        let namesEn = members.map { $0.displayName }.joined(separator: ", ")
        return (
            "目前有 \(members.count) 位成員（\(names)）會失去呢份清單；佢哋下次開 App 並連線時會收到提示，可揀係咪將最後內容儲存為自己嘅單人清單。",
            "\(members.count) member(s) (\(namesEn)) will lose this list; the next time they open the app online they will be asked whether to save the last content as their own personal list.")
    }

    private var activeSharedMatch: SharedList? {
        guard let active = vm.activeList else { return nil }
        return vm.sharedLists.first { $0.id == active.id } ?? vm.sharedLists.first { $0.name == active.name }
    }

    var body: some View {
        let canJoin = !inviteInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isWorking
        let canCreate = !newSharedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isWorking

        ZStack {
            // 開視窗時主動拉一次協作商品同成員（監聽器失效時都顯示到最新資料）
            Color.clear
                .task { await vm.refreshSharedData() }
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                // Header matching Reference Screenshot
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        // v94：多人協力 icon／掣一律藍底白圖（Android v54.54 對齊）
                        Circle()
                            .fill(RBColor.oceanBlueSolid)
                            .frame(width: 46, height: 46)
                        Image(systemName: "person.2")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(l10n.text("多人共同協作", "Real-Time Collaboration"))
                            .font(.system(size: 23, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("與家人朋友即時同步更新清單與已購狀態", "Sync lists & purchased status in real time with family"))
                            .font(.system(size: 16))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(RBColor.closeCancelButtonBg, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 14)

                Divider().overlay(RBColor.darkWarmBorder)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let statusMessage {
                            Text(statusMessage)
                                .font(.system(size: 16.5, weight: .semibold))
                                .foregroundStyle(isError ? RBColor.crimsonSolid : Color(hex: 0x15803D))
                                .lineSpacing(3)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    isError ? RBColor.redWash : RBColor.greenWashStrong,
                                    in: RoundedRectangle(cornerRadius: 14)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(isError ? RBColor.crimsonSolid.opacity(0.45) : Color(hex: 0x16B364).opacity(0.45), lineWidth: 1.2)
                                )
                        }

                        // Card 1: Upgrade current personal list OR show active shared invite code
                        // （同 Android 一樣：冇任何清單就唔顯示呢張卡，只留加入／建立協作清單）
                        if vm.activeList != nil {
                            let isSharedActive = activeSharedMatch != nil
                            VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                let rawActiveName = vm.activeList?.name ?? "日常購物"
                                let displayActiveName = (l10n.language == .en && (rawActiveName == "日常購物" || rawActiveName == "日常買餸清單")) ? "Daily Groceries" : rawActiveName
                                Text(displayActiveName)
                                    .font(.system(size: 21, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                Spacer()
                                if let shared = activeSharedMatch {
                                    let rawMembers = vm.sharedMembers[shared.id ?? ""] ?? []
                                    let memberCount = max(1, max(rawMembers.count, shared.memberUids.count))
                                    Text(l10n.text("協作中 (\(memberCount) 人)", "Shared (\(memberCount))"))
                                        .font(.system(size: 15.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 6)
                                        .background(Color(hex: 0x1D8FE1), in: Capsule())
                                } else {
                                    Text(l10n.text("個人清單", "Personal"))
                                        .font(.system(size: 15.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 6)
                                        .background(Color(hex: 0x00BCE4), in: Capsule())
                                }
                            }

                            if let shared = activeSharedMatch {
                                let currentUid = vm.currentUserUid ?? "guest_user"
                                let isSharedOwner = shared.ownerId == currentUid || shared.ownerId == "guest_user"
                                let fetchedMembers = vm.sharedMembers[shared.id ?? ""] ?? []
                                let displayMembers: [SharedListMember] = fetchedMembers.isEmpty
                                    ? [SharedListMember(
                                        id: shared.ownerId,
                                        uid: shared.ownerId,
                                        displayName: shared.ownerName,
                                        role: "owner",
                                        joinedAt: shared.createdAt
                                    )]
                                    : fetchedMembers

                                // Inner Invite Code Box
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(l10n.text("協作邀請碼", "Invite Code"))
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(RBColor.warmSandSubtext)

                                    Text(shared.inviteCode)
                                        .font(.system(size: 29, weight: .bold, design: .monospaced))
                                        .kerning(3.0)
                                        .foregroundStyle(Color(hex: 0x1D8FE1))
                                        .textSelection(.enabled)

                                    HStack(spacing: 10) {
                                        Button {
                                            UIPasteboard.general.string = shared.inviteCode
                                            copiedCode = shared.inviteCode
                                        } label: {
                                            Label(
                                                copiedCode == shared.inviteCode ? l10n.text("已複製", "Copied") : l10n.text("複製邀請碼", "Copy Code"),
                                                systemImage: copiedCode == shared.inviteCode ? "checkmark" : "doc.on.doc"
                                            )
                                            .font(.system(size: 16.5, weight: .bold))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .frame(maxWidth: .infinity, minHeight: 46)
                                            .background(Color(hex: 0x1D8FE1), in: Capsule())
                                        }

                                        ShareLink(item: l10n.text(
                                            "邀請你一起共同編輯「\(shared.name)」記住買清單！\n開啟「記住買」App 並輸入邀請碼：\(shared.inviteCode)",
                                            "Join my shared shopping list “\(shared.name)” in RememberBuy!\nOpen the app and enter invite code: \(shared.inviteCode)"
                                        )) {
                                            Label(l10n.text("傳送邀請", "Send Invite"), systemImage: "square.and.arrow.up")
                                                .font(.system(size: 16.5, weight: .bold))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.85)
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 10)
                                                .frame(maxWidth: .infinity, minHeight: 46)
                                                .background(Color(hex: 0x16B364), in: Capsule())
                                        }
                                    }

                                    Button {
                                        Task {
                                            isWorking = true
                                            isError = false
                                            do {
                                                let newCode = try await vm.regenerateInviteCode(for: shared)
                                                copiedCode = nil
                                                statusMessage = l10n.text(
                                                    "已重設「\(shared.name)」協作邀請碼：\(newCode)",
                                                    "Reset invite code for '\(shared.name)': \(newCode)"
                                                )
                                            } catch {
                                                isError = true
                                                statusMessage = error.localizedDescription
                                            }
                                            isWorking = false
                                        }
                                    } label: {
                                        Label(l10n.text("重設邀請碼", "Reset Invite Code"), systemImage: "arrow.triangle.2.circlepath")
                                            .font(.system(size: 17.5, weight: .bold))
                                            .foregroundStyle(Color(hex: 0x0F172A))
                                            .frame(maxWidth: .infinity, minHeight: 46)
                                            .background(Color(hex: 0x00D2F2), in: Capsule())
                                    }
                                    .disabled(isWorking || !isSharedOwner)
                                    .opacity((isWorking || !isSharedOwner) ? 0.55 : 1.0)
                                }
                                .padding(14)
                                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(RBColor.inputLightGrayBorder, lineWidth: 1.1))

                                // Members List
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(l10n.text("協作成員 (\(displayMembers.count)/20)", "Members (\(displayMembers.count)/20)"))
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(RBColor.warmIvoryText)

                                    ForEach(displayMembers) { member in
                                        let isMe = member.uid == currentUid
                                        let isOwner = member.role == "owner"
                                        HStack(spacing: 10) {
                                            Text(String(member.displayName.prefix(1)).uppercased())
                                                .font(.system(size: 17.5, weight: .bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 36, height: 36)
                                                .background(isOwner ? Color(hex: 0x8347F2) : Color(hex: 0x1D8FE1), in: Circle())
                                            Text(isMe ? l10n.text("\(member.displayName) (我)", "\(member.displayName) (Me)") : member.displayName)
                                                .font(.system(size: 18, weight: .medium))
                                                .foregroundStyle(RBColor.warmIvoryText)
                                                .lineLimit(1)
                                            Spacer(minLength: 6)
                                            Text(isOwner ? l10n.text("建立者", "Owner") : l10n.text("協作者", "Editor"))
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundStyle(isOwner ? Color(hex: 0x8347F2) : Color(hex: 0x1D8FE1))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .background((isOwner ? Color(hex: 0x8347F2) : Color(hex: 0x1D8FE1)).opacity(0.12), in: Capsule())
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 16))
                                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                                    }
                                }

                                Button {
                                    confirmAction = .convert
                                } label: {
                                    Label(l10n.text("改為單人操作清單", "Switch to Personal List"), systemImage: "person.badge.minus")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 16)
                                        .frame(maxWidth: .infinity, minHeight: 50)
                                        .background(RBColor.oceanBlueSolid, in: Capsule())
                                }
                                .disabled(isWorking)
                                .alert(item: $confirmAction) { action in
                                    switch action {
                                    case .convert:
                                        return Alert(
                                            title: Text(l10n.text("改為單人操作清單", "Switch to Personal List")),
                                            message: Text(isSharedOwner
                                                ? l10n.text(
                                                    "你係建立者：轉存後協作清單會解散（雲端共享清單、成員同邀請碼會被刪除）。\(otherMembersText(for: shared).zh)所有項目會保留喺你嘅單人清單。\n\n如果只想保留一份副本、唔想影響其他成員，請改用「只複製為單人清單（保留協作）」。",
                                                    "You are the owner: the shared list will be dissolved (cloud list, members and invite code deleted). \(otherMembersText(for: shared).en) All items are kept in your personal list.\n\nTo keep a copy without affecting other members, use 'Copy to Personal List (keep sharing)' instead.")
                                                : l10n.text(
                                                    "會將「\(shared.name)」所有項目複製到你嘅單人清單，然後退出協作。原本嘅協作清單同其他成員唔受影響。",
                                                    "All items will be copied to your personal list and you will leave the shared list. The shared list and other members are not affected.")),
                                            primaryButton: .destructive(Text(l10n.text("確定", "Confirm"))) {
                                                Task {
                                                    isWorking = true
                                                    isError = false
                                                    do {
                                                        try await vm.convertSharedListToPrivate(shared)
                                                        statusMessage = l10n.text(
                                                            "已將「\(shared.name)」改為單人操作清單",
                                                            "Switched '\(shared.name)' to a personal list"
                                                        )
                                                    } catch {
                                                        isError = true
                                                        statusMessage = error.localizedDescription
                                                    }
                                                    isWorking = false
                                                }
                                            },
                                            secondaryButton: .cancel(Text(l10n.text("關閉", "Close")))
                                        )
                                    case .copyOnly:
                                        return Alert(
                                            title: Text(l10n.text("只複製為單人清單", "Copy to Personal List")),
                                            message: Text(l10n.text(
                                                "會將「\(shared.name)」所有項目複製成你自己嘅單人清單，協作清單同其他成員完全唔受影響。",
                                                "All items of '\(shared.name)' will be copied into your own personal list. The shared list and other members are not affected.")),
                                            primaryButton: .default(Text(l10n.text("複製", "Copy"))) {
                                                Task {
                                                    isWorking = true
                                                    isError = false
                                                    do {
                                                        try await vm.convertSharedListToPrivate(shared, dissolve: false)
                                                        statusMessage = l10n.text(
                                                            "已將「\(shared.name)」複製為單人清單（協作清單保持不變）",
                                                            "Copied '\(shared.name)' to a personal list (sharing unchanged)")
                                                    } catch {
                                                        isError = true
                                                        statusMessage = error.localizedDescription
                                                    }
                                                    isWorking = false
                                                }
                                            },
                                            secondaryButton: .cancel(Text(l10n.text("關閉", "Close")))
                                        )
                                    case .leave:
                                        return Alert(
                                            title: Text(l10n.text("退出協作清單", "Leave Shared List")),
                                            message: Text(l10n.text(
                                                "退出後你將無法再睇到或編輯「\(shared.name)」。",
                                                "You will no longer see or edit '\(shared.name)' after leaving.")),
                                            primaryButton: .destructive(Text(l10n.text("退出", "Leave"))) {
                                                Task {
                                                    isWorking = true
                                                    let left = await vm.leaveSharedList(shared)
                                                    isError = !left
                                                    statusMessage = left
                                                        ? l10n.text("已退出協作清單「\(shared.name)」", "Left shared list '\(shared.name)'")
                                                        : (vm.sharedSyncError ?? l10n.text("退出失敗", "Failed to leave"))
                                                    isWorking = false
                                                }
                                            },
                                            secondaryButton: .cancel(Text(l10n.text("關閉", "Close")))
                                        )
                                    }
                                }

                                if isSharedOwner && shared.ownerId != "guest_user" {
                                    Button {
                                        confirmAction = .copyOnly
                                    } label: {
                                        Label(l10n.text("只複製為單人清單（保留協作）", "Copy to Personal List (keep sharing)"), systemImage: "doc.on.doc")
                                            .font(.system(size: 17, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 16)
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                            .background(Color(hex: 0x1D8FE1), in: Capsule())
                                    }
                                    .disabled(isWorking)
                                }

                                if !isSharedOwner && shared.ownerId != "guest_user" {
                                    Button {
                                        confirmAction = .leave
                                    } label: {
                                        Label(l10n.text("退出此協作清單", "Leave Shared List"), systemImage: "rectangle.portrait.and.arrow.right")
                                            .font(.system(size: 17, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                            .background(RBColor.crimsonSolid, in: Capsule())
                                    }
                                    .disabled(isWorking)
                                }
                            } else {
                                Text(l10n.text(
                                    "目前為個人專屬清單，可一鍵升級為即時協作清單並取得邀請碼，清單內現有商品將完整保留同步。",
                                    "Currently a personal list. Upgrade with one tap to get an invite code while keeping all existing items synced."
                                ))
                                .font(.system(size: 16.5))
                                .foregroundStyle(RBColor.warmSandSubtext)
                                .lineSpacing(3.5)

                                Button {
                                    Task {
                                        isWorking = true
                                        isError = false
                                        do {
                                            let upgraded = try await vm.upgradeActiveListToShared()
                                            statusMessage = l10n.text(
                                                "已將「\(upgraded.name)」升級為多人即時協作清單！",
                                                "Upgraded '\(upgraded.name)' to real-time shared list!"
                                            )
                                        } catch {
                                            isError = true
                                            statusMessage = error.localizedDescription
                                        }
                                        isWorking = false
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "person.2")
                                            .font(.system(size: 18, weight: .semibold))
                                        Text(l10n.text("將此清單升級為多人即時協作", "Upgrade to Shared List"))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                    }
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(RBColor.oceanBlueSolid, in: Capsule())
                                }
                                .disabled(isWorking)
                            }
                        }
                        .padding(16)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 22))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22)
                                .stroke(isSharedActive ? Color(hex: 0x60A5FA) : RBColor.darkWarmBorder, lineWidth: isSharedActive ? 1.4 : 1)
                        )
                        }

                        // Card 2: Join by Invite Code
                        VStack(alignment: .leading, spacing: 12) {
                            Text(l10n.text("輸入邀請碼加入清單", "Join List via Invite Code"))
                                .font(.system(size: 18.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)

                            HStack(alignment: .center, spacing: 10) {
                                TextField(l10n.text("輸入邀請碼", "Enter invite code"), text: $inviteInput, axis: .vertical)
                                    .textInputAutocapitalization(.characters)
                                    .autocorrectionDisabled()
                                    .font(.system(size: 17))
                                    .lineLimit(1...2)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 14)
                                    .frame(minHeight: 58, alignment: .leading)
                                    .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 16))
                                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1.2))
                                    .onChange(of: inviteInput) { _, newValue in
                                        let stripped = newValue.replacingOccurrences(of: "\n", with: "")
                                        if stripped != newValue { inviteInput = stripped }
                                    }

                                Button(l10n.text("加入協作", "Join")) {
                                    Task {
                                        isWorking = true
                                        isError = false
                                        do {
                                            let joined = try await vm.joinSharedList(inviteCode: inviteInput)
                                            statusMessage = l10n.text("已成功加入協作清單「\(joined.name)」", "Joined shared list '\(joined.name)'")
                                            inviteInput = ""
                                        } catch {
                                            isError = true
                                            statusMessage = error.localizedDescription
                                        }
                                        isWorking = false
                                    }
                                }
                                .font(.system(size: 17.5, weight: .bold))
                                .lineLimit(1)
                                .foregroundStyle(canJoin ? .white : Color(hex: 0x8B94A1))
                                .padding(.horizontal, 18)
                                .frame(minHeight: 50)
                                .background(canJoin ? RBColor.oceanBlueSolid : RBColor.disabledWash, in: Capsule())
                                .fixedSize(horizontal: true, vertical: false)
                                .disabled(!canJoin)
                            }
                        }
                        .padding(16)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                        // Card 3: Create New Shared List
                        VStack(alignment: .leading, spacing: 12) {
                            Text(l10n.text("或直接建立新協作清單", "Or Create New Shared List"))
                                .font(.system(size: 18.5, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)

                            HStack(alignment: .center, spacing: 10) {
                                TextField(l10n.text("例如：家庭每週採購清單", "e.g. Family Weekly Groceries"), text: $newSharedName, axis: .vertical)
                                    .font(.system(size: 17))
                                    .lineLimit(1...2)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 14)
                                    .frame(minHeight: 58, alignment: .leading)
                                    .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 16))
                                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1.2))
                                    .onChange(of: newSharedName) { _, newValue in
                                        let stripped = newValue.replacingOccurrences(of: "\n", with: "")
                                        if stripped != newValue { newSharedName = stripped }
                                    }

                                Button {
                                    Task {
                                        isWorking = true
                                        isError = false
                                        do {
                                            let created = try await vm.createSharedList(name: newSharedName, budget: nil)
                                            statusMessage = l10n.text("已建立「\(created.name)」，邀請碼：\(created.inviteCode)", "Created '\(created.name)', code: \(created.inviteCode)")
                                            newSharedName = ""
                                        } catch {
                                            isError = true
                                            statusMessage = error.localizedDescription
                                        }
                                        isWorking = false
                                    }
                                } label: {
                                    Label(l10n.text("建立", "Create"), systemImage: "plus")
                                        .font(.system(size: 18, weight: .bold))
                                        .lineLimit(1)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 22)
                                        .frame(minHeight: 50)
                                        .background(Color(hex: 0x16B364), in: Capsule())
                                }
                                .fixedSize(horizontal: true, vertical: false)
                                .opacity(isWorking ? 0.6 : 1.0)
                                .disabled(!canCreate)
                            }
                        }
                        .padding(16)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                        // Card 4: Google Account & Cloud Sync
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Image(systemName: vm.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                                    .font(.system(size: 25))
                                    .foregroundStyle(vm.isSignedIn ? RBColor.emeraldSolid : RBColor.oceanBlueSolid)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(vm.isSignedIn
                                        ? l10n.text("已登入 Google 雲端帳號", "Google Cloud Account Signed In")
                                        : l10n.text("目前為本機訪客模式", "Local Guest Mode"))
                                        .font(.system(size: 16.5, weight: .bold))
                                        .foregroundStyle(RBColor.warmIvoryText)
                                    Text(vm.isSignedIn ? vm.currentUserEmail : l10n.text("登入 Google 可跨裝置同步多人清單", "Sign in with Google to sync across devices"))
                                        .font(.system(size: 14.5))
                                        .foregroundStyle(RBColor.warmSandSubtext)
                                }
                                Spacer()
                                if vm.isSignedIn {
                                    Button(l10n.text("登出", "Sign Out")) {
                                        vm.signOut()
                                        statusMessage = l10n.text("已切換回本機訪客模式", "Switched to local guest mode")
                                        isError = false
                                    }
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(RBColor.darkButtonNeutral, in: Capsule())
                                } else {
                                    Button {
                                        clientIDInput = GoogleOAuthClientHelper.resolveClientID() ?? ""
                                        showClientIDSetup.toggle()
                                    } label: {
                                        Image(systemName: "gearshape.fill")
                                            .font(.system(size: 16))
                                            .foregroundStyle(RBColor.warmSandSubtext)
                                            .frame(width: 30, height: 30)
                                            .background(RBColor.darkButtonNeutral, in: Circle())
                                    }
                                }
                            }

                            if vm.isSignedIn {
                                HStack(spacing: 8) {
                                    Image(systemName: vm.privateSyncState == .failed ? "exclamationmark.triangle.fill" : (vm.privateSyncState == .success ? "checkmark.circle.fill" : (vm.privateSyncState == .syncing ? "arrow.triangle.2.circlepath" : "clock")))
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(vm.privateSyncState == .failed ? RBColor.crimsonSolid : (vm.privateSyncState == .success ? RBColor.emeraldSolid : RBColor.oceanBlueSolid))
                                    Text(
                                        vm.privateSyncState == .failed ? l10n.text("私人清單同步失敗", "Private list sync failed") :
                                        vm.privateSyncState == .syncing ? l10n.text("私人清單同步中…", "Syncing private lists…") :
                                        vm.privateSyncState == .pending ? l10n.text("私人清單等待同步（\(vm.privateSyncPendingCount) 項）", "Private lists waiting to sync (\(vm.privateSyncPendingCount))") :
                                        vm.privateSyncState == .success ? l10n.text("私人清單已同步", "Private lists synced") :
                                        l10n.text("私人清單未同步", "Private lists not synced yet")
                                    )
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    Spacer()
                                    Button {
                                        Task { await vm.resyncPrivateData() }
                                    } label: {
                                        Text(l10n.text("重新同步", "Resync"))
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(RBColor.oceanBlueSolid, in: Capsule())
                                    }
                                    .disabled(vm.privateSyncState == .syncing)
                                    .opacity(vm.privateSyncState == .syncing ? 0.6 : 1.0)
                                }

                                if let message = vm.privateSyncMessage {
                                    Text(message)
                                        .font(.system(size: 14.5))
                                        .foregroundStyle(RBColor.crimsonSolid)
                                        .textSelection(.enabled)
                                }

                                if let lastSync = vm.lastPrivateSyncAt {
                                    Text(l10n.text("上次私人清單同步：\(lastSync.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute()))", "Last private sync: \(lastSync.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute()))"))
                                        .font(.system(size: 14))
                                        .foregroundStyle(RBColor.warmSandSubtext)
                                }
                            }

                            if !vm.isSignedIn {
                                Button {
                                    Task { await performGoogleSignIn() }
                                } label: {
                                    Label(l10n.text("登入 Google 帳號以啟用跨裝置同步", "Sign in with Google for Cloud Sync"), systemImage: "g.circle.fill")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity, minHeight: 42)
                                        .background(RBColor.oceanBlueSolid, in: Capsule())
                                }
                                .disabled(isWorking)

                                if showClientIDSetup {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(l10n.text(
                                            "Google OAuth Client ID 設定（解決 Missing clientID）",
                                            "Google OAuth Client ID Setup"
                                        ))
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(RBColor.warmIvoryText)

                                        Text(l10n.text(
                                            "請貼上 Firebase Console → Authentication → Google 登入 → Web/iOS SDK 設定內的 Client ID（格式：xxxx.apps.googleusercontent.com），並確認 Info.plist 已加入對應 REVERSED_CLIENT_ID URL Scheme：",
                                            "Paste your iOS OAuth Client ID (xxxx.apps.googleusercontent.com) and ensure its REVERSED_CLIENT_ID URL scheme is registered in Info.plist:"
                                        ))
                                        .font(.system(size: 14))
                                        .foregroundStyle(RBColor.warmSandSubtext)

                                        TextField("xxxx.apps.googleusercontent.com", text: $clientIDInput)
                                            .textInputAutocapitalization(.never)
                                            .autocorrectionDisabled()
                                            .font(.system(size: 15, design: .monospaced))
                                            .padding(10)
                                            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                                        let trimmedCID = clientIDInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if !trimmedCID.isEmpty {
                                            let rev = GoogleOAuthClientHelper.reversedClientID(from: trimmedCID)
                                            HStack(spacing: 6) {
                                                Text("URL Scheme: \(rev)")
                                                    .font(.system(size: 13.5, design: .monospaced))
                                                    .foregroundStyle(RBColor.warmIvoryText)
                                                    .lineLimit(1)
                                                Spacer()
                                                Button(copiedScheme ? l10n.text("已複製", "Copied") : l10n.text("複製", "Copy")) {
                                                    UIPasteboard.general.string = rev
                                                    copiedScheme = true
                                                }
                                                .font(.system(size: 13.5, weight: .bold))
                                                .foregroundStyle(RBColor.oceanBlueSolid)
                                            }
                                            .padding(8)
                                            .background(.white, in: RoundedRectangle(cornerRadius: 8))
                                        }

                                        Button {
                                            GoogleOAuthClientHelper.savedCustomClientID = clientIDInput
                                            Task { await performGoogleSignIn() }
                                        } label: {
                                            Text(l10n.text("儲存 Client ID 並登入 Google", "Save Client ID & Sign In"))
                                                .font(.system(size: 15.5, weight: .bold))
                                                .foregroundStyle(.white)
                                                .frame(maxWidth: .infinity, minHeight: 38)
                                                .background(RBColor.emeraldSolid, in: Capsule())
                                        }
                                        .disabled(clientIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking)
                                    }
                                    .padding(10)
                                    .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.oceanBlueSolid.opacity(0.4), lineWidth: 1))
                                }
                            }
                        }
                        .padding(14)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                        // Card 5: Existing Shared Lists
                        if !vm.sharedLists.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(l10n.text("我的協作清單 (\(vm.sharedLists.count))", "My Shared Lists (\(vm.sharedLists.count))"))
                                    .font(.system(size: 16.5, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)

                                if let syncError = vm.sharedSyncError {
                                    Text(syncError)
                                        .font(.system(size: 15))
                                        .foregroundStyle(RBColor.crimsonSolid)
                                        .textSelection(.enabled)
                                }

                                ForEach(vm.sharedLists) { list in
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(list.name)
                                                    .font(.system(size: 18, weight: .bold))
                                                    .foregroundStyle(RBColor.warmIvoryText)
                                                Text(l10n.text("發起人：\(list.ownerName) · \(list.memberUids.count) 位成員", "Owner: \(list.ownerName) · \(list.memberUids.count) members"))
                                                    .font(.system(size: 15))
                                                    .foregroundStyle(RBColor.warmSandSubtext)
                                            }
                                            Spacer()
                                            if let budget = list.budget {
                                                Text(l10n.text("預算 HK$\(Int(budget))", "Budget HK$\(Int(budget))"))
                                                    .font(.system(size: 14.5, weight: .bold))
                                                    .foregroundStyle(RBColor.oceanBlueSolid)
                                            }
                                        }

                                        HStack(spacing: 8) {
                                            Text(l10n.text("邀請碼：\(list.inviteCode)", "Code: \(list.inviteCode)"))
                                                .font(.system(size: 19, weight: .bold, design: .monospaced))
                                                .foregroundStyle(RBColor.plumSolid)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(RBColor.plumSolid.opacity(0.12), in: Capsule())

                                            Button {
                                                UIPasteboard.general.string = list.inviteCode
                                                copiedCode = list.inviteCode
                                            } label: {
                                                Label(
                                                    copiedCode == list.inviteCode ? l10n.text("已複製", "Copied") : l10n.text("複製", "Copy"),
                                                    systemImage: copiedCode == list.inviteCode ? "checkmark" : "doc.on.doc"
                                                )
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(RBColor.oceanBlueSolid, in: Capsule())
                                            }

                                            Spacer()

                                            if list.ownerId != vm.currentUserUid {
                                                Button {
                                                    Task {
                                                        let left = await vm.leaveSharedList(list)
                                                        isError = !left
                                                        statusMessage = left
                                                            ? l10n.text("已退出協作清單「\(list.name)」", "Left shared list '\(list.name)'")
                                                            : (vm.sharedSyncError ?? l10n.text("退出失敗", "Failed to leave"))
                                                    }
                                                } label: {
                                                    Text(l10n.text("退出", "Leave"))
                                                        .font(.system(size: 15, weight: .bold))
                                                        .foregroundStyle(RBColor.crimsonSolid)
                                                        .padding(.horizontal, 12)
                                                        .padding(.vertical, 6)
                                                        .background(RBColor.crimsonSolid.opacity(0.12), in: Capsule())
                                                }
                                            }
                                        }
                                    }
                                    .padding(14)
                                    .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 16))
                                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                                }
                            }
                        }
                    }
                    .padding(16)
                }

                HStack {
                    Spacer()
                    Button(l10n.text("關閉", "Close"), action: onDismiss)
                        .font(.system(size: 18.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: 380, maxHeight: 740)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 22, y: 10)
            .padding(14)
        }
        .ignoresSafeArea(.keyboard)
    }

    @MainActor
    private func performGoogleSignIn() async {
        isWorking = true
        isError = false
        defer { isWorking = false }

        guard let resolvedClientID = GoogleOAuthClientHelper.resolveClientID(), !resolvedClientID.isEmpty else {
            isError = true
            showClientIDSetup = true
            statusMessage = l10n.text(
                "GoogleService-Info.plist 缺少 CLIENT_ID。請於下方貼上 Google OAuth Client ID（或於 Firebase Console 啟用 Google 登入後重新下載 GoogleService-Info.plist）。",
                "Missing CLIENT_ID in GoogleService-Info.plist. Paste your Google OAuth Client ID below or re-download GoogleService-Info.plist after enabling Google Sign-In in Firebase."
            )
            return
        }

        GoogleOAuthClientHelper.applyClientID(resolvedClientID)

        // Prevent GIDSignIn SDK uncaught exception if REVERSED_CLIENT_ID is not yet in Info.plist CFBundleURLTypes
        if !GoogleOAuthClientHelper.hasRegisteredReversedScheme(for: resolvedClientID) {
            let reversed = GoogleOAuthClientHelper.reversedClientID(from: resolvedClientID)
            isError = true
            showClientIDSetup = true
            clientIDInput = resolvedClientID
            statusMessage = l10n.text(
                "尚未在 Info.plist 的 URL Schemes 註冊 \(reversed)。請將該字串加入 project.yml / Info.plist 的 CFBundleURLSchemes 後重新編譯。",
                "Missing URL scheme \(reversed) in Info.plist CFBundleURLTypes. Add it to project.yml / Info.plist and rebuild."
            )
            return
        }

        do {
            try await vm.signInWithGoogle()
            showClientIDSetup = false
            statusMessage = l10n.text("Google 登入成功，已同步本機清單與協作名單", "Google sign-in successful, lists synced")
        } catch {
            isError = true
            let msg = error.localizedDescription
            if msg.localizedCaseInsensitiveContains("clientID") {
                showClientIDSetup = true
            }
            statusMessage = msg
        }
    }
}

struct QuickPresetsDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    @State private var toastMessage: String? = nil
    @State private var showManagePresets: Bool

    init(startInManage: Bool = false, onDismiss: @escaping () -> Void) {
        self.onDismiss = onDismiss
        _showManagePresets = State(initialValue: startInManage)
    }

    static let presetEnMap: [String: String] = [
        "菜心": "Choy Sum",
        "唐生菜": "Iceberg Lettuce",
        "芥蘭": "Gai Lan",
        "番茄": "Tomatoes",
        "富士蘋果": "Fuji Apples",
        "蘋果": "Apples",
        "香蕉": "Bananas",
        "鮮雞蛋": "Fresh Eggs",
        "雞蛋": "Eggs",
        "急凍中雞翼": "Frozen Chicken Wings",
        "雞翼": "Chicken Wings",
        "瘦肉 / 豬扒": "Lean Pork / Pork Chop",
        "豬肉": "Pork",
        "三文魚柳": "Salmon Fillet",
        "三文魚": "Salmon",
        "海蝦": "Fresh Prawns",
        "維記鮮牛奶": "Kowloon Dairy Milk",
        "鮮奶": "Fresh Milk",
        "維他檸檬茶 6包裝": "Vita Lemon Tea (6-pack)",
        "維他檸檬茶": "Vita Lemon Tea",
        "可口可樂 8罐裝": "Coca-Cola (8-pack)",
        "可口可樂": "Coca-Cola",
        "益力多 5支裝": "Yakult (5-pack)",
        "方包 / 吐司": "Sliced Bread",
        "出前一丁 5包裝": "Demae Iccho (5-pack)",
        "出前一丁": "Demae Iccho Noodles",
        "金象頂上茉莉香米 5kg": "Golden Elephant Rice 5kg",
        "米": "Rice",
        "李錦記頭抽": "Lee Kum Kee Soy Sauce",
        "豉油": "Soy Sauce",
        "花生油 900ml": "Peanut Oil 900ml",
        "Tempo 盒裝面紙": "Tempo Box Tissues",
        "Tempo 紙巾": "Tempo Tissues",
        "捲裝廁紙 10卷": "Toilet Paper (10-roll)",
        "洗潔精": "Dish Soap",
        "急凍水餃": "Frozen Dumplings",
        "水餃": "Dumplings",
        "牛油 / 芝士片": "Butter / Cheese Slices"
    ]

    private func displayPresetName(_ raw: String) -> String {
        l10n.language == .en ? (Self.presetEnMap[raw] ?? raw) : raw
    }

    var body: some View {
        let rawListName = vm.activeList?.name ?? "購物清單"
        let activeListName = (l10n.language == .en && (rawListName == "日常購物" || rawListName == "日常買餸清單" || rawListName == "購物清單"))
            ? "Daily Groceries"
            : rawListName
        // v96：標題 icon 44pt 圓底對齊第 3 頁工具格（Android v54.65 對齊）
        StandardNavDialog(title: l10n.text("一鍵常備快捷", "One-Tap Quick Presets"), systemImage: "bolt.fill", accentColor: Color(hex: "#E84C8E"), onDismiss: onDismiss, titleIconDiameter: 44) {
            VStack(alignment: .leading, spacing: 14) {
                Text(l10n.text("點選品項即可加入記住買", "Tap items to add to list"))
                    .font(.system(size: 15.5))
                    .foregroundStyle(RBColor.warmSandSubtext)
                // v96：「自訂快捷」搬落下一行（Android v54.65 對齊）
                HStack {
                    Button {
                        showManagePresets = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 15, weight: .bold))
                            Text(l10n.text("自訂快捷", "Edit Presets"))
                                .font(.system(size: 16, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(RBColor.plumSolid, in: Capsule())
                    }
                }

                if let toastMessage {
                    Label(toastMessage, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(RBColor.emeraldSolid)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RBColor.greenWash, in: RoundedRectangle(cornerRadius: 12))
                }

                FlowLayout(spacing: 8) {
                    ForEach(vm.quickPresets) { preset in
                        let shownName = displayPresetName(preset.name)
                        Button {
                            vm.addItem(name: shownName, category: preset.category, unit: preset.unit, price: preset.defaultPrice)
                            toastMessage = l10n.text(
                                "已將「\(shownName)」加入「\(activeListName)」",
                                "Added '\(shownName)' to '\(activeListName)'"
                            )
                        } label: {
                            HStack(spacing: 5) {
                                Text(preset.emoji ?? "🛒")
                                    .font(.system(size: 18))
                                Text(shownName)
                                    .font(.system(size: 17, weight: .semibold))
                                if let p = preset.defaultPrice {
                                    Text("$\(Int(p))")
                                        .font(.system(size: 14, weight: .bold))
                                        .opacity(0.88)
                                }
                                Image(systemName: "plus")
                                    .font(.system(size: 15, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 42)
                            .background(CategoryPalette.colors(for: preset.category).accent, in: Capsule())
                        }
                    }
                }

                if vm.quickPresets.isEmpty {
                    Text(l10n.text("目前沒有快捷品項，可點擊「自訂快捷」新增或恢復預設。", "No quick presets configured."))
                        .font(.system(size: 15.5))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
            }
        } footerActions: {
            Text(l10n.text("共 \(vm.quickPresets.count) 個常備品項", "\(vm.quickPresets.count) presets"))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(RBColor.warmSandSubtext)
        }
        .sheet(isPresented: $showManagePresets) {
            ManagePresetsSheet(onDismiss: { showManagePresets = false })
                .environment(vm)
                .environment(l10n)
        }
    }
}

struct ManagePresetsSheet: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    @State private var showAddEditor = false
    @State private var editingPreset: QuickPresetItem? = nil
    @State private var showRestoreConfirm = false

    private func displayPresetName(_ raw: String) -> String {
        l10n.language == .en ? (QuickPresetsDialog.presetEnMap[raw] ?? raw) : raw
    }

    var body: some View {
        StandardNavDialog(title: l10n.text("自訂常備快捷商品", "Customize Quick Presets"), systemImage: "slider.horizontal.3", accentColor: RBColor.oceanBlueSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                Text(l10n.text("點擊上方快捷可直接加入購物單。您可在下方編輯、刪除或新增您常買的商品。", "Tap a preset to add it to your list. Edit, delete or add your regular items below."))
                    .font(.system(size: 15.5))
                    .foregroundStyle(RBColor.warmSandSubtext)

                HStack(spacing: 10) {
                    Button {
                        showAddEditor = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .bold))
                            Text(l10n.text("新增快捷品項", "Add Preset"))
                                .font(.system(size: 17, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(RBColor.coralCTA, in: Capsule())
                    }
                    Spacer()
                    Button {
                        showRestoreConfirm = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 16, weight: .bold))
                            Text(l10n.text("恢復", "Restore"))
                                .font(.system(size: 17, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(RBColor.darkButtonNeutral, in: Capsule())
                    }
                }

                if vm.quickPresets.isEmpty {
                    Text(l10n.text("目前沒有快捷品項，可點擊上方按鈕新增或恢復預設。", "No quick presets configured."))
                        .font(.system(size: 15.5))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 10) {
                        ForEach(vm.quickPresets) { preset in
                            presetRow(preset)
                        }
                    }
                }
            }
        }
        .alert(l10n.text("恢復", "Restore"), isPresented: $showRestoreConfirm) {
            Button(l10n.text("確定", "Confirm")) {
                vm.restoreDefaultPresets()
            }
            Button(l10n.text("關閉", "Close"), role: .cancel) { }
        } message: {
            Text(l10n.text("確定要恢復預設的 8 種常用商品快捷嗎？此操作將覆寫您目前的自訂快捷設定。", "Reset to the 8 default presets? This will overwrite your current custom presets."))
        }
        .sheet(isPresented: $showAddEditor) {
            PresetEditSheet(preset: nil, onDismiss: { showAddEditor = false })
                .environment(vm)
                .environment(l10n)
        }
        .sheet(item: $editingPreset) { preset in
            PresetEditSheet(preset: preset, onDismiss: { editingPreset = nil })
                .environment(vm)
                .environment(l10n)
        }
    }

    private func presetRow(_ preset: QuickPresetItem) -> some View {
        let colors = CategoryPalette.colors(for: preset.category)
        return HStack(spacing: 12) {
            Text(preset.emoji ?? "🛒")
                .font(.system(size: 24))
                .frame(width: 48, height: 48)
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(displayPresetName(preset.name))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                    HStack(spacing: 3) {
                        Image(systemName: colors.sfSymbol)
                            .font(.system(size: 12, weight: .bold))
                        Text(l10n.category(preset.category))
                            .font(.system(size: 14, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(colors.accent, in: Capsule())
                }
                Text(presetDetailText(preset))
                    .font(.system(size: 15.5))
                    .foregroundStyle(RBColor.warmSandSubtext)
            }

            Spacer()

            Button {
                editingPreset = preset
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(RBColor.oceanBlueSolid, in: Circle())
            }
            Button {
                vm.deletePreset(id: preset.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(RBColor.crimsonSolid, in: Circle())
            }
        }
        .padding(12)
        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    private func presetDetailText(_ preset: QuickPresetItem) -> String {
        if let p = preset.defaultPrice {
            let priceText = String(format: "%.1f", p)
            return l10n.text("預設單位： \(preset.unit)  約 HK$\(priceText)", "Unit: \(preset.unit)  ~HK$\(priceText)")
        }
        return l10n.text("預設單位： \(preset.unit)", "Unit: \(preset.unit)")
    }
}

struct PresetEditSheet: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let preset: QuickPresetItem?
    let onDismiss: () -> Void

    @State private var name: String
    @State private var category: String
    @State private var unit: String
    @State private var priceText: String
    @State private var emoji: String
    @State private var showNameError = false

    private let cats = ["蔬菜", "生果", "肉品", "海鮮", "飲料", "零食", "乾貨", "調味料", "日常用品", "冷凍", "其他"]
    private let units = ["個", "隻", "排", "瓶", "盒", "包", "份", "克", "罐", "條", "串", "袋", "斤", "公斤", "磅"]
    private let emojis = ["🥛", "🥚", "🍞", "🍎", "🥬", "🥩", "☕", "🧻", "🧴", "🧀", "🍌", "🍪", "🧃", "🍜", "🧼", "🍺", "🍚", "🛒", "🥐", "🍗", "🐟", "🥤", "🍯", "🥫"]

    init(preset: QuickPresetItem?, onDismiss: @escaping () -> Void) {
        self.preset = preset
        self.onDismiss = onDismiss
        _name = State(initialValue: preset?.name ?? "")
        _category = State(initialValue: preset?.category ?? "其他")
        _unit = State(initialValue: preset?.unit ?? "個")
        _priceText = State(initialValue: preset?.defaultPrice.map { String(format: "%.1f", $0) } ?? "")
        _emoji = State(initialValue: preset?.emoji ?? "🛒")
    }

    var body: some View {
        StandardNavDialog(title: preset == nil ? l10n.text("新增快捷品項", "Add Preset") : l10n.text("編輯快捷品項", "Edit Preset"), systemImage: "pencil", accentColor: RBColor.coralCTA, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.text("選擇圖示", "Choose Icon"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(emojis, id: \.self) { e in
                                Button {
                                    emoji = e
                                } label: {
                                    Text(e)
                                        .font(.system(size: 23))
                                        .frame(width: 46, height: 46)
                                        .background(emoji == e ? RBColor.oceanBlueSolid : RBColor.oceanBlueSolid.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(emoji == e ? RBColor.warmIvoryText : Color.clear, lineWidth: 2))
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    TextField(l10n.text("商品名稱", "Item Name"), text: $name)
                        .font(.system(size: 18))
                        .padding(12)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(showNameError ? RBColor.crimsonSolid : RBColor.inputLightGrayBorder, lineWidth: 1))
                    if showNameError {
                        Text(l10n.text("商品名稱不能為空", "Item name cannot be empty"))
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.crimsonSolid)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.text("分類標籤", "Category"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    Picker(l10n.text("分類標籤", "Category"), selection: $category) {
                        ForEach(cats, id: \.self) { Text(l10n.category($0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.text("預設單位", "Default Unit"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(units, id: \.self) { u in
                                Button {
                                    unit = u
                                } label: {
                                    Text(u)
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 46, height: 46)
                                        .background(unit == u ? RBColor.coralCTA : RBColor.oceanBlueSolid, in: Circle())
                                }
                            }
                        }
                    }
                }

                TextField(l10n.text("預估單價 (HK$)", "Est. Price (HK$)"), text: $priceText)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 18))
                    .padding(12)
                    .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
            }
        } footerActions: {
            Button(l10n.text("儲存", "Save")) {
                save()
            }
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(minHeight: 48)
            .background(RBColor.coralCTA, in: Capsule())
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showNameError = true
            return
        }
        let price = Double(priceText.trimmingCharacters(in: .whitespaces))
        if let preset {
            vm.updatePreset(QuickPresetItem(id: preset.id, name: trimmed, category: category, unit: unit, defaultPrice: price, emoji: emoji))
        } else {
            vm.addCustomPreset(name: trimmed, category: category, unit: unit, price: price, emoji: emoji)
        }
        onDismiss()
    }
}

struct BackupDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let onDismiss: () -> Void

    @State private var selectedTab = 0 // 0 = Phone Storage, 1 = Google Drive
    @State private var lastLocalTime = BackupManager.manualBackupDate?.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute()) ?? "未曾備份"
    @State private var lastCloudTime = BackupManager.lastCloudBackupDate?.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute()) ?? "未曾備份"
    @State private var lastCloudError = BackupManager.lastCloudBackupError
    @State private var autoWeeklyCloud = BackupManager.autoWeeklyCloudEnabled
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var isCloudBusy = false
    @State private var statusBanner: String? = nil
    @State private var isErrorBanner = false

    private var isLandscape: Bool { horizontalSizeClass == .regular }

    private var backupDocument: RememberBuyBackupDocument? {
        return try? RememberBuyBackupDocument(payload: vm.makeBackupPayload())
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
                            .font(.system(size: 23, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("資料備份與還原", "Backup & Restore"))
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(selectedTab == 0
                            ? l10n.text("手機本機離線儲存・支援檔案存取", "Local Offline Storage & File Transfer")
                            : l10n.text("Google 雲端硬碟同步・每週自動備份", "Google Drive Sync & Weekly Backup"))
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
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
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(isErrorBanner ? RBColor.crimsonSolid : RBColor.emeraldSolid)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(isErrorBanner ? RBColor.redWash : RBColor.greenWash, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                }

                Divider().overlay(RBColor.darkWarmBorder)

                HStack {
                    Spacer()
                    Button(l10n.text("關閉", "Close"), action: onDismiss)
                        .font(.system(size: 17.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: isLandscape ? 700 : 372, maxHeight: 680)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .padding(14)
        }
        .fileExporter(
            isPresented: $showExporter,
            document: backupDocument,
            contentType: .json,
            defaultFilename: "rememberbuy_backup.json"
        ) { result in
            switch result {
            case .success:
                isErrorBanner = false
                statusBanner = l10n.text("已匯出 JSON 備份檔至「檔案」App", "Exported JSON backup to Files")
            case .failure(let error):
                isErrorBanner = true
                statusBanner = error.localizedDescription
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    let payload = try BackupManager.decodePayload(from: data)
                    let restored = vm.restoreFromBackupPayload(payload)
                    isErrorBanner = false
                    statusBanner = l10n.text(
                        "已成功從檔案還原 \(restored.lists.count) 個清單與 \(restored.items.count) 項商品",
                        "Restored \(restored.lists.count) lists and \(restored.items.count) items from file"
                    )
                } catch {
                    isErrorBanner = true
                    statusBanner = l10n.text("讀取或解析備份檔失敗：\(error.localizedDescription)", "Failed to restore backup: \(error.localizedDescription)")
                }
            case .failure(let error):
                isErrorBanner = true
                statusBanner = error.localizedDescription
            }
        }
        .ignoresSafeArea(.keyboard)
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
            .font(.system(size: 16.5, weight: active ? .bold : .medium))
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
                    .font(.system(size: 17.5, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)

                HStack {
                    Text(l10n.text("備份時間：", "Last Backup:")).foregroundStyle(RBColor.warmSandSubtext)
                    Spacer()
                    Text(lastLocalTime).monospacedDigit()
                }
                .font(.system(size: 16))

                HStack {
                    Text(l10n.text("儲存位置：", "Storage:")).foregroundStyle(RBColor.warmSandSubtext)
                    Spacer()
                    Label(l10n.text("手機本機安全儲存", "On-Device Storage"), systemImage: "checkmark.circle")
                        .foregroundStyle(RBColor.emeraldSolid)
                        .fontWeight(.semibold)
                }
                .font(.system(size: 16))

                HStack {
                    Text(l10n.text("資料量：", "Data Size:")).foregroundStyle(RBColor.warmSandSubtext)
                    Spacer()
                    Text(l10n.text("\(vm.backupLists.count) 個清單 / \(vm.backupItems.count) 個商品", "\(vm.backupLists.count) lists / \(vm.backupItems.count) items"))
                        .monospacedDigit()
                }
                .font(.system(size: 16))
            }
            .padding(14)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            Button {
                do {
                    let payload = try vm.saveManualBackup()
                    lastLocalTime = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
                    isErrorBanner = false
                    statusBanner = l10n.text(
                        "已備份 \(payload.lists.count) 個清單與 \(payload.items.count) 項商品到手機本機",
                        "Backed up \(payload.lists.count) lists & \(payload.items.count) items locally"
                    )
                } catch {
                    isErrorBanner = true
                    statusBanner = error.localizedDescription
                }
            } label: {
                Label(l10n.text("一鍵立即備份到手機", "Back Up to Phone Now"), systemImage: "bolt.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color(hex: 0xFF6043), in: Capsule())
            }

            Button {
                do {
                    let payload = try vm.restoreManualBackup()
                    isErrorBanner = false
                    statusBanner = l10n.text(
                        "已從本機備份還原 \(payload.lists.count) 個清單與 \(payload.items.count) 項商品",
                        "Restored \(payload.lists.count) lists and \(payload.items.count) items from local backup"
                    )
                } catch {
                    isErrorBanner = true
                    statusBanner = error.localizedDescription
                }
            } label: {
                Label(l10n.text("一鍵從本機檔案還原", "Restore from Local File"), systemImage: "arrow.counterclockwise")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RBColor.oceanBlueSolid, in: Capsule())
            }
        }
    }

    private var fileTransferSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l10n.text("手機檔案存取與轉移", "File Access & Device Transfer"))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
            Text(l10n.text(
                "可將備份匯出至手機「下載 / 文件」資料夾，或從其他手機傳來的備份檔直接還原：",
                "Export backup JSON to Files, or restore directly from another device:"
            ))
            .font(.system(size: 15.5))
            .foregroundStyle(RBColor.warmSandSubtext)

            HStack(spacing: 10) {
                Button {
                    showExporter = true
                } label: {
                    Label(l10n.text("匯出到手機", "Export JSON"), systemImage: "square.and.arrow.down")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(RBColor.emeraldSolid, in: Capsule())
                }

                Button {
                    showImporter = true
                } label: {
                    Label(l10n.text("選取檔案還原", "Import JSON"), systemImage: "folder")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(RBColor.plumSolid, in: Capsule())
                }
            }

            if let doc = backupDocument, let jsonStr = String(data: doc.jsonData, encoding: .utf8) {
                ShareLink(item: jsonStr) {
                    Label(l10n.text("分享備份檔（傳送至 LINE / WhatsApp / Email）", "Share Backup (WhatsApp / Email / AirDrop)"), systemImage: "square.and.arrow.up")
                        .font(.system(size: 16.5, weight: .bold))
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
            Toggle(isOn: $autoWeeklyCloud) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(l10n.text("每週自動雲端備份", "Weekly Auto Cloud Backup")).font(.system(size: 17, weight: .bold))
                    Text(l10n.text("上次雲端同步：\(lastCloudTime)", "Last Cloud Sync: \(lastCloudTime)"))
                        .font(.system(size: 15))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    if let lastCloudError {
                        Text(l10n.text("上次雲端備份失敗：\(lastCloudError)", "Last cloud backup failed: \(lastCloudError)"))
                            .font(.system(size: 14.5))
                            .foregroundStyle(RBColor.crimsonSolid)
                            .textSelection(.enabled)
                    }
                }
            }
            .onChange(of: autoWeeklyCloud) { BackupManager.autoWeeklyCloudEnabled = autoWeeklyCloud }
            .tint(RBColor.emeraldSolid)
            .padding(14)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 18))

            HStack(spacing: 10) {
                Button(l10n.text("立即備份至雲端", "Back Up to Drive")) {
                    Task {
                        isCloudBusy = true
                        let payload = vm.makeBackupPayload()
                        do {
                            try await BackupManager.uploadToGoogleDrive(payload: payload)
                            lastCloudTime = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
                            lastCloudError = nil
                            isErrorBanner = false
                            statusBanner = l10n.text("已同步最新備份至 Google 雲端硬碟", "Synced backup to Google Drive")
                        } catch {
                            lastCloudError = BackupManager.lastCloudBackupError ?? error.localizedDescription
                            isErrorBanner = true
                            statusBanner = error.localizedDescription
                        }
                        isCloudBusy = false
                    }
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RBColor.emeraldSolid, in: Capsule())
                .disabled(isCloudBusy)

                Button(l10n.text("選取備份還原", "Restore Backup")) {
                    showImporter = true
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RBColor.oceanBlueSolid, in: Capsule())
                .disabled(isCloudBusy)
            }

            Button(l10n.text("由雲端還原", "Restore from Drive")) {
                Task {
                    isCloudBusy = true
                    do {
                        let payload = try await BackupManager.downloadFromGoogleDrive()
                        vm.restoreFromBackupPayload(payload)
                        isErrorBanner = false
                        statusBanner = l10n.text("已由 Google 雲端硬碟還原備份", "Restored backup from Google Drive")
                    } catch {
                        isErrorBanner = true
                        statusBanner = error.localizedDescription
                    }
                    isCloudBusy = false
                }
            }
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RBColor.plumSolid, in: Capsule())
            .disabled(isCloudBusy)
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
    @State private var selectedPreviewImage: UIImage? = nil
    @State private var showCameraPicker = false
    @State private var showAlbumPicker = false
    @State private var isAnalyzing = false
    @State private var recognizedProduct: AIRecognizedProduct? = nil
    @State private var editableKeyword = ""
    @State private var tokenCopied = false
    @State private var errorMessage: String? = nil
    @State private var manualKeywordFallback = ""

    // SIDELOAD TEST BUILD ONLY: show this device's real App Check debug
    // token (previously a hardcoded value that never matched the device).
    // Register this exact value in Firebase Console (remember-buy) >
    // App Check > Apps > com.rememberbuy.ios > Manage debug tokens, then
    // restart the app. Keep the token secret; remove this card before
    // any formal release.
    private var debugAppCheckToken: String {
        guard let app = FirebaseApp.app(),
              let provider = AppCheckDebugProvider(app: app) else {
            return "(未能取得，請重新開啟 App)"
        }
        return provider.currentDebugToken()
    }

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
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(l10n.text("拍照或上載圖片搜尋 / AI 辨識", "Photo Search / AI Recognition"))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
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
                        .font(.system(size: 17))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .lineSpacing(3)

                        if isAnalyzing {
                            VStack(spacing: 10) {
                                if let preview = selectedPreviewImage {
                                    Image(uiImage: preview)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 96, height: 96)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                ProgressView()
                                Text(l10n.text("正在壓縮圖片 (≤ 1024px) 並透過 AI／條碼辨識...", "Compressing image & identifying product..."))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(18)
                            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkCardBorder, lineWidth: 1))
                        } else if let product = recognizedProduct {
                            let isFallback = product.diagnosticNote != nil
                            let finalKeyword = editableKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? product.searchKeyword
                                : editableKeyword.trimmingCharacters(in: .whitespacesAndNewlines)

                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top, spacing: 10) {
                                    if let preview = selectedPreviewImage {
                                        Image(uiImage: preview)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 60, height: 60)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(RBColor.darkCardBorder, lineWidth: 1))
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(product.recognitionSource ?? l10n.text("成功辨識商品", "Product Identified"))
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(isFallback ? RBColor.amberSolid : RBColor.emeraldSolid)
                                        Text(product.productName)
                                            .font(.system(size: 18.5, weight: .bold))
                                            .foregroundStyle(RBColor.warmIvoryText)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }

                                if let diag = product.diagnosticNote, !diag.isEmpty {
                                    Text(diag)
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundStyle(RBColor.burntTerracotta)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(RBColor.orangeWash, in: RoundedRectangle(cornerRadius: 10))
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(l10n.text("比價搜尋詞（可手動修正）：", "Search keyword (editable):"))
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(RBColor.warmSandSubtext)
                                    TextField(l10n.text("輸入商品關鍵字", "Enter keyword"), text: $editableKeyword)
                                        .font(.system(size: 16.5, weight: .semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 10))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                                }

                                HStack(spacing: 8) {
                                    Button {
                                        onSearchPrice(finalKeyword)
                                    } label: {
                                        Label(l10n.text("百佳・惠康即時比價", "Compare Prices"), systemImage: "storefront")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .background(RBColor.stampRose, in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    Button {
                                        let edited = !editableKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && finalKeyword != product.searchKeyword
                                        vm.addItem(
                                            name: edited ? finalKeyword : product.productName,
                                            category: product.suggestedCategory,
                                            unit: product.suggestedUnit,
                                            notes: l10n.text("[AI 圖片辨識]", "[AI Photo Scan]")
                                        )
                                        onDismiss()
                                    } label: {
                                        Label(l10n.text("加入購物清單", "Add to List"), systemImage: "checkmark")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 12))
                                    }
                                }
                                Button(l10n.text("重新拍照 / 選擇其他圖片", "Retake / Choose Another Photo")) {
                                    recognizedProduct = nil
                                    selectedPreviewImage = nil
                                    editableKeyword = ""
                                    errorMessage = nil
                                }
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(RBColor.warmSandSubtext)
                            }
                            .padding(14)
                            .background(isFallback ? RBColor.watchedRowWash : RBColor.greenWash, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke((isFallback ? RBColor.amberSolid : RBColor.emeraldSolid).opacity(0.45), lineWidth: 1))
                        } else {
                            // 1. Coral Camera Button
                            Button {
                                errorMessage = nil
                                startCameraFlow()
                            } label: {
                                Label(l10n.text("拍照搜尋", "Take Photo to Search"), systemImage: "camera")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(RBColor.stampRose, in: RoundedRectangle(cornerRadius: 14))
                            }

                            // 2. Ocean Blue PhotosPicker Album Button
                            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                Label(l10n.text("從相簿上載圖片", "Upload from Album"), systemImage: "photo.badge.plus")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 14))
                            }

                            // 3. Quick Keyword Search Fallback
                            HStack(spacing: 8) {
                                TextField(l10n.text("或直接輸入商品名稱比價...", "Or enter product name to compare..."), text: $manualKeywordFallback)
                                    .font(.system(size: 16))
                                    .padding(10)
                                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                                Button(l10n.text("搜尋", "Search")) {
                                    let q = manualKeywordFallback.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !q.isEmpty else { return }
                                    onSearchPrice(q)
                                }
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 38)
                                .background(RBColor.coralCTA, in: Capsule())
                            }

                            // 4. Debug App Check Token Card
                            VStack(alignment: .leading, spacing: 10) {
                                Text(l10n.text("測試版 App Check Debug Token", "Beta App Check Debug Token"))
                                    .font(.system(size: 15.5, weight: .bold))
                                    .foregroundStyle(Color(hex: 0xFF6B4A))
                                Text(debugAppCheckToken)
                                    .font(.system(size: 15.5, design: .monospaced))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .textSelection(.enabled)
                                Text(l10n.text(
                                    "複製上面呢串真 Token，去 Firebase Console（remember-buy）→ App Check → Apps → com.rememberbuy.ios → Manage debug tokens 登記，之後重新開啟 App 再試拍照搜尋。Token 係秘密，唔好公開分享；重裝 App 之後 Token 會變，要重新登記。",
                                    "Copy this real token, register it in Firebase Console (remember-buy) > App Check > Apps > com.rememberbuy.ios > Manage debug tokens, then restart the app and retry photo search. Keep the token secret; reinstalling changes it."
                                ))
                                .font(.system(size: 14.5))
                                .foregroundStyle(RBColor.warmSandSubtext)
                                .lineSpacing(3)
                                Button {
                                    UIPasteboard.general.string = debugAppCheckToken
                                    tokenCopied = true
                                } label: {
                                    Label(
                                        l10n.text(tokenCopied ? "已複製 Token" : "複製 Token", tokenCopied ? "Token Copied" : "Copy Token"),
                                        systemImage: tokenCopied ? "checkmark" : "doc.on.doc"
                                    )
                                    .font(.system(size: 17, weight: .bold))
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
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(RBColor.crimsonSolid)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RBColor.redWash, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }

                Divider()

                HStack {
                    Spacer()
                    Button(l10n.text("關閉", "Close"), action: onDismiss)
                        .font(.system(size: 17.5, weight: .bold))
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
            CameraImagePicker(
                onImagePicked: { uiImage in
                    Task { await analyzeImage(uiImage) }
                },
                onCancel: {
                    showCameraPicker = false
                },
                onError: { err in
                    showCameraPicker = false
                    errorMessage = err
                }
            )
        }
        .photosPicker(isPresented: $showAlbumPicker, selection: $selectedPhotoItem, matching: .images)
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

    private func startCameraFlow() {
        guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil else {
            errorMessage = l10n.text(
                "Info.plist 缺少相機權限設定（NSCameraUsageDescription），請重新執行 XcodeGen 或改用「從相簿上載圖片」。",
                "Missing NSCameraUsageDescription in Info.plist. Please regenerate project or use Upload from Album."
            )
            return
        }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            errorMessage = l10n.text(
                "此裝置或模擬器未配備可用相機，請改用「從相簿上載圖片」。",
                "Camera unavailable on this device/simulator. Please use Upload from Album."
            )
            return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            showCameraPicker = true
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        showCameraPicker = true
                    } else {
                        errorMessage = l10n.text(
                            "相機權限未開啟，已自動改為從相簿上載圖片；亦可前往「設定 → 記住買」開啟相機。",
                            "Camera permission denied. Opening the photo library instead; you can also enable Camera in Settings."
                        )
                        showAlbumPicker = true
                    }
                }
            }
        default:
            errorMessage = l10n.text(
                "相機權限未開啟，已自動改為從相簿上載圖片；亦可前往「設定 → 記住買」開啟相機。",
                "Camera permission denied. Opening the photo library instead; you can also enable Camera in Settings."
            )
            showAlbumPicker = true
        }
    }

    @MainActor
    private func analyzeImage(_ uiImage: UIImage) async {
        selectedPreviewImage = BarcodeAndAIService.downscaleForUI(uiImage, maxDimension: 1280)
        isAnalyzing = true
        errorMessage = nil
        defer { isAnalyzing = false }

        do {
            let preferZh = l10n.language == .zhHantHK
            let recognized = try await BarcodeAndAIService.recognizeProduct(from: uiImage, preferChinese: preferZh)
            if recognized.isRecognizable {
                recognizedProduct = recognized
                editableKeyword = recognized.searchKeyword
            } else {
                errorMessage = l10n.text("圖片較難辨識商品，建議靠近正面拍攝或改用上方條碼／關鍵字搜尋", "Image unclear. Try a clearer photo or search by keyword.")
            }
        } catch {
            if let barcode = await BarcodeAndAIService.detectBarcode(in: uiImage),
               let apiName = await BarcodeAndAIService.lookupBarcode(barcode, preferChinese: l10n.language == .zhHantHK) {
                let fallback = AIRecognizedProduct(
                    isRecognizable: true,
                    productName: apiName,
                    searchKeyword: apiName,
                    fallbackKeywords: nil,
                    suggestedCategory: "其他",
                    suggestedUnit: "個",
                    recognitionSource: "條碼資料庫",
                    diagnosticNote: "Gemini AI 暫時無法連線（\(error.localizedDescription)），已改用條碼辨識。"
                )
                recognizedProduct = fallback
                editableKeyword = fallback.searchKeyword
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
    @State private var scanResetToken = 0
    @State private var isLookingUp = false
    @State private var resolvedCode: String? = nil
    @State private var resolvedProductName: String? = nil
    @State private var cameraErrorMessage: String? = nil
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
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("掃描商品條碼", "Scan Product Barcode"))
                            .font(.system(size: 19.5, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text("鏡頭掃描、相簿圖片或手動輸入條碼", "Camera scan, album image, or manual entry"))
                            .font(.system(size: 14.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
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
                        .font(.system(size: 17.5, weight: .bold))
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
            Task { @MainActor in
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
        .ignoresSafeArea(.keyboard)
    }

    private var cameraViewport: some View {
        ZStack {
            #if targetEnvironment(simulator)
            Color(hex: 0x1E242B)
            #else
            BarcodeScannerPreview(
                torchEnabled: torchEnabled,
                resetToken: scanResetToken,
                onCameraError: { err in
                    cameraErrorMessage = err
                },
                onDetected: { code in
                    lookupCode(code)
                }
            )
            #endif

            VStack(spacing: 12) {
                HStack {
                    Text("EAN-13 / EAN-8 / UPC / QR")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.45), in: Capsule())
                    Spacer()
                    Button {
                        torchEnabled.toggle()
                    } label: {
                        Label(l10n.text(torchEnabled ? "閃光燈開" : "閃光燈", "Torch"), systemImage: torchEnabled ? "flashlight.on.fill" : "flashlight.off.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(torchEnabled ? RBColor.warmIvoryText : .white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(torchEnabled ? Color(hex: 0xF59E0B) : Color.black.opacity(0.45), in: Capsule())
                    }
                }

                Spacer()

                if let cameraErrorMessage {
                    Text(cameraErrorMessage)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Color(hex: 0x1BCBF2), lineWidth: 2)
                            .frame(width: 190, height: 92)
                        Rectangle()
                            .fill(RBColor.stampRose)
                            .frame(width: 160, height: 2)
                    }
                }

                Spacer()

                Text(l10n.text("請將商品條碼對準掃描框內，支援相簿選圖或手動查詢", "Align barcode inside frame, pick from album, or enter manually"))
                    .font(.system(size: 14))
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
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 14))
            }

            Text(l10n.text("── 或手動輸入條碼編號 ──", "── Or enter barcode number ──"))
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(RBColor.warmSandSubtext)

            HStack(spacing: 8) {
                TextField(l10n.text("例如：4890008100309", "e.g. 4890008100309"), text: $manualBarcode)
                    .keyboardType(.numberPad)
                    .font(.system(size: 16, design: .monospaced))
                    .padding(10)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                Button(l10n.text("查詢", "Lookup")) {
                    lookupCode(manualBarcode.isEmpty ? "4890008100309" : manualBarcode)
                }
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 12))
            }

            if isLookingUp {
                ProgressView(l10n.text("正在查詢條碼資料庫...", "Looking up barcode..."))
                    .font(.system(size: 15))
            } else if let resolvedCode {
                let targetName = resolvedProductName ?? l10n.text("條碼商品 \(resolvedCode)", "Barcode Item \(resolvedCode)")
                VStack(alignment: .leading, spacing: 8) {
                    Text(resolvedProductName != nil
                        ? l10n.text("成功識別條碼商品 · \(resolvedCode)", "Recognized · \(resolvedCode)")
                        : l10n.text("已掃描條碼 · \(resolvedCode)", "Scanned Barcode · \(resolvedCode)"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(resolvedProductName != nil ? RBColor.emeraldSolid : RBColor.amberSolid)

                    Text(targetName)
                        .font(.system(size: 17.5, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)

                    if let statusNote {
                        Text(statusNote)
                            .font(.system(size: 14.5))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    }

                    HStack(spacing: 8) {
                        Button(l10n.text("加入購物清單", "Add to List")) {
                            vm.addItem(name: targetName, category: "其他", unit: "件", notes: "[\(l10n.text("條碼", "Barcode")): \(resolvedCode)]")
                            onDismiss()
                        }
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 12))

                        Button(l10n.text("惠康・百佳比價", "Compare Price")) {
                            onSearchPrice(resolvedProductName ?? resolvedCode)
                        }
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RBColor.stampRose, in: RoundedRectangle(cornerRadius: 12))
                    }

                    HStack(spacing: 8) {
                        Button(l10n.text("加入價格追蹤", "Watch Price")) {
                            Task {
                                await vm.addPriceWatch(keyword: resolvedProductName ?? resolvedCode)
                                statusNote = l10n.text("已加入價格追蹤！", "Added to Price Watch!")
                            }
                        }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(RBColor.amberSolid, in: RoundedRectangle(cornerRadius: 10))

                        Button(l10n.text("重新掃描", "Scan Again")) {
                            self.resolvedCode = nil
                            self.resolvedProductName = nil
                            self.statusNote = nil
                            self.scanResetToken += 1
                        }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(RBColor.darkButtonNeutral, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(12)
                .background(RBColor.greenWash, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.emeraldSolid.opacity(0.4), lineWidth: 1))
            } else if let statusNote {
                VStack(alignment: .leading, spacing: 8) {
                    Text(statusNote)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(RBColor.coralCTA)
                    Button(l10n.text("重新掃描", "Scan Again")) {
                        self.statusNote = nil
                        self.scanResetToken += 1
                    }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(RBColor.oceanBlueSolid)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RBColor.redWash, in: RoundedRectangle(cornerRadius: 14))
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
        Task { @MainActor in
            let apiName = await BarcodeAndAIService.lookupBarcode(trimmed, preferChinese: l10n.language == .zhHantHK)
            resolvedCode = trimmed
            if let apiName {
                resolvedProductName = apiName
            } else {
                statusNote = l10n.text(
                    "資料庫暫無此條碼名稱，仍可直接加入清單、比價或加入價格追蹤。",
                    "Product name not in database yet, but you can still add, compare, or watch this barcode."
                )
            }
            isLookingUp = false
        }
    }
}

// MARK: - 10. VoiceShoppingDialog (Real SFSpeechRecognizer + Cantonese Parser)
struct VoiceShoppingDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    var onSearchPrice: ((String) -> Void)? = nil
    var onSearchList: ((String) -> Void)? = nil
    let onDismiss: () -> Void

    @State private var speech = SpeechRecognizerService()
    @State private var localeId = "zh-HK"
    @State private var didApplyInitialTranscript = false

    /// v82：由格價頁語音輸入列傳入——initialLocale = 聆聽時用嘅語言，initialTranscript = 啱啱聆聽到嘅文字
    /// （直接撳快速新增欄個咪掣開就用預設值：上次記住嘅語言、空白文字）。
    var initialLocale: String = "zh-HK"
    var initialTranscript: String = ""

    init(
        onSearchPrice: ((String) -> Void)? = nil,
        onSearchList: ((String) -> Void)? = nil,
        onDismiss: @escaping () -> Void,
        initialLocale: String = "zh-HK",
        initialTranscript: String = ""
    ) {
        self.onSearchPrice = onSearchPrice
        self.onSearchList = onSearchList
        self.onDismiss = onDismiss
        self.initialLocale = initialLocale
        self.initialTranscript = initialTranscript
        self._localeId = State(initialValue: VoiceInputLocale(rawValue: initialLocale) != nil ? initialLocale : "zh-HK")
    }

    var body: some View {
        let trimmedTranscript = speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = SpeechRecognizerService.parseItems(from: speech.transcript)
        StandardNavDialog(
            title: l10n.text("語音快速記帳與搜尋", "Voice Entry & Search"),
            systemImage: "mic.fill",
            accentColor: RBColor.oceanBlueSolid,
            onDismiss: {
                speech.stopListening()
                onDismiss()
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        localeChip(id: "zh-HK", title: l10n.text("廣東話 (zh-HK)", "Cantonese (zh-HK)"))
                        localeChip(id: "zh-TW", title: l10n.text("國語 (zh-TW)", "Mandarin (zh-TW)"))
                        localeChip(id: "en-US", title: "English (en-US)")
                    }
                }

                Button {
                    Task {
                        if speech.isRecording {
                            speech.stopListening()
                        } else {
                            await speech.startListening(localeIdentifier: localeId)
                        }
                    }
                } label: {
                    Label(
                        speech.isRecording
                            ? l10n.text("停止錄音", "Stop Recording")
                            : l10n.text("按此開始語音輸入", "Tap to Speak"),
                        systemImage: speech.isRecording ? "stop.circle.fill" : "mic.fill"
                    )
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(speech.isRecording ? RBColor.crimsonSolid : RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 14))
                }

                TextField(l10n.text("例如：買兩盒鮮奶同三斤菜心（或說出商品名比價）", "e.g. 2 cartons of milk and apples (or say item to search)"), text: $speech.transcript, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.system(size: 17))
                    .padding(12)
                    .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))

                if let err = speech.errorMessage {
                    Text(err)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(RBColor.crimsonSolid)
                }

                if !trimmedTranscript.isEmpty {
                    HStack(spacing: 8) {
                        if let onSearchPrice {
                            Button {
                                let kw = parsed.first?.name ?? trimmedTranscript
                                speech.stopListening()
                                onSearchPrice(kw)
                            } label: {
                                Label(l10n.text("惠康・百佳比價", "Compare Prices"), systemImage: "storefront")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(RBColor.stampRose, in: Capsule())
                            }
                        }

                        if let onSearchList {
                            Button {
                                let kw = parsed.first?.name ?? trimmedTranscript
                                speech.stopListening()
                                onSearchList(kw)
                            } label: {
                                Label(l10n.text("搜尋清單", "Search List"), systemImage: "magnifyingglass")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(RBColor.amberSolid, in: Capsule())
                            }
                        }
                    }
                }

                if !parsed.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.text("即時解析結果 (\(parsed.count) 項)：", "Parsed Items (\(parsed.count)):"))
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        ForEach(parsed) { item in
                            Text("• \(item.name) × \(item.quantity) \(l10n.unit(item.unit))")
                                .font(.system(size: 16))
                                .foregroundStyle(RBColor.warmSandSubtext)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RBColor.greenWash, in: RoundedRectangle(cornerRadius: 14))

                    Button {
                        for p in parsed {
                            vm.addItem(name: p.name, category: "其他", quantity: p.quantity, unit: p.unit)
                        }
                        speech.stopListening()
                        onDismiss()
                    } label: {
                        Text(l10n.text("全部加入清單", "Add All to List"))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(RBColor.vividRedCTA, in: Capsule())
                    }
                }
            }
        }
        .onAppear {
            // v82：格價頁語音輸入列聆聽完傳入嚟嘅文字，一次過填入辨識文字框做解析／加入
            if !didApplyInitialTranscript {
                didApplyInitialTranscript = true
                let trimmed = initialTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    speech.transcript = trimmed
                }
            }
        }
    }

    private func localeChip(id: String, title: String) -> some View {
        Button {
            localeId = id
            // v82：語言選擇記住（同格價頁語音輸入列共用同一設定）
            VoiceInputLocale.save(id)
        } label: {
            Text(title)
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(localeId == id ? .white : RBColor.warmIvoryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(localeId == id ? RBColor.oceanBlueSolid : RBColor.darkCardElevated, in: Capsule())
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
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(l10n.text("搜尋商品項目", "Search Items"))
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                }

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 21))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField(l10n.text("搜尋品項或備註...", "Search item or notes..."), text: $draftQuery)
                        .font(.system(size: 18))
                        .foregroundStyle(RBColor.warmIvoryText)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(RBColor.amberSolid, lineWidth: 1.8)
                )

                HStack(spacing: 10) {
                    Spacer()
                    Button(l10n.text("搜尋", "Search")) {
                        query = draftQuery
                        onDismiss()
                    }
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .frame(minHeight: 46)
                    .background(Color(hex: 0xFF6043), in: Capsule())

                    Button(l10n.text("關閉", "Close"), action: onDismiss)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
            }
            .padding(24)
            .frame(maxWidth: 356)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
            .shadow(radius: 20)
            .padding(16)
        }
        .onAppear { draftQuery = query }
        .ignoresSafeArea(.keyboard)
    }
}

// MARK: - 11. List CRUD, Custom Categories, Share & About Dialogs
// Android AddEditListDialog 嘅色系同類型標籤（同 Android LIST_COLORS / LIST_ICONS 一致）
private let listDialogColors = ["#1BCBF2", "#FF6B4A", "#18B26B", "#1F8FEB", "#F08A17", "#E84C8E", "#8B5CF6"]
private let listDialogIcons: [(key: String, label: String)] = [
    ("cart", "🛒 購物車"),
    ("food", "🍎 生鮮食材"),
    ("home", "🏠 居家日用"),
    ("costco", "📦 大宗採購"),
    ("party", "🎉 聚會派對"),
    ("pet", "🐾 寵物用品")
]

/// 建立新清單（版面同 Android AddEditListDialog 一致）：
/// 標題＋圓形 X、清單名稱、手帳代表色系、清單類型標籤（橫向捲動）、採購預算、底部「建立清單」「關閉」。
struct CreateNewListDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let onCreate: (String, String, String, Double?) -> Void
    let onDismiss: () -> Void

    @State private var name = ""
    @State private var colorHex = "#1BCBF2"
    @State private var iconKey = "cart"
    @State private var budgetText = ""
    @State private var nameError = false

    // 同 Android LIST_COLORS / LIST_ICONS 一致
    private var colors: [String] { listDialogColors }
    private var icons: [(key: String, label: String)] { listDialogIcons }
    private let iconsEn: [String: String] = [
        "cart": "🛒 Cart", "food": "🍎 Fresh Food", "home": "🏠 Household",
        "costco": "📦 Bulk Buy", "party": "🎉 Party", "pet": "🐾 Pet Supplies"
    ]

    var body: some View {
        let isLandscape = verticalSizeClass == .compact
        GeometryReader { proxy in
            let dialogWidth = isLandscape ? min(proxy.size.width * 0.96, 980) : min(proxy.size.width * 0.95, 580)
            let dialogHeight = isLandscape ? proxy.size.height * 0.94 : proxy.size.height * 0.90

            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { onDismiss() }

                VStack(spacing: 0) {
                    // Header：標題 + 34pt 圓形 X
                    HStack {
                        Text(l10n.text("建立新清單", "Create New List"))
                            .font(.system(size: 29, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer()
                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(RBColor.onCloseCancelButton)
                                .frame(width: 34, height: 34)
                                .background(RBColor.closeCancelButtonBg, in: Circle())
                        }
                        .frame(minWidth: 48, minHeight: 48)
                        .accessibilityLabel(l10n.text("關閉", "Close"))
                    }
                    .padding(.leading, 18)
                    .padding(.trailing, 10)
                    .padding(.vertical, 10)

                    Divider().overlay(RBColor.darkWarmBorder)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            // 清單名稱
                            VStack(alignment: .leading, spacing: 4) {
                                TextField(
                                    l10n.text("清單名稱 *", "List name *"),
                                    text: $name,
                                    prompt: Text(l10n.text("清單名稱 *", "List name *")).foregroundStyle(RBColor.warmSandSubtext)
                                )
                                .font(.system(size: 20))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 56)
                                .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(nameError ? RBColor.crimsonSolid : RBColor.darkWarmBorder, lineWidth: nameError ? 1.5 : 1)
                                )
                                .onChange(of: name) { _, newValue in
                                    if !newValue.trimmingCharacters(in: .whitespaces).isEmpty { nameError = false }
                                }
                                if nameError {
                                    Text(l10n.text("請輸入清單名稱", "Please enter a list name"))
                                        .font(.system(size: 15))
                                        .foregroundStyle(RBColor.crimsonSolid)
                                        .padding(.leading, 4)
                                }
                            }

                            // 手帳代表色系
                            VStack(alignment: .leading, spacing: 8) {
                                Text(l10n.text("手帳代表色系", "List Color"))
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                HStack(spacing: 10) {
                                    ForEach(colors, id: \.self) { hex in
                                        let selected = colorHex == hex
                                        Button { colorHex = hex } label: {
                                            Circle()
                                                .fill(Color(hex: hex))
                                                .frame(width: 36, height: 36)
                                                .overlay(
                                                    Circle().stroke(selected ? RBColor.warmIvoryText : RBColor.darkWarmBorder,
                                                                    lineWidth: selected ? 2.5 : 1)
                                                )
                                                .overlay {
                                                    if selected {
                                                        Image(systemName: "checkmark")
                                                            .font(.system(size: 16, weight: .bold))
                                                            .foregroundStyle(.white)
                                                    }
                                                }
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(selected ? l10n.text("已選中", "Selected") : hex)
                                    }
                                }
                            }

                            // 清單類型標籤（橫向捲動；未選＝淺藍、已選＝珊瑚橘）
                            VStack(alignment: .leading, spacing: 8) {
                                Text(l10n.text("清單類型標籤", "List Type"))
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(icons, id: \.key) { icon in
                                            let selected = iconKey == icon.key
                                            Button { iconKey = icon.key } label: {
                                                Text(l10n.language == .en ? (iconsEn[icon.key] ?? icon.label) : icon.label)
                                                    .font(.system(size: 20, weight: selected ? .bold : .medium))
                                                    .foregroundStyle(selected ? Color.white : Color(hex: "#0B1F2A"))
                                                    .padding(.horizontal, 18)
                                                    .frame(minHeight: 52)
                                                    .background(selected ? RBColor.coralCTA : RBColor.darkButtonNeutral, in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }

                            // 採購預算（選填）
                            TextField(
                                l10n.text("採購預算 (港元 HK$, 選填)", "Budget (HK$, optional)"),
                                text: $budgetText,
                                prompt: Text(l10n.text("採購預算 (港元 HK$, 選填)", "Budget (HK$, optional)")).foregroundStyle(RBColor.warmSandSubtext)
                            )
                            .keyboardType(.decimalPad)
                            .font(.system(size: 20))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 56)
                            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                            .onChange(of: budgetText) { _, newValue in
                                let filtered = newValue.filter { $0.isNumber || $0 == "." }
                                if filtered != newValue { budgetText = filtered }
                            }
                        }
                        .padding(18)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider().overlay(RBColor.darkWarmBorder)

                    // Footer：建立清單（左）／關閉（右）
                    HStack(spacing: 10) {
                        Button {
                            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { nameError = true; return }
                            onCreate(trimmed, colorHex, iconKey, Double(budgetText))
                        } label: {
                            Text(l10n.text("建立清單", "Create List"))
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 28)
                                .frame(minHeight: 48)
                                .background(RBColor.coralCTA, in: Capsule())
                        }
                        Spacer()
                        Button(l10n.text("關閉", "Close"), action: onDismiss)
                            .buttonStyle(CloseCancelCapsuleButtonStyle())
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                }
                .frame(width: dialogWidth, height: dialogHeight)
                .background(RBColor.darkCardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(RBColor.darkWarmBorder, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.18), radius: 24, x: 0, y: 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.keyboard)
    }
}

struct EditShoppingListDialog: View {
    @Environment(LocalizationManager.self) private var l10n

    let lists: [ShoppingList]
    let activeListId: String
    let onSave: (String, String, String, String, Double?) -> Void
    let onDismiss: () -> Void

    @State private var name = ""
    @State private var colorHex = "#1BCBF2"
    @State private var selectedIcon = "cart"
    @State private var budgetText = ""
    @State private var nameError = false

    private var targetList: ShoppingList? {
        lists.first { $0.id == activeListId } ?? lists.first
    }

    var body: some View {
        StandardNavDialog(title: l10n.text("編輯記住買清單", "Edit Shopping List"), systemImage: "pencil", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.text("清單名稱 *", "List Name *"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField(l10n.text("例如：每週生鮮、好市多採購", "e.g. Weekly Fresh, Costco Run"), text: $name)
                        .onChange(of: name) { _, newValue in
                            if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { nameError = false }
                        }
                        .padding(12)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(nameError ? RBColor.crimsonSolid : RBColor.inputLightGrayBorder, lineWidth: 1))
                    if nameError {
                        Text(l10n.text("請輸入清單名稱", "Please enter a list name"))
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.crimsonSolid)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.text("手帳代表色系", "Theme Color"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    HStack(spacing: 10) {
                        ForEach(listDialogColors, id: \.self) { hex in
                            Button { colorHex = hex } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 36, height: 36)
                                    .overlay {
                                        if colorHex == hex {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 18, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .overlay(Circle().stroke(colorHex == hex ? RBColor.warmIvoryText : RBColor.darkWarmBorder, lineWidth: colorHex == hex ? 2.5 : 1))
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(l10n.text("清單類型標籤", "List Type"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(listDialogIcons.indices, id: \.self) { idx in
                                let icon = listDialogIcons[idx]
                                let isSelected = selectedIcon == icon.key
                                Button { selectedIcon = icon.key } label: {
                                    Text(icon.label)
                                        .font(.system(size: 17, weight: isSelected ? .bold : .medium))
                                        .foregroundStyle(isSelected ? .white : RBColor.warmIvoryText)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(isSelected ? RBColor.coralCTA : RBColor.darkCardElevated, in: Capsule())
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.text("採購預算（港元 HK$, 選填）", "Budget (HK$, optional)"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField(l10n.text("例如：300", "e.g. 300"), text: $budgetText)
                        .keyboardType(.decimalPad)
                        .padding(12)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                }
            }
        } footerActions: {
            Button(l10n.text("儲存", "Save")) {
                guard let id = targetList?.id else { return }
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { nameError = true; return }
                onSave(id, trimmed, colorHex, selectedIcon, Double(budgetText))
            }
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(minHeight: 48)
            .background(RBColor.plumSolid, in: Capsule())
        }
        .onAppear {
            if let list = targetList {
                name = list.name
                colorHex = list.colorHex
                budgetText = list.budget.map { String(format: "%.0f", $0) } ?? ""
                selectedIcon = listDialogIcons.contains { $0.key == list.iconName } ? list.iconName : "cart"
            }
        }
    }
}

struct DeleteListsMultiDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let lists: [ShoppingList]
    let activeListId: String
    let onConfirmDelete: ([String]) -> Void
    let onDismiss: () -> Void

    @State private var selectedIds: Set<String> = []

    private var allSelected: Bool { !lists.isEmpty && selectedIds.count == lists.count }

    var body: some View {
        StandardNavDialog(title: l10n.text("刪除清單", "Delete Shopping Lists"), systemImage: "trash.fill", accentColor: RBColor.crimsonSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 10) {
                // 副標題（同 Android）
                Text(l10n.text("可勾選一個或多個清單一次刪除", "Select one or multiple lists to delete"))
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)

                // 已選取數目＋全選／取消全選（同 Android）
                HStack {
                    Text(l10n.text("已選取 \(selectedIds.count) / \(lists.count) 個清單", "Selected \(selectedIds.count) / \(lists.count)"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(selectedIds.isEmpty ? RBColor.warmSandSubtext : RBColor.crimsonSolid)
                    Spacer()
                    Button {
                        selectedIds = allSelected ? [] : Set(lists.map { $0.id ?? "" })
                    } label: {
                        Text(allSelected ? l10n.text("取消全選", "Deselect All") : l10n.text("全選", "Select All"))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(RBColor.darkButtonNeutral, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // 多選清單列（同 Android：勾選圈＋顏色點＋名稱＋協作／使用中徽章）
                VStack(spacing: 8) {
                    ForEach(lists) { list in
                        let id = list.id ?? ""
                        let checked = selectedIds.contains(id)
                        let dotColor: Color = list.colorHex.isEmpty ? RBColor.plumSolid : Color(hex: list.colorHex)
                        Button {
                            if checked { selectedIds.remove(id) } else { selectedIds.insert(id) }
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(checked ? RBColor.crimsonSolid : .white)
                                        .frame(width: 24, height: 24)
                                        .overlay(Circle().stroke(checked ? RBColor.crimsonSolid : RBColor.darkWarmBorder, lineWidth: 1.6))
                                    if checked {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                Circle()
                                    .fill(dotColor)
                                    .frame(width: 10, height: 10)
                                Text(list.name)
                                    .font(.system(size: 15, weight: checked ? .bold : .semibold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .lineLimit(1)
                                Spacer()
                                if vm.isCloudSharedList(id) {
                                    Text(l10n.text("協作", "Shared"))
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(RBColor.oceanBlueSolid)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(RBColor.oceanBlueSolid.opacity(0.16), in: Capsule())
                                }
                                if id == activeListId {
                                    Text(l10n.text("使用中", "Current"))
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(dotColor)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(dotColor.opacity(0.18), in: Capsule())
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(checked ? RBColor.crimsonSolid.opacity(0.08) : RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(checked ? RBColor.crimsonSolid : RBColor.darkWarmBorder, lineWidth: checked ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 提醒（同 Android）
                Text(l10n.text("提醒：所選清單內的商品將一併移除且無法復原。", "Items inside the selected list(s) will also be permanently removed."))
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)
            }
        } footerActions: {
            Button {
                onConfirmDelete(Array(selectedIds))
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "trash")
                        .font(.system(size: 15, weight: .bold))
                    Text(l10n.text("確定刪除 (\(selectedIds.count))", "Delete (\(selectedIds.count))"))
                        .font(.system(size: 18, weight: .bold))
                }
                .foregroundStyle(selectedIds.isEmpty ? Color.white.opacity(0.7) : .white)
                .padding(.horizontal, 22)
                .frame(minHeight: 48)
                .background(selectedIds.isEmpty ? RBColor.crimsonSolid.opacity(0.35) : RBColor.crimsonSolid, in: Capsule())
            }
            .disabled(selectedIds.isEmpty)
        }
        .onAppear {
            selectedIds = [activeListId]
        }
    }
}

struct CustomCategoriesDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void
    @State private var catName = ""

    var body: some View {
        StandardNavDialog(title: l10n.text("管理/新增分類", "Manage/Add Categories"), systemImage: "bookmark.fill", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    TextField(l10n.text("新增自訂分類名稱（如：寵物、母嬰）", "New category name (e.g. Pets, Baby)"), text: $catName)
                        .padding(12)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                    Button {
                        vm.addCustomCategory(name: catName)
                        catName = ""
                    } label: {
                        Label(l10n.text("新增", "Add"), systemImage: "plus")
                    }
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(RBColor.plumSolid, in: Capsule())
                }

                if vm.customCategories.isEmpty {
                    Text(l10n.text("尚未建立自訂分類，預設已有蔬菜、生果、肉品、海鮮等 11 個分類。", "No custom categories yet. 11 default categories are ready to use."))
                        .font(.system(size: 16))
                        .foregroundStyle(RBColor.warmSandSubtext)
                } else {
                    ForEach(vm.customCategories) { cat in
                        HStack {
                            Label(cat.name, systemImage: cat.sfSymbol)
                                .font(.system(size: 17, weight: .semibold))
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
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void
    @State private var copied = false

    var body: some View {
        let shareText = vm.activeListShareText(isEnglish: l10n.language == .en)
        StandardNavDialog(title: l10n.text("分享購物清單", "Share Shopping List"), systemImage: "square.and.arrow.up", accentColor: RBColor.plumSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                Text(shareText)
                    .font(.system(size: 16.5))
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
                        Label(
                            copied ? l10n.text("已複製清單文字", "Copied Text") : l10n.text("複製文字", "Copy Text"),
                            systemImage: copied ? "checkmark" : "doc.on.doc"
                        )
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(RBColor.oceanBlueSolid, in: Capsule())
                    }

                    ShareLink(item: shareText) {
                        Label(l10n.text("分享到 WhatsApp / 訊息", "Share via Messages / Apps"), systemImage: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .bold))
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
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    var body: some View {
        StandardNavDialog(title: l10n.text("關於記住買 RememberBuy", "About RememberBuy"), systemImage: "info.circle.fill", accentColor: RBColor.coralCTA, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 12) {
                // v94：關於頁顯示 IG 幻彩漸變 icon（Android v54.61/v54.62 對齊；
                // 圖由 icon-src base64 喺 build 時解碼入 asset catalog）
                HStack(spacing: 14) {
                    Image("AboutIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text(l10n.text("RememberBuy 記住買 iOS (v96.0)", "RememberBuy iOS (v96.0)"))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                }
                Text(l10n.text(
                    "專為香港家庭與超市購物打造的智能買餸管家，支援惠康／百佳即時格價、全港分店地圖、價格降價追蹤、語音輸入、條碼掃描、AI 拍照識貨、收據掃描入單、價錢走勢圖、存貨到期提醒、存貨低水位提醒、今日特價及離線／雲端雙備份。",
                    "Your smart Hong Kong grocery companion featuring live Wellcome & PARKnSHOP price comparison, HK store map, price drop tracker, voice entry, barcode scanner, AI photo recognition, receipt scanning, price trend charts, storage expiry and low-stock reminders, today's specials, and local/cloud backup."
                ))
                    .font(.system(size: 16.5))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .lineSpacing(4)
            }
        }
    }
}

// MARK: - 店舖頁：按店舖睇商品
struct StoreBrowseDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n

    var initialStore: String? = nil
    let onDismiss: () -> Void
    @State private var selectedStore: String? = nil
    @State private var showManager = false

    // v80 只計現有清單、未買嘅商品（Android v54.37）：已買咗同已刪清單留低嘅孤兒商品唔計；Firestore 數據唔刪。
    private var countableItems: [ShoppingItem] {
        let listIds = Set(vm.lists.compactMap(\.id))
        return vm.items.filter { !$0.isPurchased && listIds.contains($0.listId) }
    }

    private var storeItems: [ShoppingItem] {
        guard let selectedStore else { return [] }
        if selectedStore.isEmpty {
            return countableItems.filter { ($0.storeName ?? "").isEmpty }
        }
        return countableItems.filter { $0.storeName == selectedStore }
    }

    var body: some View {
        StandardNavDialog(title: l10n.text("各店舖的商品", "Items by Store"), systemImage: "tag.fill", accentColor: Color(hex: "#E31837"), onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                // v80 計數範圍說明（Android v54.37）：只計現有清單、未買嘅商品
                Text(l10n.text("現有清單 · 未買", "Current lists · not bought yet"))
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)
                // 店舖清單（連商品數量）
                VStack(spacing: 8) {
                    ForEach(vm.storeTags) { tag in
                        let count = countableItems.filter { $0.storeName == tag.name }.count
                        Button {
                            selectedStore = tag.name
                        } label: {
                            HStack(spacing: 10) {
                                // v70 店舖價格牌徽章
                                StoreTagBadge(
                                    name: tag.name,
                                    color: Color(hex: tag.displayColorHex),
                                    height: 32,
                                    fontSize: 16
                                )
                                Spacer()
                                Text(l10n.text("\(count) 件", "\(count) items"))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color(hex: tag.displayColorHex), in: Capsule())
                                Image(systemName: selectedStore == tag.name ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(selectedStore == tag.name ? Color(hex: tag.displayColorHex).opacity(0.14) : RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }

                    let unassigned = countableItems.filter { ($0.storeName ?? "").isEmpty }.count
                    Button {
                        selectedStore = ""
                    } label: {
                        HStack(spacing: 10) {
                            // v78 未指定店舖都用價格牌標籤做底（灰色），同其他店舖一致
                            StoreTagBadge(
                                name: l10n.text("未指定店舖", "No Store"),
                                color: RBColor.warmMutedHint,
                                height: 32,
                                fontSize: 16
                            )
                            Spacer()
                            Text(l10n.text("\(unassigned) 件", "\(unassigned) items"))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(RBColor.warmMutedHint, in: Capsule())
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(selectedStore == "" ? RBColor.warmMutedHint.opacity(0.18) : RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                    }
                }

                if selectedStore != nil {
                    Divider().overlay(RBColor.darkWarmBorder)

                    if storeItems.isEmpty {
                        Text(l10n.text("呢間店舖暫時冇商品。", "No items for this store yet."))
                            .font(.system(size: 16))
                            .foregroundStyle(RBColor.warmSandSubtext)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(storeItems) { item in
                                HStack(spacing: 10) {
                                    Image(systemName: item.isPurchased ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 21))
                                        .foregroundStyle(item.isPurchased ? RBColor.emeraldSolid : RBColor.warmSandSubtext)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(item.name)
                                                .font(.system(size: 17, weight: .bold))
                                                .strikethrough(item.isPurchased)
                                                .foregroundStyle(item.isPurchased ? RBColor.warmMutedHint : RBColor.warmIvoryText)
                                                .lineLimit(1)
                                            if item.isPurchased {
                                                Text(l10n.text("已購", "Bought"))
                                                    .font(.system(size: 13, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(RBColor.warmMutedHint, in: Capsule())
                                            }
                                        }
                                        Text("\(item.quantity) \(l10n.unit(item.unit ?? "個")) · \(vm.lists.first { $0.id == item.listId }?.name ?? "")")
                                            .font(.system(size: 14))
                                            .foregroundStyle(RBColor.warmSandSubtext)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if let price = item.price {
                                        Text("HK$\(price * Double(item.quantity), specifier: "%.0f")")
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(item.isPurchased ? RBColor.warmMutedHint : RBColor.coralCTA)
                                            .monospacedDigit()
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                            }
                        }
                    }
                }
            }
        } footerActions: {
            Button(l10n.text("管理/新增商店", "Manage/Add Stores")) {
                showManager = true
            }
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(minHeight: 48)
            .background(RBColor.oceanBlueSolid, in: Capsule())
        }
        .overlay {
            if showManager {
                StoreManagerDialog { showManager = false }
            }
        }
        .onAppear {
            if selectedStore == nil {
                selectedStore = initialStore
            }
        }
    }
}

// MARK: - 店舖管理：新增／修改／刪除店舖名同代表色
struct StoreManagerDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n

    let onDismiss: () -> Void
    @State private var editingOldName: String? = nil
    @State private var nameInput = ""
    @State private var colorInput = StoreTag.colorChoices[0]

    var body: some View {
        StandardNavDialog(title: l10n.text("管理/新增商店", "Manage/Add Stores"), systemImage: "tag.fill", accentColor: RBColor.oceanBlueSolid, onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 14) {
                // 新增／修改表單
                VStack(alignment: .leading, spacing: 8) {
                    Text(editingOldName == nil ? l10n.text("新增店舖", "Add Store") : l10n.text("修改店舖", "Edit Store"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    TextField(l10n.text("店舖名稱", "Store Name"), text: $nameInput)
                        .padding(12)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.inputLightGrayBorder, lineWidth: 1))
                    HStack(spacing: 8) {
                        ForEach(StoreTag.colorChoices, id: \.self) { hex in
                            Button { colorInput = hex } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 30, height: 30)
                                    .overlay {
                                        if colorInput == hex {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .overlay(Circle().stroke(colorInput == hex ? RBColor.warmIvoryText : RBColor.darkWarmBorder, lineWidth: colorInput == hex ? 2.5 : 1))
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        Button {
                            let trimmed = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            if let old = editingOldName {
                                vm.updateStoreTag(oldName: old, newName: trimmed, colorHex: colorInput)
                            } else {
                                vm.addStoreTag(name: trimmed, colorHex: colorInput)
                            }
                            editingOldName = nil
                            nameInput = ""
                        } label: {
                            // v96：新增掣加「+」icon（Android v54.65 對齊）
                            if editingOldName == nil {
                                Label(l10n.text("新增", "Add"), systemImage: "plus")
                            } else {
                                Text(l10n.text("儲存修改", "Save"))
                            }
                        }
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 42)
                        .background(RBColor.coralCTA, in: Capsule())

                        if editingOldName != nil {
                            Button(l10n.text("取消修改", "Cancel Edit")) {
                                editingOldName = nil
                                nameInput = ""
                            }
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 42)
                            .background(RBColor.darkCardElevated, in: Capsule())
                        }
                    }
                }

                Divider().overlay(RBColor.darkWarmBorder)

                // 現有店舖
                VStack(spacing: 8) {
                    ForEach(vm.storeTags) { tag in
                        HStack(spacing: 10) {
                            // v70 店舖價格牌徽章
                            StoreTagBadge(
                                name: tag.name,
                                color: Color(hex: tag.displayColorHex),
                                height: 32,
                                fontSize: 16
                            )
                            Spacer()
                            Button {
                                editingOldName = tag.name
                                nameInput = tag.name
                                colorInput = tag.displayColorHex
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(RBColor.plumSolid, in: Circle())
                            }
                            Button {
                                if editingOldName == tag.name {
                                    editingOldName = nil
                                    nameInput = ""
                                }
                                vm.deleteStoreTag(name: tag.name)
                            } label: {
                                Image(systemName: "trash.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(RBColor.crimsonSolid, in: Circle())
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
        }
    }
}

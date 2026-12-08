import SwiftUI

/// v69 存貨低水位頁（由 Android v54.22 移植）：由主頁淺藍色
/// 「存貨低水位」橫幅撳入。頂部「自動加入購物清單」開關；所有存貨
/// 低水位排先並淺藍底突出，每行顯示剩餘數量、提醒水平 stepper
/// （預設 1，0–99），低水位行有綠色「加入清單」掣（加完變 ✓）。
struct LowStockDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    /// 今次開頁已經手動加入清單嘅存貨 id（掣變 ✓，防重複加入）
    @State private var addedIds: Set<String> = []

    private var sortedItems: [StorageItem] {
        vm.storageItems.sorted { a, b in
            let aLow = vm.isLowStock(a)
            let bLow = vm.isLowStock(b)
            if aLow != bLow { return aLow }
            if aLow && bLow { return a.quantity < b.quantity }
            return a.name < b.name
        }
    }

    var body: some View {
        StandardNavDialog(
            title: l10n.text("存貨低水位", "Low Stock"),
            systemImage: "tray.full.fill",
            accentColor: RBColor.oceanBlueSolid,
            onDismiss: onDismiss
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(
                    get: { vm.lowStockSettings.autoAdd },
                    set: { vm.setLowStockAutoAdd($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text("自動加入購物清單", "Auto-add to shopping list"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        Text(l10n.text(
                            "存貨跌到提醒水平時自動加入目前清單（每個低水位只加一次）",
                            "Adds to the current list when stock hits the reminder level (once per low episode)"
                        ))
                        .font(.system(size: 13))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    }
                }
                .tint(RBColor.oceanBlueSolid)

                if sortedItems.isEmpty {
                    Text(l10n.text("暫時冇存貨。", "No storage items yet."))
                        .font(.system(size: 16))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }

                ForEach(sortedItems) { storage in
                    storageRow(storage)
                }
            }
        }
    }

    private func storageRow(_ storage: StorageItem) -> some View {
        let isLow = vm.isLowStock(storage)
        let level = vm.lowStockLevel(for: storage)
        let alreadyAdded = storage.id.map { addedIds.contains($0) } ?? false
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(storage.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .lineLimit(1)
                    Text(l10n.text(
                        "剩 \(storage.quantity)\(storage.unit ?? "")",
                        "\(storage.quantity) \(storage.unit ?? "") left"
                    ))
                    .font(.system(size: 14, weight: isLow ? .bold : .regular))
                    .foregroundStyle(isLow ? RBColor.oceanBlueSolid : RBColor.warmSandSubtext)
                }
                Spacer()
                if isLow {
                    Button {
                        vm.addLowStockItemToList(storage)
                        if let itemId = storage.id { addedIds.insert(itemId) }
                    } label: {
                        Label(
                            alreadyAdded
                                ? l10n.text("已加入", "Added")
                                : l10n.text("加入清單", "Add to List"),
                            systemImage: alreadyAdded ? "checkmark" : "plus"
                        )
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(alreadyAdded ? RBColor.warmSandSubtext : Color.green, in: Capsule())
                    }
                    .disabled(alreadyAdded)
                }
            }

            HStack(spacing: 10) {
                Text(l10n.text("提醒水平", "Reminder level"))
                    .font(.system(size: 14))
                    .foregroundStyle(RBColor.warmSandSubtext)
                Spacer()
                Stepper(
                    value: Binding(
                        get: { level },
                        set: { vm.setLowStockLevel(itemId: storage.id, level: $0) }
                    ),
                    in: 0...99
                ) {
                    Text("\(level)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .monospacedDigit()
                }
                .fixedSize()
            }
        }
        .padding(12)
        .background(
            isLow ? RBColor.oceanBlueSolid.opacity(0.12) : RBColor.darkCardElevated.opacity(0.5),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isLow ? RBColor.oceanBlueSolid.opacity(0.5) : RBColor.darkWarmBorder, lineWidth: 1)
        )
    }
}

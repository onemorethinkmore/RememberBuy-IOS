import SwiftUI

/// 到期清單來源：購物清單商品／存放商品。
enum ExpirySource {
    case list
    case storage
}

/// 到期清單一列：已過期（daysLeft < 0）或即將到期（0...3 日）。
struct ExpiryListEntry: Identifiable {
    let name: String
    let expiryMillis: Int64
    let daysLeft: Int
    let source: ExpirySource
    var shoppingItem: ShoppingItem? = nil
    var storageItem: StorageItem? = nil

    var id: String {
        "\(source == .list ? "list" : "storage")-\(shoppingItem?.id ?? storageItem?.id ?? name)-\(expiryMillis)"
    }
}

/// v68 到期清單（由 Android v54.20 移植）：由主頁「就快到期」橫幅撳入。
/// 分「已過期」同「即將到期」兩組；撳一行會開返嗰件商品嘅編輯畫面。
struct ExpiryListDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let entries: [ExpiryListEntry]
    var onEditShoppingItem: (ShoppingItem) -> Void = { _ in }
    var onEditStorageItem: (StorageItem) -> Void = { _ in }
    let onDismiss: () -> Void

    private var expired: [ExpiryListEntry] {
        entries.filter { $0.daysLeft < 0 }.sorted { $0.daysLeft < $1.daysLeft }
    }

    private var soon: [ExpiryListEntry] {
        entries.filter { $0.daysLeft >= 0 }.sorted { $0.daysLeft < $1.daysLeft }
    }

    var body: some View {
        StandardNavDialog(
            title: l10n.text("到期清單", "Expiry List"),
            systemImage: "clock.fill",
            accentColor: RBColor.amberSolid,
            onDismiss: onDismiss
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if entries.isEmpty {
                    Text(l10n.text("暫時冇就快到期嘅商品。", "Nothing expiring soon."))
                        .font(.system(size: 16))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
                if !expired.isEmpty {
                    section(title: l10n.text("已過期", "Expired"), entries: expired)
                }
                if !soon.isEmpty {
                    section(title: l10n.text("即將到期", "Expiring soon"), entries: soon)
                }
            }
        }
    }

    private func section(title: String, entries: [ExpiryListEntry]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
            ForEach(entries) { entry in
                entryRow(entry)
            }
        }
    }

    private func entryRow(_ entry: ExpiryListEntry) -> some View {
        let isExpired = entry.daysLeft < 0
        let statusColor = isExpired ? RBColor.crimsonSolid : RBColor.amberSolid
        return Button {
            if let item = entry.shoppingItem {
                onEditShoppingItem(item)
            } else if let item = entry.storageItem {
                onEditStorageItem(item)
            }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(statusColor).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        Text(daysLabel(entry.daysLeft))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(statusColor)
                        Text(expiryDateText(entry.expiryMillis))
                            .font(.system(size: 14))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .monospacedDigit()
                    }
                }
                Spacer()
                Text(entry.source == .list
                    ? l10n.text("清單", "List")
                    : l10n.text("存貨", "Storage"))
                    .font(.system(size: 13))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(hex: "#FFF1E8"), in: RoundedRectangle(cornerRadius: 8))
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(RBColor.warmSandSubtext)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func daysLabel(_ days: Int) -> String {
        if days < 0 {
            return l10n.text("已過期 \(-days) 天", "Expired \(-days)d ago")
        }
        if days == 0 {
            return l10n.text("今日到期", "Due today")
        }
        return l10n.text("剩 \(days) 天", "\(days)d left")
    }
}

/// 到期日 MM/dd 文字。
func expiryDateText(_ expiryMillis: Int64) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "MM/dd"
    return formatter.string(from: Date(timeIntervalSince1970: Double(expiryMillis) / 1000))
}

/// 存放商品行用嘅到期標籤：例如「剩 3 天 (12/25)」／「已過期 (12/20)」。
func storageExpiryLabel(expiryMillis: Int64, isEnglish: Bool) -> String {
    let days = StorageExpiryStore.daysUntilExpiry(expiryMillis: expiryMillis)
    let dateText = expiryDateText(expiryMillis)
    if days < 0 {
        return isEnglish ? "Expired \(-days)d ago (\(dateText))" : "已過期 \(-days) 天 (\(dateText))"
    }
    if days == 0 {
        return isEnglish ? "Due today (\(dateText))" : "今日到期 (\(dateText))"
    }
    if days <= 3 {
        return isEnglish ? "\(days)d left (\(dateText))" : "剩 \(days) 天 (\(dateText))"
    }
    return "(\(dateText))"
}

/// 存放商品行用嘅到期顏色：過期紅／3 日內橙／其餘灰。
func storageExpiryColor(expiryMillis: Int64) -> Color {
    let days = StorageExpiryStore.daysUntilExpiry(expiryMillis: expiryMillis)
    if days < 0 { return RBColor.crimsonSolid }
    if days <= 3 { return RBColor.amberSolid }
    return RBColor.warmSandSubtext
}

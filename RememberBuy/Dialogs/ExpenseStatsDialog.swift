import SwiftUI

/// v74 每月開支統計（v78 改全屏頁面，唔再係彈窗；v85 改為 NavigationStack push 獨立新頁／新視窗，唔再用 fullScreenCover 冚住主頁；v86 改為浮動細視窗，後面主頁見得到——Android v54.43 對齊）（由 Android v54.29 移植）：數據嚟自本地收據記錄
/// （ReceiptStore，Documents/receipts/，唔入 Firestore）。
/// 今個月總額（紅）＋同上月比較、近 6 個月柱圖（今月紅、之前百佳藍）、
/// 今個月超市比例（惠康紅／百佳藍／其他灰）。誠實數據：收據月份用
/// 收據日期，冇就用儲存時間；總額用收據總額，冇就加各行價錢；
/// 冇總額又冇行價嘅收據唔計，並喺來源說明講明。收據行冇分類，
/// 所以唔做分類 breakdown。
struct ExpenseStatsDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let onScanReceipt: () -> Void
    let onDismiss: () -> Void
    /// v86：浮動細視窗入面用（true 時底色唔伸延去 safe area，等圓角卡唔會畫出界）。
    var floating: Bool = false

    @State private var receipts: [ScannedReceipt] = []

    private var summary: ExpenseSummary { ExpenseStats.summarize(receipts: receipts) }

    // v78 全屏頁面：自己頂欄（返回＋紅色圖表 icon＋標題＋關閉 X），內容不變；
    // v85 經 NavigationStack push 開獨立新頁（新視窗），系統導覽列已隱藏，呢個自訂頂欄照舊；
    // v86 改為浮動細視窗（ExpenseStatsFloatingWindow），呢個自訂頂欄照舊（返回／關閉都係 onDismiss）。
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onDismiss) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .frame(width: 36, height: 36)
                }
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(l10n.text("返回", "Back"))

                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(RBColor.wellcomeRed, in: Circle())

                Text(l10n.text("每月開支統計", "Monthly Spending"))
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .lineLimit(1)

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
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            Divider().overlay(RBColor.darkWarmBorder)

            ScrollView {
                content
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // v86：浮動細視窗入面底色唔伸延去 safe area，等佢唔會畫出圓角卡外面；全屏用法照舊伸延。
            if floating { RBColor.darkEspressoBg } else { RBColor.darkEspressoBg.ignoresSafeArea() }
        }
        .task { receipts = ReceiptStore.loadRecords() }
    }

    @ViewBuilder
    private var content: some View {
            let s = summary
            VStack(alignment: .leading, spacing: 16) {
                if s.countedReceipts == 0 {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(l10n.text(
                            "暫時未有收據記錄。掃描收據之後，呢度會自動統計每月買餸開支。",
                            "No receipts yet. Scan a receipt and your monthly grocery spending will be tallied here."
                        ))
                        .font(.system(size: 16))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        Button {
                            onScanReceipt()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "receipt")
                                Text(l10n.text("掃描收據", "Scan Receipt"))
                                    .font(.system(size: 16, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .background(RBColor.wellcomeRed, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    // 今個月總額 + 同上月比較
                    VStack(alignment: .leading, spacing: 4) {
                        Text(l10n.text("今個月已使", "Spent this month"))
                            .font(.system(size: 15))
                            .foregroundStyle(RBColor.warmSandSubtext)
                        Text(String(format: "$%.2f", s.currentMonthTotal))
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(RBColor.wellcomeRed)
                            .monospacedDigit()
                        if let pct = s.vsLastMonthPercent {
                            Text(l10n.text(
                                String(format: "比上月%@ %.0f%%", pct >= 0 ? "多" : "少", abs(pct)),
                                String(format: "%.0f%% %@ than last month", abs(pct), pct >= 0 ? "more" : "less")
                            ))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(pct >= 0 ? RBColor.wellcomeRed : RBColor.emeraldSolid)
                        }
                    }

                    // 近 6 個月柱圖
                    let maxTotal = max(s.months.map(\.total).max() ?? 0, 1)
                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(Array(s.months.enumerated()), id: \.offset) { index, month in
                            VStack(spacing: 4) {
                                Text(month.total > 0 ? String(format: "$%.0f", month.total) : "")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(index == s.months.count - 1 ? RBColor.wellcomeRed : RBColor.parknshopBlue)
                                    .frame(height: max(4, 130 * month.total / maxTotal))
                                Text(l10n.text("\(month.month)月", "\(month.month)"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 180, alignment: .bottom)

                    // 今個月超市比例
                    if s.currentMonthTotal > 0 {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(l10n.text("今個月邊度使最多", "Where this month went"))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                            GeometryReader { geo in
                                HStack(spacing: 2) {
                                    ForEach(Array(s.storeShares.enumerated()), id: \.offset) { _, share in
                                        Rectangle()
                                            .fill(share.color)
                                            .frame(width: max(0, geo.size.width * share.amount / s.currentMonthTotal - 2))
                                    }
                                }
                            }
                            .frame(height: 14)
                            .clipShape(Capsule())
                            ForEach(Array(s.storeShares.enumerated()), id: \.offset) { _, share in
                                HStack(spacing: 8) {
                                    Circle().fill(share.color).frame(width: 10, height: 10)
                                    Text(share.name)
                                        .font(.system(size: 15))
                                        .foregroundStyle(RBColor.warmIvoryText)
                                    Spacer()
                                    Text(String(
                                        format: "$%.2f · %.0f%%",
                                        share.amount,
                                        s.currentMonthTotal > 0 ? share.amount / s.currentMonthTotal * 100 : 0
                                    ))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .monospacedDigit()
                                }
                            }
                        }
                    }

                    Text(sourceNote(s))
                        .font(.system(size: 13))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
            }
    }

    private func sourceNote(_ s: ExpenseSummary) -> String {
        var note = l10n.text(
            "根據 \(s.countedReceipts) 張本地收據記錄統計（月份用收據日期，冇日期就用儲存時間）。",
            "Based on \(s.countedReceipts) local receipt record(s) (month from receipt date, else save time)."
        )
        if s.skippedReceipts > 0 {
            note += l10n.text(
                "另有 \(s.skippedReceipts) 張收據冇總額又冇行價，冇計入。",
                " \(s.skippedReceipts) receipt(s) had no total or line prices and were not counted."
            )
        }
        return note
    }
}

/// v86 每月開支統計浮動細視窗（Android v54.43 對齊；Wong 2026-12-10 澄清要浮動細視窗，後面主頁見得到）：
/// 置中細窗＋半透明變暗背景（dim 0.55，同 Android 一致），四邊留空、20pt 圓角；
/// 直向闊 92%／高 84%，橫向闊 72%／高 88%（闊上限 600pt），同其他頁嘅浮動視窗一樣開法；
/// 撳視窗外面、頂欄返回／關閉都返主頁；內容同 ExpenseStatsDialog 完全一樣。
struct ExpenseStatsFloatingWindow: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let onScanReceipt: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = verticalSizeClass == .compact
            let cardWidth = min(proxy.size.width * (isLandscape ? 0.72 : 0.92), 600)
            let cardHeight = proxy.size.height * (isLandscape ? 0.88 : 0.84)

            ZStack {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .onTapGesture { onDismiss() }

                ExpenseStatsDialog(
                    onScanReceipt: onScanReceipt,
                    onDismiss: onDismiss,
                    floating: true
                )
                .frame(width: cardWidth, height: cardHeight)
                .background(RBColor.darkEspressoBg, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 24, x: 0, y: 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct ExpenseMonthTotal {
    let year: Int
    let month: Int
    let total: Double
}

struct ExpenseStoreShare {
    let name: String
    let amount: Double
    let color: Color
}

struct ExpenseSummary {
    var months: [ExpenseMonthTotal] = []
    var currentMonthTotal: Double = 0
    var vsLastMonthPercent: Double? = nil
    var storeShares: [ExpenseStoreShare] = []
    var countedReceipts: Int = 0
    var skippedReceipts: Int = 0
}

enum ExpenseStats {
    /// 收據所屬年月：收據日期 YYYY-MM-DD 優先，唔啱格式就用儲存時間。
    static func receiptYearMonth(_ receipt: ScannedReceipt, calendar: Calendar = .current) -> (year: Int, month: Int) {
        let parts = receipt.dateText.split(separator: "-")
        if parts.count == 3,
           let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
           (2000...2100).contains(year), (1...12).contains(month), (1...31).contains(day) {
            return (year, month)
        }
        let date = receipt.createdAtMillis > 0 ? receipt.createdAt : Date()
        let comps = calendar.dateComponents([.year, .month], from: date)
        return (comps.year ?? 2000, comps.month ?? 1)
    }

    enum StoreKind { case wellcome, parknshop, other }

    static func storeKind(of storeName: String) -> StoreKind {
        let lower = storeName.lowercased()
        if lower.contains("惠康") || lower.contains("wellcome") || lower.contains("market place") {
            return .wellcome
        }
        if lower.contains("百佳") || lower.contains("parknshop") || lower.contains("taste")
            || lower.contains("fusion") || lower.contains("food le parc") {
            return .parknshop
        }
        return .other
    }

    static func summarize(receipts: [ScannedReceipt], now: Date = Date(), calendar: Calendar = .current) -> ExpenseSummary {
        var summary = ExpenseSummary()
        let nowComps = calendar.dateComponents([.year, .month], from: now)
        let currentYear = nowComps.year ?? 2000
        let currentMonth = nowComps.month ?? 1

        // 近 6 個月（含今月）骨架
        var monthKeys: [(year: Int, month: Int)] = []
        for back in stride(from: 5, through: 0, by: -1) {
            var year = currentYear
            var month = currentMonth - back
            while month <= 0 { month += 12; year -= 1 }
            monthKeys.append((year, month))
        }
        var totals: [String: Double] = [:]
        var storeAmounts: [StoreKind: Double] = [:]

        for receipt in receipts {
            guard let total = receipt.displayTotal(), total > 0 else {
                summary.skippedReceipts += 1
                continue
            }
            summary.countedReceipts += 1
            let ym = receiptYearMonth(receipt, calendar: calendar)
            totals["\(ym.year)-\(ym.month)", default: 0] += total
            if ym.year == currentYear && ym.month == currentMonth {
                storeAmounts[storeKind(of: receipt.storeName), default: 0] += total
            }
        }

        summary.months = monthKeys.map {
            ExpenseMonthTotal(year: $0.year, month: $0.month, total: totals["\($0.year)-\($0.month)"] ?? 0)
        }
        summary.currentMonthTotal = summary.months.last?.total ?? 0
        let lastMonthTotal = summary.months.dropLast().last?.total ?? 0
        if lastMonthTotal > 0 {
            summary.vsLastMonthPercent = (summary.currentMonthTotal - lastMonthTotal) / lastMonthTotal * 100
        }
        let shareDefs: [(StoreKind, String, Color)] = [
            (.wellcome, "惠康", RBColor.wellcomeRed),
            (.parknshop, "百佳", RBColor.parknshopBlue),
            (.other, "其他商店", RBColor.warmSandSubtext)
        ]
        summary.storeShares = shareDefs.compactMap { kind, name, color in
            let amount = storeAmounts[kind] ?? 0
            return amount > 0 ? ExpenseStoreShare(name: name, amount: amount, color: color) : nil
        }
        return summary
    }
}

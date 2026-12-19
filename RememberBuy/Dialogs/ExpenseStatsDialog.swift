import SwiftUI

/// v74 每月開支統計（v78 改全屏頁面，唔再係彈窗；v85 改為 NavigationStack push 獨立新頁／新視窗，唔再用 fullScreenCover 冚住主頁；v86 改為浮動細視窗，後面主頁見得到——Android v54.43 對齊；v89 最下面加「收據記錄」可改收據金額／日期／商戶／分類／刪除——Android v54.46 對齊）：數據嚟自本地收據記錄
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
    /// v89：撳鉛筆改緊嘅收據（開編輯 sheet）、撳垃圾桶等緊確認刪除嘅收據。
    @State private var editingReceipt: ScannedReceipt? = nil
    @State private var deletingReceipt: ScannedReceipt? = nil
    /// v95 每月預算（Android v54.58）：本地儲存，開支統計最頂顯示。
    @State private var monthlyBudget: Double? = MonthlyBudgetStore.loadBudget()
    @State private var showBudgetEdit = false

    private var summary: ExpenseSummary { ExpenseStats.summarize(receipts: receipts) }

    /// v89：改完／刪完即刻由 ReceiptStore 重新讀，上面嘅統計（總額／對比／柱圖／超市比例）即刻重新計。
    private func reloadReceipts() { receipts = ReceiptStore.loadRecords() }

    // v78 全屏頁面：自己頂欄（返回＋紅色圖表 icon＋標題＋關閉 X），內容不變；
    // v85 經 NavigationStack push 開獨立新頁（新視窗），系統導覽列已隱藏，呢個自訂頂欄照舊；
    // v86 改為浮動細視窗（ExpenseStatsFloatingWindow），呢個自訂頂欄照舊（返回／關閉都係 onDismiss）。
    // v91 頂欄跟「掃描收據」頁（Android v54.48 對齊）：刪走返回箭嘴，呢頁本身
    // 冇粉紅底，右邊 X 本來已經係 34pt 圓灰底（closeCancelButtonBg），唔使改；
    // 內容下面新增固定底部「取消」掣（唔跟住捲）。
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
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
            // v92（Android v54.49 對齊）：標題行左邊距 14pt→18pt——v91 拎走返回箭嘴之後，
            // 紅色圖表 icon 圓圈離頁邊得 14pt，比下面內容卡片（18pt）貼邊；而家對齊內容
            // 卡片同 StandardNavDialog 標題（18pt）；右邊 X 圓灰底邊距不變，維持 trailing 14pt。
            .padding(.leading, 18)
            .padding(.trailing, 14)
            .padding(.vertical, 8)

            Divider().overlay(RBColor.darkWarmBorder)

            ScrollView {
                content
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider().overlay(RBColor.darkWarmBorder)

            // v91：固定底部「取消」掣（同 StandardNavDialog 底部掣一樣款式，
            // 右邊圓角灰掣；唔跟住內容捲）。
            HStack(spacing: 12) {
                Spacer()
                Button(l10n.text("關閉", "Close"), action: onDismiss) // v94：改返「關閉」（Android v54.54 對齊）
                    .buttonStyle(CloseCancelCapsuleButtonStyle())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(RBColor.darkCardElevated.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // v86：浮動細視窗入面底色唔伸延去 safe area，等佢唔會畫出圓角卡外面；全屏用法照舊伸延。
            if floating { RBColor.darkEspressoBg } else { RBColor.darkEspressoBg.ignoresSafeArea() }
        }
        .task { receipts = ReceiptStore.loadRecords() }
        .sheet(item: $editingReceipt) { receipt in
            EditReceiptSheet(receipt: receipt) { updated in
                let before = receipts
                if ReceiptStore.saveRecord(updated) {
                    reloadReceipts()
                    let after = receipts
                    Task { await MonthlyBudgetNotifier.checkAfterReceiptChange(before: before, after: after) }
                }
                editingReceipt = nil
            } onCancel: {
                editingReceipt = nil
            }
        }
        .sheet(isPresented: $showBudgetEdit) {
            MonthlyBudgetEditSheet(currentBudget: monthlyBudget) { amount in
                MonthlyBudgetStore.saveBudget(amount)
                monthlyBudget = MonthlyBudgetStore.loadBudget()
                showBudgetEdit = false
            } onCancel: {
                showBudgetEdit = false
            }
        }
        .alert(
            l10n.text("刪除收據", "Delete Receipt"),
            isPresented: Binding(
                get: { deletingReceipt != nil },
                set: { if !$0 { deletingReceipt = nil } }
            ),
            presenting: deletingReceipt
        ) { receipt in
            Button(l10n.text("刪除", "Delete"), role: .destructive) {
                let before = receipts
                _ = ReceiptStore.deleteRecord(id: receipt.id)
                deletingReceipt = nil
                reloadReceipts()
                let after = receipts
                Task { await MonthlyBudgetNotifier.checkAfterReceiptChange(before: before, after: after) }
            }
            Button(l10n.text("關閉", "Close"), role: .cancel) { deletingReceipt = nil }
        } message: { receipt in
            Text(deleteConfirmMessage(receipt))
        }
    }

    /// v89：刪除確認對話框顯示商戶・日期・總額（同 Android v54.46 一致）。
    private func deleteConfirmMessage(_ receipt: ScannedReceipt) -> String {
        let store = receipt.storeName.isEmpty
            ? l10n.text("未指定店舖", "No store")
            : receipt.storeName
        let date = receipt.dateText.isEmpty
            ? l10n.text("冇日期", "No date")
            : receipt.dateText
        let total = receipt.displayTotal().map { String(format: "$%.2f", $0) } ?? "—"
        return "\(store) · \(date) · \(total)"
    }

    @ViewBuilder
    private var content: some View {
            let s = summary
            VStack(alignment: .leading, spacing: 16) {
                monthlyBudgetCard(spentThisMonth: s.currentMonthTotal)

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

                    categoryExpenseCard(summary: s)

                    Text(sourceNote(s))
                        .font(.system(size: 13))
                        .foregroundStyle(RBColor.warmSandSubtext)

                    // v89 收據記錄（Android v54.46 對齊）：最近 6 個月（同柱圖範圍）
                    // 嘅收據，按月分組由新到舊；每行鉛筆改（金額／日期／商戶／分類）、
                    // 垃圾桶刪；改完／刪完統計即刻重新計。超出 6 個月嘅舊收據唔喺度
                    // 列出（收據掃描歷史嗰度睇得返）。
                    receiptRecordsSection
                }
            }
    }


    /// v95 每月預算卡：未設定顯示設定入口；設定咗顯示已使／預算、
    /// 進度條（<80% 綠、>=80% 琥珀、超支紅）、仲剩／超支，可修改／清除。
    private func monthlyBudgetCard(spentThisMonth: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(l10n.text("每月預算", "Monthly Budget"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                Spacer()
                Button(monthlyBudget == nil
                    ? l10n.text("設定每月預算", "Set a monthly budget")
                    : l10n.text("修改預算", "Edit budget")) {
                    showBudgetEdit = true
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(RBColor.oceanBlueSolid)
            }
            if let budget = monthlyBudget {
                let level = MonthlyBudgetLogic.level(spent: spentThisMonth, budget: budget)
                let barColor: Color = level == .over
                    ? RBColor.wellcomeRed
                    : (level == .near ? Color(hex: "#F08A17") : Color(hex: "#18B26B"))
                Text(l10n.text(
                    "已使 HK$" + Self.moneyText(spentThisMonth) + "／預算 HK$" + Self.moneyText(budget),
                    "Spent HK$" + Self.moneyText(spentThisMonth) + " of HK$" + Self.moneyText(budget)
                ))
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(RBColor.darkWarmBorder.opacity(0.5))
                        Capsule()
                            .fill(barColor)
                            .frame(width: geo.size.width * min(1, max(0, MonthlyBudgetLogic.progressFraction(spent: spentThisMonth, budget: budget))))
                    }
                }
                .frame(height: 12)
                let remaining = budget - spentThisMonth
                Text(remaining >= 0
                    ? l10n.text("今個月仲剩 HK$" + Self.moneyText(remaining), "HK$" + Self.moneyText(remaining) + " left this month")
                    : l10n.text("已超支 HK$" + Self.moneyText(-remaining), "HK$" + Self.moneyText(-remaining) + " over budget"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(barColor)
            } else {
                Text(l10n.text(
                    "設定每月上限，去到 80% 同超支嗰陣會提醒你。",
                    "Set a monthly cap and we'll warn you at 80% and when you go over."
                ))
                .font(.system(size: 14))
                .foregroundStyle(RBColor.warmSandSubtext)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
    }

    static func moneyText(_ amount: Double) -> String {
        if amount == amount.rounded() { return String(Int(amount)) }
        return String(format: "%.1f", amount)
    }

    /// v95 開支分類統計：donut＋圖例，未分類灰色自成一格。
    @ViewBuilder
    private func categoryExpenseCard(summary s: ExpenseSummary) -> some View {
        let entries = ExpenseCategoryStats.summarize(receipts: receipts)
        if s.currentMonthTotal > 0, !entries.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(l10n.text("今個月開支分類", "Spending by Category"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                HStack(alignment: .center, spacing: 16) {
                    ZStack {
                        ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                            let before = entries.prefix(index).reduce(0) { $0 + $1.total }
                            let start = before / s.currentMonthTotal
                            let end = min(1, (before + entry.total) / s.currentMonthTotal)
                            Circle()
                                .trim(from: CGFloat(start), to: CGFloat(max(start, end)))
                                .stroke(
                                    ExpenseCategoryStats.color(category: entry.category, index: index),
                                    style: StrokeStyle(lineWidth: 30, lineCap: .butt)
                                )
                                .rotationEffect(.degrees(-90))
                        }
                        VStack(spacing: 1) {
                            Text("$" + Self.moneyText(s.currentMonthTotal))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Text(l10n.text("今個月", "This month"))
                                .font(.system(size: 11))
                                .foregroundStyle(RBColor.warmSandSubtext)
                        }
                        .padding(.horizontal, 34)
                    }
                    .frame(width: 132, height: 132)

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(ExpenseCategoryStats.color(category: entry.category, index: index))
                                    .frame(width: 10, height: 10)
                                Text(entry.category.isEmpty ? l10n.text("未分類", "Uncategorised") : entry.category)
                                    .font(.system(size: 14))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .lineLimit(1)
                                Spacer()
                                let pct = Int((entry.total / s.currentMonthTotal * 100).rounded())
                                Text("$" + Self.moneyText(entry.total) + " · " + String(pct) + "%")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(RBColor.darkWarmBorder, lineWidth: 1))
        }
    }

    /// v89：最近 6 個月收據按月分組（由新到舊），每組標題「2026年12月 · $500 · 3張」。
    private var receiptRecordsSection: some View {
        let groups = ExpenseStats.groupReceiptsByMonth(receipts: receipts)
        return VStack(alignment: .leading, spacing: 12) {
            Text(l10n.text("收據記錄", "Receipt Records"))
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
            if groups.isEmpty {
                Text(l10n.text("最近 6 個月冇收據記錄。", "No receipts in the last 6 months."))
                    .font(.system(size: 14))
                    .foregroundStyle(RBColor.warmSandSubtext)
            } else {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(l10n.text(
                            "\(group.year)年\(group.month)月 · \(group.totalText) · \(group.receipts.count)張",
                            "\(group.year)/\(group.month) · \(group.totalText) · \(group.receipts.count)"
                        ))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        ForEach(group.receipts) { receipt in
                            receiptRecordRow(receipt)
                        }
                    }
                }
            }
        }
    }

    /// v89：收據記錄每行 — 日期、商戶名、分類（有先顯示）、總額，右邊鉛筆改＋垃圾桶刪。
    private func receiptRecordRow(_ receipt: ScannedReceipt) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(ExpenseStats.receiptShortDate(receipt))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .monospacedDigit()
                    Text(receipt.storeName.isEmpty ? l10n.text("未指定店舖", "No store") : receipt.storeName)
                        .font(.system(size: 14))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .lineLimit(1)
                    if !receipt.category.isEmpty {
                        Text(receipt.category)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(RBColor.warmSandSubtext)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(RBColor.darkCardSurface, in: Capsule())
                            .lineLimit(1)
                    }
                }
                if receipt.dateText.isEmpty {
                    Text(l10n.text("冇日期", "No date"))
                        .font(.system(size: 12))
                        .foregroundStyle(RBColor.warmSandSubtext)
                }
            }
            Spacer()
            Text(receipt.displayTotal().map { String(format: "$%.2f", $0) } ?? "—")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)
                .monospacedDigit()
            Button { editingReceipt = receipt } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(RBColor.parknshopBlue)
                    .frame(width: 36, height: 36)
                    .background(RBColor.darkCardSurface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text("修改收據", "Edit Receipt"))
            Button { deletingReceipt = receipt } label: {
                Image(systemName: "trash")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(RBColor.wellcomeRed)
                    .frame(width: 36, height: 36)
                    .background(RBColor.darkCardSurface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text("刪除收據", "Delete Receipt"))
        }
        .padding(.vertical, 4)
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

/// v89 修改收據對話框（Android v54.46 對齊）：改總額（必填、大過 0）、
/// 日期（圖形日曆選擇器）、商戶（快選＋手打）、分類（快選＋手打，最多 20 字）。
/// 改完嘅總額直接取代原本總額（原本由各行加出嚟嘅，改完以手動總額為準）；
/// 改日期會搬去另一個月，統計即刻跟住變。逐行貨品明細唔喺度改。
struct EditReceiptSheet: View {
    @Environment(LocalizationManager.self) private var l10n
    let receipt: ScannedReceipt
    let onSave: (ScannedReceipt) -> Void
    let onCancel: () -> Void

    @State private var amountText: String = ""
    @State private var selectedDate: Date = Date()
    @State private var storeText: String = ""
    @State private var categoryText: String = ""
    @State private var showError: Bool = false

    private let storePicks = ["惠康", "百佳", "萬寧", "屈臣氏", "759阿信屋"]
    private let categoryPicks = ["食品雜貨", "日用品", "個人護理", "藥品", "其他"]

    /// 金額驗證：一定要係有限、大過 0 嘅數字（同 Android parseReceiptAmount 一致）。
    private var parsedAmount: Double? {
        guard let value = Double(amountText.trimmingCharacters(in: .whitespaces)) else { return nil }
        return (value.isFinite && value > 0) ? value : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 總額
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.text("總額", "Total"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        TextField(l10n.text("例如 123.50", "e.g. 123.50"), text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 17))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 10))
                        if showError && parsedAmount == nil {
                            Text(l10n.text("請輸入大過 0 嘅金額", "Please enter an amount greater than 0"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(RBColor.wellcomeRed)
                        }
                    }

                    // 日期
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.text("日期", "Date"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        DatePicker(
                            "",
                            selection: $selectedDate,
                            displayedComponents: .date
                        )
                        .datePickerStyle(.graphical)
                        .tint(RBColor.wellcomeRed)
                        .padding(8)
                        .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 10))
                    }

                    // 商戶
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.text("商戶", "Store"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        quickPickChips(picks: storePicks, selection: $storeText)
                        TextField(l10n.text("商戶名稱", "Store name"), text: $storeText)
                            .font(.system(size: 17))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 10))
                    }

                    // 分類
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.text("分類", "Category"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RBColor.warmIvoryText)
                        quickPickChips(picks: categoryPicks, selection: $categoryText)
                        TextField(l10n.text("分類（最多 20 字）", "Category (max 20 chars)"), text: $categoryText)
                            .font(.system(size: 17))
                            .foregroundStyle(RBColor.warmIvoryText)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 10))
                            .onChange(of: categoryText) { _, newValue in
                                if newValue.count > 20 { categoryText = String(newValue.prefix(20)) }
                            }
                    }
                }
                .padding(18)
            }
            .background(RBColor.darkEspressoBg)
            .navigationTitle(l10n.text("修改收據", "Edit Receipt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.text("關閉", "Close"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.text("儲存", "Save")) { save() }
                        .fontWeight(.bold)
                        .disabled(parsedAmount == nil)
                }
            }
        }
        .onAppear {
            amountText = EditReceiptSheet.formatAmountInput(receipt.displayTotal())
            selectedDate = EditReceiptSheet.dateOrFallback(receipt)
            storeText = receipt.storeName
            categoryText = receipt.category
        }
    }

    /// 快選 chips：撳完即填入對應輸入框（已選中嘅用紅底白字）。
    private func quickPickChips(picks: [String], selection: Binding<String>) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(picks, id: \.self) { pick in
                Button {
                    selection.wrappedValue = pick
                } label: {
                    Text(pick)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(selection.wrappedValue == pick ? .white : RBColor.warmIvoryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            selection.wrappedValue == pick
                                ? RBColor.wellcomeRed
                                : RBColor.darkCardSurface,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func save() {
        guard let amount = parsedAmount else {
            showError = true
            return
        }
        var updated = receipt
        updated.total = amount
        updated.dateText = EditReceiptSheet.formatDate(selectedDate)
        updated.storeName = storeText.trimmingCharacters(in: .whitespaces)
        updated.category = categoryText.trimmingCharacters(in: .whitespaces)
        onSave(updated)
    }

    /// 金額填入編輯框用嘅純數字（唔帶 $ 號）：整數唔寫小數點。
    static func formatAmountInput(_ total: Double?) -> String {
        guard let total else { return "" }
        if total == total.rounded() { return "\(Int(total))" }
        return String(format: "%.2f", total)
    }

    /// 收據日期 YYYY-MM-DD 轉 Date（選擇器初始值用）；解唔到就用儲存時間，冇就今日。
    static func dateOrFallback(_ receipt: ScannedReceipt) -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if !receipt.dateText.isEmpty, let date = formatter.date(from: receipt.dateText) {
            return date
        }
        if receipt.createdAtMillis > 0 { return receipt.createdAt }
        return Date()
    }

    static func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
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


/// v95 每月預算編輯：金額大過 0 先儲存；已有預算可以清除。
private struct MonthlyBudgetEditSheet: View {
    @Environment(LocalizationManager.self) private var l10n
    let currentBudget: Double?
    let onSave: (Double?) -> Void
    let onCancel: () -> Void

    @State private var amountText: String = ""
    @State private var showError = false

    private var parsedAmount: Double? {
        guard let value = Double(amountText.trimmingCharacters(in: .whitespaces)) else { return nil }
        return (value.isFinite && value > 0) ? value : nil
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(l10n.text("每月預算（HK$）", "Monthly budget (HK$)"))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(RBColor.warmIvoryText)
                TextField(l10n.text("例如 3000", "e.g. 3000"), text: $amountText)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 17))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(showError ? RBColor.wellcomeRed : RBColor.darkWarmBorder, lineWidth: 1))
                    .onChange(of: amountText) { _, _ in showError = false }
                if showError {
                    Text(l10n.text("請輸入大過 0 嘅金額", "Enter an amount greater than 0"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RBColor.wellcomeRed)
                }
                if currentBudget != nil {
                    Button(l10n.text("清除預算", "Clear budget"), role: .destructive) {
                        onSave(nil)
                    }
                    .font(.system(size: 15, weight: .bold))
                }
                Spacer()
            }
            .padding(18)
            .background(RBColor.darkEspressoBg)
            .navigationTitle(l10n.text("每月預算", "Monthly Budget"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.text("關閉", "Close"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.text("儲存", "Save")) {
                        if let amount = parsedAmount {
                            onSave(amount)
                        } else {
                            showError = true
                        }
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            if let currentBudget {
                amountText = EditReceiptSheet.formatAmountInput(currentBudget)
            }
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

    /// v89：收據行顯示嘅短日期（MM-DD）：優先用收據日期，否則用儲存時間。
    static func receiptShortDate(_ receipt: ScannedReceipt, calendar: Calendar = .current) -> String {
        let dateText = receipt.dateText.trimmingCharacters(in: .whitespaces)
        if dateText.count >= 10,
           dateText[dateText.index(dateText.startIndex, offsetBy: 4)] == "-",
           dateText[dateText.index(dateText.startIndex, offsetBy: 7)] == "-" {
            return String(dateText.dropFirst(5).prefix(5))
        }
        if receipt.createdAtMillis > 0 {
            let formatter = DateFormatter()
            formatter.dateFormat = "MM-dd"
            return formatter.string(from: receipt.createdAt)
        }
        return ""
    }

    /// v89：同柱圖一樣嘅最近 6 個月範圍內嘅收據，按月分組（由新到舊），
    /// 每組入面按日期由新到舊。超出範圍嘅舊收據唔列出嚟。
    static func groupReceiptsByMonth(
        receipts: [ScannedReceipt],
        monthCount: Int = 6,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ReceiptMonthGroup] {
        let nowComps = calendar.dateComponents([.year, .month], from: now)
        var currentYear = nowComps.year ?? 2000
        var currentMonth = nowComps.month ?? 1
        var monthKeys: [(year: Int, month: Int)] = []
        for _ in 0..<monthCount {
            monthKeys.append((currentYear, currentMonth))
            currentMonth -= 1
            if currentMonth <= 0 { currentMonth += 12; currentYear -= 1 }
        }
        return monthKeys.compactMap { key in
            let inMonth = receipts
                .filter {
                    let ym = receiptYearMonth($0, calendar: calendar)
                    return ym.year == key.year && ym.month == key.month
                }
                .sorted {
                    if $0.dateText != $1.dateText { return $0.dateText > $1.dateText }
                    return $0.createdAtMillis > $1.createdAtMillis
                }
            guard !inMonth.isEmpty else { return nil }
            return ReceiptMonthGroup(year: key.year, month: key.month, receipts: inMonth)
        }
    }
}

/// v89：一個月嘅收據組（開支統計「收據記錄」用）。
struct ReceiptMonthGroup: Identifiable {
    var id: String { "\(year)-\(month)" }
    let year: Int
    let month: Int
    let receipts: [ScannedReceipt]

    /// 組內各收據總額加總（冇總額嘅當 0）。
    var total: Double {
        receipts.reduce(0) { $0 + ($1.displayTotal() ?? 0) }
    }

    /// 組標題用嘅總額（整數唔寫小數點）。
    var totalText: String {
        if total == total.rounded() { return "$\(Int(total))" }
        return String(format: "$%.2f", total)
    }
}

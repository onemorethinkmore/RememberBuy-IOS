import SwiftUI

/// v74 關鍵字特價訂閱頁（由 Android v54.31 移植）：加／刪關鍵字
/// chips（最少 2 個字、重複唔加），每個 chip 顯示今日配對特價數量。
/// 關鍵字只存本地；今日特價頁會將配對列置頂（藍色高亮），
/// 背景查價時有新配對會出通知。
struct KeywordSubscriptionsDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    @State private var keywords: [String] = KeywordSubscriptionStore.loadKeywords()
    @State private var newKeyword = ""
    @State private var matchCounts: [String: Int] = [:]
    @State private var isLoadingCounts = true

    var body: some View {
        StandardNavDialog(
            title: l10n.text("關鍵字特價訂閱", "Keyword Deal Alerts"),
            systemImage: "bell.fill",
            accentColor: RBColor.oceanBlueSolid,
            onDismiss: onDismiss,
            // v91：底部「關閉」改做「取消」（Android v54.48 對齊；頂欄 X 本來
            // 已經係圓灰底、冇粉紅底、冇返回箭嘴，唔使改）。
            // v93：標題 Bell icon 加藍色圓底（Android v54.51 對齊）；
            // v94：底部掣改返「關閉」（Android v54.54 對齊）
            circularTitleIcon: true,
            content: {
            VStack(alignment: .leading, spacing: 14) {
                Text(l10n.text(
                    "訂閱關鍵字（例如奶粉、尿片、咖啡），今日特價一有配對就會置頂顯示，背景查價時仲會通知你。",
                    "Subscribe to keywords (e.g. milk powder, diapers, coffee). Matching specials get pinned, and you'll be notified during background price checks."
                ))
                .font(.system(size: 15))
                .foregroundStyle(RBColor.warmSandSubtext)

                // v96：輸入框全闊，「訂閱」搬到底行「關閉」左邊（Android v54.65 對齊）
                TextField(
                    l10n.text("輸入關鍵字（最少 2 個字）", "Keyword (min. 2 characters)"),
                    text: $newKeyword
                )
                .font(.system(size: 16))
                .foregroundStyle(RBColor.warmIvoryText)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { addKeyword() }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RBColor.darkCardElevated.opacity(0.6), in: Capsule())
                .overlay(Capsule().stroke(RBColor.darkWarmBorder, lineWidth: 1))

                if keywords.isEmpty {
                    Text(l10n.text(
                        "暫時未訂閱任何關鍵字。",
                        "No keyword subscriptions yet."
                    ))
                    .font(.system(size: 16))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .padding(.vertical, 8)
                } else {
                    FlowLayout(spacing: 8) {
                        ForEach(keywords, id: \.self) { keyword in
                            keywordChip(keyword)
                        }
                    }
                    if isLoadingCounts {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(l10n.text("載入今日特價數量…", "Loading today's match counts…"))
                                .font(.system(size: 14))
                                .foregroundStyle(RBColor.warmSandSubtext)
                        }
                    }
                }
            }
            },
            footerActions: {
                HStack {
                    Spacer()
                    Button {
                        addKeyword()
                    } label: {
                        Text(l10n.text("訂閱", "Subscribe"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .frame(minHeight: 48)
                            .background(
                                newKeyword.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
                                    ? RBColor.oceanBlueSolid
                                    : RBColor.warmSandSubtext,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(newKeyword.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                }
                .frame(maxWidth: .infinity)
            }
        )
        .task { await refreshCounts() }
    }

    private func keywordChip(_ keyword: String) -> some View {
        let count = matchCounts[keyword] ?? 0
        return HStack(spacing: 6) {
            Image(systemName: "bell.fill")
                .font(.system(size: 12, weight: .bold))
            Text(keyword)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
            if count > 0 {
                Text(l10n.text("今日 \(count) 件", "\(count) today"))
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(Color.white.opacity(0.25), in: Capsule())
            }
            Button {
                keywords = KeywordSubscriptionStore.removeKeyword(keyword)
                matchCounts[keyword] = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 22, height: 22)
                    .background(Color.white.opacity(0.25), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text("取消訂閱 \(keyword)", "Unsubscribe \(keyword)"))
        }
        .foregroundStyle(.white)
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(minHeight: 40)
        .background(RBColor.oceanBlueSolid, in: Capsule())
    }

    private func addKeyword() {
        let before = keywords
        keywords = KeywordSubscriptionStore.addKeyword(newKeyword)
        if keywords != before {
            newKeyword = ""
            // 新關鍵字即刻排程背景查價＋通知權限（同價格追蹤一致）
            PriceNotificationService.requestAuthorization()
            PriceNotificationService.scheduleNextCheck()
            Task { await refreshCounts() }
        }
    }

    private func refreshCounts() async {
        isLoadingCounts = true
        let specials = await SupermarketPriceService.shared.loadTodaySpecials()
        matchCounts = KeywordSpecialsMatcher.matchCounts(keywords: keywords, specials: specials)
        isLoadingCounts = false
    }
}

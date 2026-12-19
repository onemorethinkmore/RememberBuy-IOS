import SwiftUI
import PhotosUI
import UIKit

/// v75 會員卡錢包（由 Android v54.32 移植）：卡列表、加入／編輯
/// （手動輸入或掃描卡上條碼）、撳卡全屏顯示條碼俾收銀掃
/// （顯示期間螢幕最光）。卡資料只存手機本地，唔同步。
/// iOS 版條碼生成：Code 128／QR 用 CoreImage（真 QR，Android 版
/// 畫唔到），EAN-13 自己畫模組。
/// v87：新增「優惠券」（Android v54.44 對齊）。
/// v93：優惠券分拆做獨立視窗 CouponsDialog（Android v54.51 對齊），
/// 錢包只係會員卡；券資料同樣只存手機本地。
struct LoyaltyWalletDialog: View {

    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    static let walletPurple = Color(hex: "#8B5CF6")
    static let walletPurpleHex = "#8B5CF6"

    @State private var cards: [LoyaltyCard] = LoyaltyCardStore.load()
    @State private var editing: LoyaltyCard? = nil
    @State private var isNewCard = false
    @State private var showing: LoyaltyCard? = nil
    @State private var deleting: LoyaltyCard? = nil
    @State private var showScanner = false


    var body: some View {
        StandardNavDialog(
            title: l10n.text("會員卡錢包", "Membership Card Wallet"),
            // v94：標題 icon 紫色圓底＋錢包圖（Android v54.52 對齊），
            // 底部掣改返「關閉」（Android v54.54 對齊）。
            systemImage: "wallet.pass.fill",
            accentColor: Self.walletPurple,
            onDismiss: onDismiss
        ) {
            VStack(alignment: .leading, spacing: 12) {
                // v93：優惠券分拆做獨立視窗（CouponsDialog，Android v54.51 對齊），
                // 錢包只剩會員卡。
                if let editCard = editing {
                    LoyaltyCardEditSection(
                        card: editCard,
                        isNew: isNewCard,
                        onScan: { showScanner = true },
                        onChange: { editing = $0 },
                        onSave: { saved in
                            if cards.contains(where: { $0.id == saved.id }) {
                                persist(cards.map { $0.id == saved.id ? saved : $0 })
                            } else {
                                persist(cards + [saved])
                            }
                            editing = nil
                        },
                        onDelete: isNewCard ? nil : { deleting = editCard },
                        onBack: { editing = nil }
                    )
                } else {
                    listSection
                }
            }
        }
        .fullScreenCover(item: $showing) { card in
            LoyaltyCardShowView(card: card) { showing = nil }
        }
        .fullScreenCover(isPresented: $showScanner) {
            LoyaltyCardScannerView { value, format in
                showScanner = false
                var card = editing ?? LoyaltyCard()
                card.barcodeValue = value
                card.format = format.rawValue
                editing = card
            } onDismiss: {
                showScanner = false
            }
        }
        .alert(
            l10n.text("刪除", "Delete"),
            isPresented: Binding(
                get: { deleting != nil },
                set: { if !$0 { deleting = nil } }
            )
        ) {
            // 關閉最右（同全 app 慣例一致）
            Button(l10n.text("刪除", "Delete"), role: .destructive) {
                if let card = deleting {
                    persist(cards.filter { $0.id != card.id })
                    if editing?.id == card.id { editing = nil }
                    if showing?.id == card.id { showing = nil }
                }
                deleting = nil
            }
            Button(l10n.text("關閉", "Close"), role: .cancel) { deleting = nil }
        } message: {
            Text(l10n.text(
                "確定由錢包刪除「\(deleting?.name ?? "")」？",
                "Delete \"\(deleting?.name ?? "")\" from your wallet?"
            ))
        }
    }

    private func persist(_ updated: [LoyaltyCard]) {
        cards = updated
        LoyaltyCardStore.save(updated)
    }

    private var listSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l10n.text(
                "將會員卡存喺度，撳卡就會全屏顯示條碼俾收銀掃。卡資料只存喺呢部手機。",
                "Store your membership cards here. Tap a card to show its barcode full-screen for the cashier to scan. Cards are stored only on this phone."
            ))
            .font(.system(size: 14))
            .foregroundStyle(RBColor.warmSandSubtext)

            if cards.isEmpty {
                Text(l10n.text("未有會員卡，喺下面加入第一張啦。", "No cards yet. Add your first membership card below."))
                    .font(.system(size: 15))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .padding(.vertical, 10)
            } else {
                ForEach(cards) { card in
                    cardRow(card)
                }
            }

            Button {
                isNewCard = true
                editing = LoyaltyCard()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                    Text(l10n.text("加入會員卡", "Add Card"))
                        .font(.system(size: 16, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Self.walletPurple, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func cardRow(_ card: LoyaltyCard) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(card.name)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(card.barcodeValue)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            Spacer()
            Button {
                isNewCard = false
                editing = card
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text("編輯會員卡", "Edit Card"))
            Button {
                deleting = card
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text("刪除", "Delete"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(card.color, in: RoundedRectangle(cornerRadius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .onTapGesture { showing = card }
    }
}

// MARK: - 加入／編輯

private struct CardPreset {
    let nameZh: String
    let nameEn: String
    let colorHex: String
    /// 預設條碼格式（nil = 唔改現有格式，唔好覆蓋已掃描嘅條碼）
    var format: LoyaltyBarcodeFormat? = nil
}

/// 易賞錢卡（按卡名認，俾專屬提示用；同 Android v54.34 一致）

/// v93 優惠券獨立視窗（Android v54.51 對齊）：由會員卡錢包分拆出嚟，
/// 原有優惠券內容原封不動（新增／編輯／刪除、到期日、已使用剔號、
/// 到期提醒排程、刪除確認）。入口：第 2 頁優惠券入口、優惠券到期
/// 提醒通知。券資料只存手機本地。
struct CouponsDialog: View {
    @Environment(LocalizationManager.self) private var l10n
    let onDismiss: () -> Void

    @State private var coupons: [Coupon] = CouponStore.load()
    @State private var editingCoupon: Coupon? = nil
    @State private var isNewCoupon = false
    @State private var deletingCoupon: Coupon? = nil
    /// v95 優惠券掃碼：全屏顯示條碼／掃碼加入。
    @State private var showingCoupon: Coupon? = nil
    @State private var showCouponScanner = false

    var body: some View {
        StandardNavDialog(
            // v94：標題 icon 紫色圓底＋票券圖（Android v54.54 對齊），
            // 底部掣改返「關閉」。
            title: l10n.text("優惠券", "Coupons"),
            systemImage: "ticket.fill",
            accentColor: LoyaltyWalletDialog.walletPurple,
            onDismiss: onDismiss
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let editCoupon = editingCoupon {
                    CouponEditSection(
                        coupon: editCoupon,
                        isNew: isNewCoupon,
                        onScan: { showCouponScanner = true },
                        onChange: { editingCoupon = $0 },
                        onSave: { saved in
                            if coupons.contains(where: { $0.id == saved.id }) {
                                persistCoupons(coupons.map { $0.id == saved.id ? saved : $0 })
                            } else {
                                persistCoupons(coupons + [saved])
                            }
                            editingCoupon = nil
                        },
                        onDelete: isNewCoupon ? nil : { deletingCoupon = editCoupon },
                        onBack: { editingCoupon = nil }
                    )
                } else {
                    couponListSection
                }
            }
        }
        .fullScreenCover(item: $showingCoupon) { coupon in
            var card = LoyaltyCard()
            card.name = coupon.title
            card.barcodeValue = coupon.codeValue
            card.format = coupon.barcodeFormat.rawValue
            card.colorHex = LoyaltyWalletDialog.walletPurpleHex
            return LoyaltyCardShowView(card: card) { showingCoupon = nil }
        }
        .fullScreenCover(isPresented: $showCouponScanner) {
            LoyaltyCardScannerView { value, format in
                showCouponScanner = false
                var coupon = editingCoupon ?? Coupon()
                coupon.codeValue = value
                coupon.codeFormat = format.rawValue
                editingCoupon = coupon
            } onDismiss: {
                showCouponScanner = false
            }
        }
    }

    // MARK: - v87 優惠券

    private func persistCoupons(_ updated: [Coupon]) {
        coupons = updated
        CouponStore.save(updated)
        CouponReminderService.scheduleNextCheckIfNeeded()
    }

    /// 有效券按到期日由近到遠排；已過期嘅排最後、灰色顯示。
    private var sortedCoupons: [Coupon] {
        let now = Date()
        return coupons.sorted { a, b in
            let aDays = CouponReminders.daysUntilExpiry(a, now: now) ?? Int.max
            let bDays = CouponReminders.daysUntilExpiry(b, now: now) ?? Int.max
            let aExpired = aDays < 0
            let bExpired = bDays < 0
            if aExpired != bExpired { return !aExpired }
            return a.expiryDateMillis < b.expiryDateMillis
        }
    }

    private var couponListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l10n.text(
                "手動加入優惠券，到期前 3 日同到期當日會發通知提醒你。券資料只存喺呢部手機。",
                "Add coupons manually — you'll get a reminder 3 days before and on the day a coupon expires. Coupons are stored only on this phone."
            ))
            .font(.system(size: 14))
            .foregroundStyle(RBColor.warmSandSubtext)

            if coupons.isEmpty {
                Text(l10n.text("未有優惠券，喺下面加入第一張啦。", "No coupons yet. Add your first coupon below."))
                    .font(.system(size: 15))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .padding(.vertical, 10)
            } else {
                ForEach(sortedCoupons) { coupon in
                    couponRow(coupon)
                }
            }

            Button {
                isNewCoupon = true
                editingCoupon = Coupon()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                    Text(l10n.text("加入優惠券", "Add Coupon"))
                        .font(.system(size: 16, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(LoyaltyWalletDialog.walletPurple, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .alert(
            l10n.text("刪除", "Delete"),
            isPresented: Binding(
                get: { deletingCoupon != nil },
                set: { if !$0 { deletingCoupon = nil } }
            )
        ) {
            Button(l10n.text("刪除", "Delete"), role: .destructive) {
                if let coupon = deletingCoupon {
                    persistCoupons(coupons.filter { $0.id != coupon.id })
                    if editingCoupon?.id == coupon.id { editingCoupon = nil }
                }
                deletingCoupon = nil
            }
            Button(l10n.text("關閉", "Close"), role: .cancel) { deletingCoupon = nil }
        } message: {
            Text(l10n.text(
                "確定刪除優惠券「\(deletingCoupon?.title ?? "")」？",
                "Delete coupon \"\(deletingCoupon?.title ?? "")\"?"
            ))
        }
    }

    private func couponRow(_ coupon: Coupon) -> some View {
        let days = CouponReminders.daysUntilExpiry(coupon)
        let expired = (days ?? 0) < 0
        let dateText = coupon.expiryDate.map {
            DateFormatter.couponDate.string(from: $0)
        } ?? ""
        return HStack(spacing: 10) {
            // 撳剔標示已使用（再撳取消）；已使用嘅券唔再提醒
            Button {
                var updated = coupon
                updated.used.toggle()
                persistCoupons(coupons.map { $0.id == coupon.id ? updated : $0 })
            } label: {
                Image(systemName: coupon.used ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(coupon.used ? Color(hex: "#00A651") : RBColor.warmSandSubtext)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text(coupon.used ? "取消已使用" : "標示已使用", coupon.used ? "Mark as unused" : "Mark as used"))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if !coupon.store.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(coupon.store)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(LoyaltyWalletDialog.walletPurple.opacity(0.85), in: Capsule())
                    }
                    Text(coupon.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        .lineLimit(1)
                        .strikethrough(coupon.used)
                }
                HStack(spacing: 6) {
                    Text(dateText)
                        .font(.system(size: 13))
                        .foregroundStyle(RBColor.warmSandSubtext)
                    Text(CouponReminders.daysLabel(days: days))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(expired ? RBColor.warmSandSubtext : (days == 0 ? Color(hex: "#E31837") : Color(hex: "#F08A17")))
                    if coupon.used {
                        Text(l10n.text("已使用", "Used"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#00A651"), in: Capsule())
                    }
                    if !coupon.codeValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(l10n.text("有條碼", "Barcode"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(LoyaltyWalletDialog.walletPurple, in: Capsule())
                    }
                }
                if !coupon.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(coupon.notes)
                        .font(.system(size: 13))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .lineLimit(2)
                }
            }
            Spacer()
            if !coupon.codeValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    showingCoupon = coupon
                } label: {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(LoyaltyWalletDialog.walletPurple)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.text("顯示優惠券條碼", "Show Coupon Barcode"))
            }
            Button {
                isNewCoupon = false
                editingCoupon = coupon
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text("編輯優惠券", "Edit Coupon"))
            Button {
                deletingCoupon = coupon
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text("刪除優惠券", "Delete Coupon"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RBColor.darkCardElevated.opacity(expired ? 0.35 : 0.6),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))
        .opacity(expired ? 0.65 : 1)
    }

}

private func isMoneyBackCard(_ card: LoyaltyCard) -> Bool {
    card.name.contains("易賞錢") || card.name.range(of: "MoneyBack", options: .caseInsensitive) != nil
}

/// yuu 卡（按卡名認，俾專屬提示用）
private func isYuuCard(_ card: LoyaltyCard) -> Bool {
    card.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "yuu"
}

private let cardPresets: [CardPreset] = [
    CardPreset(nameZh: "易賞錢", nameEn: "MoneyBack", colorHex: "#005EB8", format: .qr),
    CardPreset(nameZh: "yuu", nameEn: "yuu", colorHex: "#5B2D8E", format: .qr),
    CardPreset(nameZh: "屈臣氏", nameEn: "Watsons", colorHex: "#00B2A9"),
    CardPreset(nameZh: "萬寧", nameEn: "Mannings", colorHex: "#E31837"),
    CardPreset(nameZh: "百佳", nameEn: "PARKnSHOP", colorHex: "#005EB8"),
    CardPreset(nameZh: "惠康", nameEn: "Wellcome", colorHex: "#E31837"),
    CardPreset(nameZh: "759阿信屋", nameEn: "759 Store", colorHex: "#005BAC"),
    CardPreset(nameZh: "優品360", nameEn: "Best Mart 360", colorHex: "#00A651"),
    CardPreset(nameZh: "真好城", nameEn: "JHC", colorHex: "#1F8FEB"),
    CardPreset(nameZh: "大生", nameEn: "DS Groceries", colorHex: "#8B5CF6"),
    CardPreset(nameZh: "佳宝", nameEn: "Kai Bo", colorHex: "#E84C8E")
]

private let cardColors = [
    "#8B5CF6", "#005EB8", "#E31837", "#00B2A9", "#00A651",
    "#F08A17", "#E84C8E", "#1F8FEB", "#12B5BC", "#4B5563"
]

private struct LoyaltyCardEditSection: View {
    @Environment(LocalizationManager.self) private var l10n
    let card: LoyaltyCard
    let isNew: Bool
    let onScan: () -> Void
    let onChange: (LoyaltyCard) -> Void
    let onSave: (LoyaltyCard) -> Void
    let onDelete: (() -> Void)?
    let onBack: () -> Void

    @State private var errorText: String? = nil
    /// v90 編輯預覽用時間戳（動態卡先用；開咗開關嗰陣重新生成一次）
    @State private var previewTimestampMillis: Int64 = LoyaltyBarcode.currentTimestampMillis()

    /// v90 編輯預覽嘅 QR 內容：動態卡用「卡號;即時時間戳」，其他用返靜態卡號。
    private var editPreviewQrContent: String? {
        guard card.isDynamicQr, card.barcodeFormat == .qr else { return nil }
        return LoyaltyBarcode.dynamicQrContent(number: card.barcodeValue, timestampMillis: previewTimestampMillis)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew
                ? l10n.text("加入會員卡", "Add Card")
                : l10n.text("編輯會員卡", "Edit Card"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)

            // 常用卡預設（撳一下填名同色）
            FlowLayout(spacing: 8) {
                ForEach(cardPresets, id: \.nameZh) { preset in
                    let label = l10n.language == .en ? preset.nameEn : preset.nameZh
                    Button {
                        var updated = card
                        updated.name = label
                        updated.colorHex = preset.colorHex
                        if let format = preset.format {
                            updated.format = format.rawValue
                        }
                        onChange(updated)
                    } label: {
                        Text(label)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color(hex: preset.colorHex), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            TextField(
                l10n.text("卡名（例如：易賞錢）", "Card name (e.g. MoneyBack)"),
                text: Binding(
                    get: { card.name },
                    set: { var updated = card; updated.name = $0; onChange(updated) }
                )
            )
            .font(.system(size: 16))
            .foregroundStyle(RBColor.warmIvoryText)
            .autocorrectionDisabled()
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(RBColor.darkCardElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            HStack(spacing: 8) {
                TextField(
                    l10n.text("卡號／條碼內容", "Card number / barcode value"),
                    text: Binding(
                        get: { card.barcodeValue },
                        set: { input in
                            var updated = card
                            updated.barcodeValue = input
                            if updated.barcodeFormat != .qr {
                                updated.format = LoyaltyBarcode.detectFormat(input).rawValue
                            }
                            onChange(updated)
                        }
                    )
                )
                .font(.system(size: 16, design: .monospaced))
                .foregroundStyle(RBColor.warmIvoryText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(RBColor.darkCardElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                Button(action: onScan) {
                    HStack(spacing: 6) {
                        Image(systemName: "barcode.viewfinder")
                            .font(.system(size: 16, weight: .bold))
                        Text(l10n.text("掃描卡上條碼", "Scan card barcode"))
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .background(RBColor.oceanBlueSolid, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            // 格式選擇
            Text(l10n.text("條碼格式", "Barcode format"))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(RBColor.warmSandSubtext)
            HStack(spacing: 8) {
                ForEach(LoyaltyBarcodeFormat.allCases, id: \.self) { format in
                    let selected = card.barcodeFormat == format
                    Button {
                        var updated = card
                        updated.format = format.rawValue
                        onChange(updated)
                    } label: {
                        Text(format.label)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(selected ? .white : RBColor.warmIvoryText)
                            .lineLimit(1)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                selected ? LoyaltyWalletDialog.walletPurple : RBColor.darkCardElevated,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    selected ? LoyaltyWalletDialog.walletPurple : RBColor.darkWarmBorder,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            // v90 動態二維碼開關（同 Android v54.47 一致）：只喺格式係 QR 嗰陣出現，
            // 預設關；舊卡／靜態卡（例如 yuu）唔受影響。Code 128／EAN-13 唔顯示。
            if card.barcodeFormat == .qr {
                Toggle(isOn: Binding(
                    get: { card.isDynamicQr },
                    set: { newValue in
                        var updated = card
                        updated.isDynamicQr = newValue
                        onChange(updated)
                    }
                )) {
                    Text(l10n.text("動態二維碼（加即時時間戳）", "Dynamic QR (with live timestamp)"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                }
                .tint(LoyaltyWalletDialog.walletPurple)
                Text(l10n.text(
                    "開咗之後，每次打開全屏二維碼都會用即時時間戳重新生成（內容係「卡號;時間戳」），亦可以撳「刷新二維碼」再生成。會員號碼本身唔會變。",
                    "When on, the fullscreen QR is regenerated with a live timestamp each time it opens (content is \"number;timestamp\"); tap \"Refresh QR\" to regenerate. The member number itself never changes."
                ))
                .font(.system(size: 12))
                .foregroundStyle(RBColor.warmSandSubtext)
            }

            // QR／易賞錢／yuu 誠實提示（同 Android v54.34 一致）
            if card.barcodeFormat == .qr {
                Text(l10n.text(
                    "會按上面內容生成 QR 碼。可以掃描會員 app 入面嘅 QR，或者輸入會員編號，再俾收銀掃生成嘅 QR。",
                    "A QR code is generated from the content above. Scan the QR in the membership app, or enter the member ID, then show the generated QR to the cashier."
                ))
                .font(.system(size: 12))
                .foregroundStyle(RBColor.warmSandSubtext)
            }
            if isMoneyBackCard(card) {
                Text(l10n.text(
                    "易賞錢：掃描易賞錢 app 入面嘅 QR，或者輸入 11 位會員編號。如果 app 嘅 QR 係動態，可能會過期——儲分亦可以俾會員編號／電話收銀輸入；兌換積分要用返易賞錢 app 嘅 QR。",
                    "MoneyBack: scan the QR in the MoneyBack app or enter your 11-digit member ID. If the app QR is dynamic it may expire — for earning points you can also give the cashier your member number/phone; redeeming points needs the MoneyBack app QR."
                ))
                .font(.system(size: 12))
                .foregroundStyle(RBColor.warmSandSubtext)
            }
            if isYuuCard(card) {
                Text(l10n.text(
                    "yuu：掃描 yuu app 入面嘅二維碼，或者輸入會員號碼／手機號碼。yuu 二維碼可能動態更新，掃唔到就俾號碼收銀儲分；兌換要用返 yuu app。",
                    "yuu: scan the QR in the yuu app or enter your member/mobile number. The yuu QR may refresh dynamically — if it doesn't scan, give the cashier your number to earn points; redeeming needs the yuu app."
                ))
                .font(.system(size: 12))
                .foregroundStyle(RBColor.warmSandSubtext)
            }

            // 顏色選擇
            Text(l10n.text("卡顏色", "Card colour"))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(RBColor.warmSandSubtext)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(cardColors, id: \.self) { hex in
                        let selected = card.colorHex.caseInsensitiveCompare(hex) == .orderedSame
                        Button {
                            var updated = card
                            updated.colorHex = hex
                            onChange(updated)
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 38, height: 38)
                                if selected {
                                    Circle()
                                        .stroke(RBColor.warmIvoryText, lineWidth: 3)
                                        .frame(width: 38, height: 38)
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

            // 預覽（v90：動態卡預覽用即時時間戳內容，同 Android v54.47 一致）
            LoyaltyBarcodeView(card: card, height: 90, qrContentOverride: editPreviewQrContent)
                .onChange(of: card.isDynamicQr) { _, newValue in
                    if newValue {
                        previewTimestampMillis = LoyaltyBarcode.currentTimestampMillis()
                    }
                }

            if let errorText {
                Text(errorText)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: "#E31837"))
            }

            // 按鈕行：刪除（左）… 儲存、關閉（最右）
            HStack(spacing: 10) {
                if let onDelete {
                    Button(action: onDelete) {
                        Text(l10n.text("刪除", "Delete"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 46)
                            .background(Color(hex: "#E31837"), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button {
                    save()
                } label: {
                    Text(l10n.text("儲存", "Save"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(LoyaltyWalletDialog.walletPurple, in: Capsule())
                }
                .buttonStyle(.plain)
                Button(action: onBack) {
                    Text(l10n.text("關閉", "Close"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.onCloseCancelButton)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func save() {
        let name = card.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = card.barcodeValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            errorText = l10n.text("請輸入卡名", "Please enter a card name")
        } else if value.isEmpty {
            errorText = l10n.text("請輸入卡號", "Please enter the card number")
        } else if !LoyaltyBarcode.isEncodable(value, format: card.barcodeFormat) {
            errorText = l10n.text(
                "卡號唔符合所選格式（EAN-13 要 12–13 位數字；Code 128 要英文字母／數字／符號）",
                "This number doesn't fit the selected format (EAN-13 needs 12–13 digits; Code 128 needs letters/digits/symbols)"
            )
        } else {
            errorText = nil
            var saved = card
            saved.name = name
            saved.barcodeValue = value
            onSave(saved)
        }
    }
}

// MARK: - v87 優惠券加入／編輯

private extension DateFormatter {
    static let couponDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_HK")
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()
}

private let couponStorePresets = ["百佳", "惠康", "萬寧", "屈臣氏", "759阿信屋", "易賞錢", "yuu"]

private struct CouponEditSection: View {
    @Environment(LocalizationManager.self) private var l10n
    let coupon: Coupon
    let isNew: Bool
    let onScan: () -> Void
    let onChange: (Coupon) -> Void
    let onSave: (Coupon) -> Void
    let onDelete: (() -> Void)?
    let onBack: () -> Void

    @State private var errorText: String? = nil
    @State private var expiryDate: Date

    init(coupon: Coupon, isNew: Bool, onScan: @escaping () -> Void, onChange: @escaping (Coupon) -> Void, onSave: @escaping (Coupon) -> Void, onDelete: (() -> Void)?, onBack: @escaping () -> Void) {
        self.coupon = coupon
        self.isNew = isNew
        self.onScan = onScan
        self.onChange = onChange
        self.onSave = onSave
        self.onDelete = onDelete
        self.onBack = onBack
        _expiryDate = State(initialValue: coupon.expiryDate
            ?? Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew
                ? l10n.text("加入優惠券", "Add Coupon")
                : l10n.text("編輯優惠券", "Edit Coupon"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(RBColor.warmIvoryText)

            // 商戶／品牌快選（撳一下填商戶，亦可以手打）
            Text(l10n.text("商戶／品牌", "Store / Brand"))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(RBColor.warmSandSubtext)
            FlowLayout(spacing: 8) {
                ForEach(couponStorePresets, id: \.self) { preset in
                    let selected = coupon.store == preset
                    Button {
                        var updated = coupon
                        updated.store = preset
                        onChange(updated)
                    } label: {
                        Text(preset)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(selected ? .white : RBColor.warmIvoryText)
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                selected ? LoyaltyWalletDialog.walletPurple : RBColor.darkCardElevated,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    selected ? LoyaltyWalletDialog.walletPurple : RBColor.darkWarmBorder,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            TextField(
                l10n.text("商戶／品牌（例如：百佳）", "Store / brand (e.g. PARKnSHOP)"),
                text: Binding(
                    get: { coupon.store },
                    set: { var updated = coupon; updated.store = $0; onChange(updated) }
                )
            )
            .font(.system(size: 16))
            .foregroundStyle(RBColor.warmIvoryText)
            .autocorrectionDisabled()
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(RBColor.darkCardElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            TextField(
                l10n.text("優惠券名稱 *（例如：滿 $200 減 $20）", "Coupon name * (e.g. $20 off $200)"),
                text: Binding(
                    get: { coupon.title },
                    set: { var updated = coupon; updated.title = $0; onChange(updated) }
                )
            )
            .font(.system(size: 16))
            .foregroundStyle(RBColor.warmIvoryText)
            .autocorrectionDisabled()
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(RBColor.darkCardElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            // 到期日（必填）
            Text(l10n.text("到期日 *", "Expiry date *"))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(RBColor.warmSandSubtext)
            DatePicker(
                "",
                selection: Binding(
                    get: { expiryDate },
                    set: { newDate in
                        expiryDate = newDate
                        var updated = coupon
                        updated.expiryDateMillis = Int64(CouponReminders.startOfDay(newDate).timeIntervalSince1970 * 1000)
                        onChange(updated)
                    }
                ),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "zh_Hant_HK"))
            .padding(.horizontal, 8)
            .background(RBColor.darkCardElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            TextField(
                l10n.text("備註（可唔填）", "Notes (optional)"),
                text: Binding(
                    get: { coupon.notes },
                    set: { var updated = coupon; updated.notes = $0; onChange(updated) }
                )
            )
            .font(.system(size: 16))
            .foregroundStyle(RBColor.warmIvoryText)
            .autocorrectionDisabled()
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(RBColor.darkCardElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))

            // v95 優惠券條碼／QR（可唔填）：掃碼或手打，顯示時全屏俾收銀掃。
            Text(l10n.text("條碼／QR（可唔填）", "Barcode / QR (optional)"))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(RBColor.warmSandSubtext)
            HStack(spacing: 8) {
                TextField(
                    l10n.text("掃碼或手打條碼內容", "Scan or type the code"),
                    text: Binding(
                        get: { coupon.codeValue },
                        set: { var updated = coupon; updated.codeValue = $0; updated.codeFormat = ""; onChange(updated) }
                    )
                )
                .font(.system(size: 16, design: .monospaced))
                .foregroundStyle(RBColor.warmIvoryText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(RBColor.darkCardElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(RBColor.darkWarmBorder, lineWidth: 1))

                Button(action: onScan) {
                    Label(l10n.text("掃碼", "Scan"), systemImage: "barcode.viewfinder")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(LoyaltyWalletDialog.walletPurple, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }

            Text(l10n.text(
                "到期前 3 日同到期當日會發通知提醒你；標示「已使用」嘅券唔再提醒。",
                "You'll get a reminder 3 days before and on the expiry day. Coupons marked as used won't remind again."
            ))
            .font(.system(size: 12))
            .foregroundStyle(RBColor.warmSandSubtext)

            if let errorText {
                Text(errorText)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: "#E31837"))
            }

            // 按鈕行：刪除（左）… 儲存、關閉（最右）
            HStack(spacing: 10) {
                if let onDelete {
                    Button(action: onDelete) {
                        Text(l10n.text("刪除", "Delete"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 46)
                            .background(Color(hex: "#E31837"), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button {
                    save()
                } label: {
                    Text(l10n.text("儲存", "Save"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(LoyaltyWalletDialog.walletPurple, in: Capsule())
                }
                .buttonStyle(.plain)
                Button(action: onBack) {
                    Text(l10n.text("關閉", "Close"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(RBColor.onCloseCancelButton)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(RBColor.closeCancelButtonBg, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func save() {
        let title = coupon.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty {
            errorText = l10n.text("請輸入優惠券名稱", "Please enter a coupon name")
        } else {
            errorText = nil
            var saved = coupon
            saved.title = title
            saved.store = coupon.store.trimmingCharacters(in: .whitespacesAndNewlines)
            saved.notes = coupon.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            saved.codeValue = coupon.codeValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if saved.codeValue.isEmpty {
                saved.codeFormat = ""
            } else if LoyaltyBarcodeFormat(rawValue: saved.codeFormat) == nil {
                saved.codeFormat = LoyaltyBarcode.detectFormat(saved.codeValue).rawValue
            }
            // 到期日必填：未設定過就用而家揀嘅日子（預設 +7 日）
            if saved.expiryDateMillis <= 0 {
                saved.expiryDateMillis = Int64(CouponReminders.startOfDay(expiryDate).timeIntervalSince1970 * 1000)
            }
            onSave(saved)
        }
    }
}

// MARK: - 全屏顯示

private struct LoyaltyCardShowView: View {
    @Environment(LocalizationManager.self) private var l10n
    let card: LoyaltyCard
    let onDismiss: () -> Void

    @State private var originalBrightness: CGFloat? = nil
    /// v90 動態 QR 用時間戳（動態卡先用；每次打開全屏／撳刷新嗰陣重新生成）
    @State private var dynamicTimestampMillis: Int64 = LoyaltyBarcode.currentTimestampMillis()

    /// v90 全屏 QR 內容：動態卡用「卡號;即時時間戳」，其他用返靜態卡號。
    private var fullscreenQrContent: String? {
        guard card.isDynamicQr, card.barcodeFormat == .qr else { return nil }
        return LoyaltyBarcode.dynamicQrContent(number: card.barcodeValue, timestampMillis: dynamicTimestampMillis)
    }

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()

            VStack(spacing: 18) {
                HStack {
                    Text(card.name)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .background(card.color, in: RoundedRectangle(cornerRadius: 16))

                Spacer()

                LoyaltyBarcodeView(card: card, height: card.barcodeFormat == .qr ? 280 : 200, qrContentOverride: fullscreenQrContent)

                Text(LoyaltyBarcode.displayNumber(for: card))
                    .font(.system(size: 24, weight: .bold, design: .monospaced))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)

                Text(card.barcodeFormat == .qr
                    ? l10n.text("俾收銀掃呢個 QR；掃唔到就俾上面個號碼佢輸入。", "Show this QR to the cashier to scan. If it doesn't scan, give them the number above.")
                    : l10n.text("俾收銀掃呢個條碼", "Show this to the cashier to scan"))
                    .font(.system(size: 14))
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)

                // v90 動態卡：刷新二維碼掣（撳一下用新時間戳再生成；靜態會員號碼
                // 繼續顯示喺上面，掃唔到嗰陣可以俾收銀手動輸入）
                if card.isDynamicQr, card.barcodeFormat == .qr {
                    Button {
                        dynamicTimestampMillis = LoyaltyBarcode.currentTimestampMillis()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 16, weight: .bold))
                            Text(l10n.text("刷新二維碼", "Refresh QR"))
                                .font(.system(size: 16, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 46)
                        .background(card.color, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if isMoneyBackCard(card) {
                    Text(l10n.text(
                        "易賞錢：掃描易賞錢 app 入面嘅 QR，或者輸入 11 位會員編號。如果 app 嘅 QR 係動態，可能會過期——儲分亦可以俾會員編號／電話收銀輸入；兌換積分要用返易賞錢 app 嘅 QR。",
                        "MoneyBack: scan the QR in the MoneyBack app or enter your 11-digit member ID. If the app QR is dynamic it may expire — for earning points you can also give the cashier your member number/phone; redeeming points needs the MoneyBack app QR."
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
                }
                if isYuuCard(card) {
                    Text(l10n.text(
                        "yuu：掃描 yuu app 入面嘅二維碼，或者輸入會員號碼／手機號碼。yuu 二維碼可能動態更新，掃唔到就俾號碼收銀儲分；兌換要用返 yuu app。",
                        "yuu: scan the QR in the yuu app or enter your member/mobile number. The yuu QR may refresh dynamically — if it doesn't scan, give the cashier your number to earn points; redeeming needs the yuu app."
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
                }

                Spacer()

                HStack {
                    Spacer()
                    Button(action: onDismiss) {
                        Text(l10n.text("關閉", "Close"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(RBColor.onCloseCancelButton)
                            .padding(.horizontal, 28)
                            .frame(minHeight: 46)
                            .background(RBColor.closeCancelButtonBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .onAppear {
            // 顯示條碼期間螢幕最光，離開還原
            originalBrightness = UIScreen.main.brightness
            UIScreen.main.brightness = 1.0
            // v90：每次打開全屏二維碼，動態卡用新時間戳重新生成
            dynamicTimestampMillis = LoyaltyBarcode.currentTimestampMillis()
        }
        .onDisappear {
            if let originalBrightness {
                UIScreen.main.brightness = originalBrightness
            }
        }
    }
}

// MARK: - 條碼圖

/// 白底黑條條碼圖（左右靜區）；唔合格式唔畫。
/// v90：qrContentOverride 有值嗰陣，QR 用嗰個內容畫（動態卡「卡號;時間戳」），
/// 否則用返卡號；Code 128／EAN-13 唔受影響。
private struct LoyaltyBarcodeView: View {
    let card: LoyaltyCard
    let height: CGFloat
    var qrContentOverride: String? = nil

    var body: some View {
        Group {
            switch card.barcodeFormat {
            case .qr:
                if let image = LoyaltyBarcode.qrImage(qrContentOverride ?? card.barcodeValue) {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(height: height)
                        .padding(14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                }
            case .code128:
                if let image = LoyaltyBarcode.code128Image(card.barcodeValue) {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                }
            case .ean13:
                if let modules = LoyaltyBarcode.ean13Modules(card.barcodeValue) {
                    Canvas { context, size in
                        let quiet = 10
                        let totalModules = modules.count + quiet * 2
                        let moduleWidth = size.width / CGFloat(totalModules)
                        var runStart = -1
                        for i in modules.indices {
                            if modules[i] && runStart < 0 { runStart = i }
                            if (!modules[i] || i == modules.count - 1) && runStart >= 0 {
                                let runEnd = (modules[i] && i == modules.count - 1) ? i + 1 : i
                                context.fill(
                                    Path(CGRect(
                                        x: CGFloat(quiet + runStart) * moduleWidth,
                                        y: 0,
                                        width: CGFloat(runEnd - runStart) * moduleWidth,
                                        height: size.height
                                    )),
                                    with: .color(.black)
                                )
                                runStart = -1
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
}

// MARK: - 原始掃描（相機／相簿／手動，唔做商品查詢）

private struct LoyaltyCardScannerView: View {
    @Environment(LocalizationManager.self) private var l10n
    let onScanned: (String, LoyaltyBarcodeFormat) -> Void
    let onDismiss: () -> Void

    @State private var manualValue = ""
    @State private var cameraErrorMessage: String? = nil
    @State private var statusNote: String? = nil
    @State private var selectedPhotoItem: PhotosPickerItem? = nil

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(RBColor.oceanBlueSolid, in: Circle())
                    Text(l10n.text("掃描卡上條碼", "Scan card barcode"))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                }

                ZStack {
                    #if targetEnvironment(simulator)
                    Color(hex: 0x1E242B)
                    #else
                    BarcodeScannerPreview(
                        torchEnabled: false,
                        onCameraError: { cameraErrorMessage = $0 },
                        onDetected: { _ in },
                        onDetectedWithType: { value, type in
                            onScanned(value, LoyaltyBarcode.format(fromScanType: type))
                        }
                    )
                    #endif

                    if let cameraErrorMessage {
                        Text(cameraErrorMessage)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
                            .padding(16)
                    } else {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Color(hex: 0x1BCBF2), lineWidth: 2)
                            .frame(width: 230, height: 130)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 240)
                .clipShape(RoundedRectangle(cornerRadius: 18))

                Text(l10n.text(
                    "請將會員卡條碼／QR 對準掃描框，或用相簿／手動輸入",
                    "Align the card barcode / QR in the frame, or use album / manual entry"
                ))
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)

                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Label(
                        l10n.text("相簿圖片掃條碼", "Scan Barcode from Album"),
                        systemImage: "photo.badge.plus"
                    )
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 14))
                }

                HStack(spacing: 8) {
                    TextField(
                        l10n.text("卡號／條碼內容", "Card number / barcode value"),
                        text: $manualValue
                    )
                    .font(.system(size: 16, design: .monospaced))
                    .foregroundStyle(.black)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))

                    Button(l10n.text("使用", "Use")) {
                        let value = manualValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !value.isEmpty {
                            onScanned(value, LoyaltyBarcode.detectFormat(value))
                        }
                    }
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 46)
                    .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 12))
                }

                if let statusNote {
                    Text(statusNote)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: "#F5B74D"))
                        .multilineTextAlignment(.center)
                }

                Spacer()

                HStack {
                    Spacer()
                    Button(action: onDismiss) {
                        Text(l10n.text("關閉", "Close"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(RBColor.onCloseCancelButton)
                            .padding(.horizontal, 28)
                            .frame(minHeight: 46)
                            .background(RBColor.closeCancelButtonBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            selectedPhotoItem = nil
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data),
                   let detected = await BarcodeAndAIService.detectBarcodeWithSymbology(in: uiImage) {
                    onScanned(detected.value, LoyaltyBarcode.format(fromSymbology: detected.symbology))
                } else {
                    statusNote = l10n.text(
                        "未在圖片中偵測到清晰條碼，請手動輸入卡號。",
                        "No barcode detected in image. Enter the card number manually."
                    )
                }
            }
        }
        .ignoresSafeArea(.keyboard)
    }
}

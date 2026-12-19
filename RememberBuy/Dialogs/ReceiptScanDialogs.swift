import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

// MARK: - v67 「收據掃描入單」（同 Android v54.19 一致，demo v3）
//
// 流程：掃描收據（影相／相簿）→ Gemini 辨識 → 結果 bottom sheet
// （逐行覆核＋儲存到手機／雲端備份／輸出 PDF／分享＋全部加入清單）。
// 收據記錄喺 ⋮ 選單入面睇得返。

// MARK: - 1. Receipt scan source picker (camera / album)
struct ReceiptScanSourceDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onScanned: (ScannedReceipt, UIImage) -> Void
    let onDismiss: () -> Void

    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var selectedPreviewImage: UIImage? = nil
    @State private var showCameraPicker = false
    @State private var showAlbumPicker = false
    @State private var isAnalyzing = false
    @State private var errorMessage: String? = nil

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#E84C8E"))
                            .frame(width: 40, height: 40)
                        Image(systemName: "receipt")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(l10n.text("掃描收據", "Scan Receipt"))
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
                            "對準收據影一張相，或者由相簿揀收據相，AI 會辨識店名、日期同每樣商品嘅數量同價錢，之後可以一次過加入清單。",
                            "Take a photo of a receipt or pick one from your album. AI will read the store, date and every item with quantity and price, then you can add them to your list in one go."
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
                                Text(l10n.text("正在辨識收據...", "Reading receipt..."))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(18)
                            .background(RBColor.darkCardElevated, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(RBColor.darkCardBorder, lineWidth: 1))
                        } else {
                            Button {
                                errorMessage = nil
                                startCameraFlow()
                            } label: {
                                Label(l10n.text("影收據相", "Take Receipt Photo"), systemImage: "camera")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Color(hex: "#E84C8E"), in: RoundedRectangle(cornerRadius: 14))
                            }

                            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                Label(l10n.text("由相簿揀收據相", "Pick Receipt from Album"), systemImage: "photo.badge.plus")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(RBColor.oceanBlueSolid, in: RoundedRectangle(cornerRadius: 14))
                            }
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
                "Info.plist 缺少相機權限設定（NSCameraUsageDescription），請重新執行 XcodeGen 或改用「由相簿揀收據相」。",
                "Missing NSCameraUsageDescription in Info.plist. Please regenerate project or use Pick from Album."
            )
            return
        }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            errorMessage = l10n.text(
                "此裝置或模擬器未配備可用相機，請改用「由相簿揀收據相」。",
                "Camera unavailable on this device/simulator. Please use Pick from Album."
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
                            "相機權限未開啟，已自動改為由相簿揀收據相；亦可前往「設定 → 記住買」開啟相機。",
                            "Camera permission denied. Opening the photo library instead; you can also enable Camera in Settings."
                        )
                        showAlbumPicker = true
                    }
                }
            }
        default:
            errorMessage = l10n.text(
                "相機權限未開啟，已自動改為由相簿揀收據相；亦可前往「設定 → 記住買」開啟相機。",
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
            let receipt = try await ReceiptRecognizer.recognizeReceipt(from: uiImage)
            onScanned(receipt, uiImage)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 2. Receipt scan result bottom sheet
private struct EditableReceiptLine: Identifiable {
    var id: String
    var checked: Bool = true
    var name: String = ""
    var qtyText: String = "1"
    var priceText: String = ""
    var totalText: String = ""
    var needsReview: Bool = false

    func toLine() -> ReceiptLineItem {
        let qty = Int(qtyText) ?? 1
        let unit = Double(priceText)
        let total = Double(totalText) ?? unit.map { $0 * Double(max(1, qty)) }
        return ReceiptLineItem(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            quantity: min(max(qty, 1), 9999),
            unitPrice: unit,
            lineTotal: total,
            rawText: name.trimmingCharacters(in: .whitespacesAndNewlines),
            needsReview: needsReview && unit == nil && total == nil
        )
    }

    static func from(_ line: ReceiptLineItem) -> EditableReceiptLine {
        EditableReceiptLine(
            id: line.id,
            checked: true,
            name: line.name,
            qtyText: String(line.quantity),
            priceText: line.unitPrice.map { trimMoney($0) } ?? "",
            totalText: line.lineTotal.map { trimMoney($0) } ?? "",
            needsReview: line.needsReview
        )
    }

    private static func trimMoney(_ value: Double) -> String {
        if value == value.rounded() && abs(value) < 1_000_000 {
            return String(Int(value))
        }
        return String(format: "%.2f", value)
    }
}

struct ReceiptScanResultSheet: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let receipt: ScannedReceipt
    let image: UIImage?
    let onDismiss: () -> Void

    @State private var editableLines: [EditableReceiptLine]
    @State private var isBusy = false
    @State private var statusMessage: String? = nil
    @State private var showFileExporter = false
    @State private var pdfDocument: ReceiptPDFDocument? = nil
    @State private var shareItems: [Any]? = nil
    @State private var showShareSheet = false
    /// v95 掃收據自動入存貨（Android v54.58）：預設關，開咗先入存貨。
    @State private var alsoAddToStorage = false

    init(receipt: ScannedReceipt, image: UIImage?, onDismiss: @escaping () -> Void) {
        self.receipt = receipt
        self.image = image
        self.onDismiss = onDismiss
        _editableLines = State(initialValue: receipt.lines.map { EditableReceiptLine.from($0) })
    }

    private func currentReceipt(checkedOnly: Bool = false) -> ScannedReceipt {
        let lines = editableLines
            .filter { !checkedOnly || $0.checked }
            .map { $0.toLine() }
            .filter { !$0.name.isEmpty }
        return ScannedReceipt(
            id: receipt.id,
            storeName: receipt.storeName,
            dateText: receipt.dateText,
            total: receipt.total,
            lines: lines,
            imageFileName: receipt.imageFileName,
            createdAtMillis: receipt.createdAtMillis,
            category: receipt.category
        )
    }

    private var checkedTotal: Double {
        editableLines.filter(\.checked).reduce(0.0) { sum, line in
            let qty = Double(Int(line.qtyText) ?? 1)
            let total = Double(line.totalText)
            let unit = Double(line.priceText)
            return sum + (total ?? (unit.map { $0 * max(1, qty) } ?? 0))
        }
    }

    private var hasPricedChecked: Bool {
        editableLines.contains { $0.checked && (Double($0.priceText) != nil || Double($0.totalText) != nil) }
    }

    // v91 底部掣固定＋安全區（Android v54.48 對齊）：之前成頁（包括最底
    // 「全部加入清單／關閉」）係一個撐到內容咁高嘅 VStack，底部只係固定
    // 14pt padding，冇留安全區高度，細機／多行收據嗰陣兩個掣俾手勢
    // 導覽列／Home indicator 遮住一半。而家改做：頂部固定，中間內容
    // （收據行＋合計＋四個動作掣＋提示）全部放喺一個可捲 ScrollView 入面，
    // 底部兩個掣固定喺下面唔跟住捲，下面留返安全區高度；成張 sheet
    // 最高 92% 屏幕高。行項目、合計、動作掣、提示、掣功能全部不變。
    var body: some View {
        GeometryReader { proxy in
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

                    HStack {
                        Text(l10n.text(
                            "掃描結果 — \(receipt.storeName.isEmpty ? l10n.text("未知店舖", "Unknown store") : receipt.storeName)",
                            "Scan Result — \(receipt.storeName.isEmpty ? "Unknown store" : receipt.storeName)"
                        ))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(RBColor.warmIvoryText)
                        Spacer()
                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(RBColor.warmSandSubtext)
                                .frame(width: 30, height: 30)
                                .background(RBColor.darkCardElevated, in: Circle())
                        }
                    }
                    .padding(.top, 12)

                    Text(l10n.text(
                        "請核對以下商品，可逐行修改或刪除；「待覆核」嘅行請補填價錢。",
                        "Please check each item — edit or delete rows as needed; fill in the price for rows marked for review."
                    ))
                    .font(.system(size: 13.5))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .padding(.top, 4)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if editableLines.isEmpty {
                                Text(l10n.text("未有可加入嘅商品行", "No items to add"))
                                    .font(.system(size: 16))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                    .padding(.top, 12)
                            } else {
                                VStack(spacing: 8) {
                                    ForEach($editableLines) { $line in
                                        ReceiptLineEditorRow(
                                            line: $line,
                                            onDelete: { editableLines.removeAll { $0.id == line.id } }
                                        )
                                    }
                                }
                                .padding(.top, 12)
                            }

                            HStack {
                                Text(l10n.text("合計", "Total"))
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                Spacer()
                                Text(hasPricedChecked ? String(format: "$%.2f", checkedTotal) : "—")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(RBColor.coralCTA)
                                    .monospacedDigit()
                            }
                            .padding(.top, 12)

                            Toggle(isOn: $alsoAddToStorage) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(l10n.text("同時加入存貨", "Also add to storage"))
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(RBColor.warmIvoryText)
                                    Text(l10n.text(
                                        "撳「全部加入清單」、「加入收據紀錄」或「儲存到手機」時，剔咗嘅商品同時入存貨；到期日係估計，可喺存貨頁修改。同一張收據只入一次。",
                                        "Checked items also go into storage when you add all, add to records, or save. Expiry dates are estimated and editable in Storage. Each receipt imports once."
                                    ))
                                    .font(.system(size: 12))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                }
                            }
                            .tint(RBColor.emeraldSolid)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.darkWarmBorder, lineWidth: 1))
                            .padding(.top, 12)

                            HStack(spacing: 8) {
                                ReceiptSheetActionButton(
                                    systemImage: "arrow.down.to.line",
                                    label: l10n.text("儲存到手機", "Save to Phone"),
                                    isDisabled: isBusy
                                ) { saveToPhone() }
                                ReceiptSheetActionButton(
                                    systemImage: "icloud.and.arrow.up",
                                    label: l10n.text("雲端備份", "Cloud Backup"),
                                    isDisabled: isBusy
                                ) { backupToDrive() }
                                ReceiptSheetActionButton(
                                    systemImage: "doc.text",
                                    label: l10n.text("輸出 PDF", "Export PDF"),
                                    isDisabled: isBusy
                                ) { exportPDF() }
                                ReceiptSheetActionButton(
                                    systemImage: "square.and.arrow.up",
                                    label: l10n.text("分享", "Share"),
                                    isDisabled: isBusy
                                ) { sharePDF() }
                            }
                            .padding(.top, 12)

                            if let statusMessage {
                                Text(statusMessage)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(RBColor.warmIvoryText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RBColor.coralCTA.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                                    .padding(.top, 10)
                            } else {
                                HStack(spacing: 6) {
                                    Image(systemName: "info.circle")
                                        .font(.system(size: 13))
                                    Text(l10n.text("價錢已記錄為實付價錢", "Prices are recorded as the actual paid prices"))
                                        .font(.system(size: 13.5))
                                }
                                .foregroundStyle(RBColor.coralCTA)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RBColor.coralCTA.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                                .padding(.top, 10)
                            }
                        }
                    }

                    // 固定底部掣：唔跟住內容捲，下面留返安全區高度。
                    // v96（Android v54.66 對齊）：第一行「全部加入清單」隔籬
                    // 加綠色「加入收據紀錄」（只記錄開支，唔入清單），
                    // 「關閉」移去下一行最右邊。
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Button {
                                addAllToList()
                            } label: {
                                Text(l10n.text("全部加入清單", "Add All to List"))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RBColor.coralCTA, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            Button {
                                addToReceiptRecord()
                            } label: {
                                Text(l10n.text("加入收據紀錄", "Add to Records"))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RBColor.emeraldSolid, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(isBusy)
                        }
                        HStack {
                            Spacer()
                            Button {
                                onDismiss()
                            } label: {
                                // v94：關閉掣深灰底白字（Android v54.56 對齊）
                                Text(l10n.text("關閉", "Close"))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(RBColor.onCloseCancelButton)
                                    .padding(.horizontal, 28)
                                    .padding(.vertical, 12)
                                    .background(RBColor.closeCancelButtonBg, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 6 + proxy.safeAreaInsets.bottom)
                }
                .padding(.horizontal, 18)
                .frame(maxHeight: proxy.size.height * 0.92, alignment: .top)
                // v94：sheet 底色跟淺色／暗黑切換（之前寫死白色，暗黑模式
                // 淺色字喺白底上面睇唔到，同 Android v54.52 灰白 bug 同類）
                .background(
                    RBColor.darkCardSurface,
                    in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                )
            }
        }
        .ignoresSafeArea(.keyboard)
        .fileExporter(
            isPresented: $showFileExporter,
            document: pdfDocument,
            contentType: .pdf,
            defaultFilename: ReceiptPdfExporter.pdfFileName(receipt: currentReceipt())
        ) { _ in }
        .sheet(isPresented: $showShareSheet) {
            if let items = shareItems {
                ReceiptActivityView(activityItems: items)
            }
        }
    }

    private func saveToPhone() {
        isBusy = true
        let record = currentReceipt()
        guard vm.saveReceiptRecord(record, image: image) != nil else {
            isBusy = false
            statusMessage = l10n.text("儲存失敗，請再試一次", "Save failed, please try again")
            return
        }
        let storageNote = alsoAddToStorage ? importCheckedToStorage() : ""
        if let image {
            Task {
                let photosOK = await vm.saveReceiptImageToPhotos(image)
                await MainActor.run {
                    let base = photosOK
                        ? l10n.text("已儲存到手機", "Saved to phone")
                        : l10n.text("收據記錄已儲存，相片未能存入相簿", "Receipt saved; photo could not be added to Photos")
                    statusMessage = storageNote.isEmpty ? base : base + " " + storageNote
                    isBusy = false
                }
            }
        } else {
            let base = l10n.text("已儲存到手機", "Saved to phone")
            statusMessage = storageNote.isEmpty ? base : base + " " + storageNote
            isBusy = false
        }
    }

    /// v95：剔咗嘅收據行入存貨，回傳狀態文字（到期日估計提示一併講明）。
    private func importCheckedToStorage() -> String {
        let checked = currentReceipt(checkedOnly: true)
        let result = vm.addReceiptLinesToStorage(receipt: checked, lines: checked.lines)
        if result.alreadyDone {
            return l10n.text("呢張收據之前已經入過存貨，唔會重複加入。", "This receipt was already added to storage.")
        }
        if result.added == 0 && result.updated == 0 {
            return l10n.text("冇剔選商品，未加入存貨。", "No checked items were added to storage.")
        }
        return l10n.text(
            "已加入存貨：新增 " + String(result.added) + " 項、更新數量 " + String(result.updated) + " 項；到期日係估計，可喺存貨頁修改。",
            "Storage updated: " + String(result.added) + " added, " + String(result.updated) + " quantity updated. Expiry dates are estimated and editable in Storage."
        )
    }

    private func backupToDrive() {
        isBusy = true
        let record = currentReceipt()
        // 先存喺手機，咁就算 Drive 失敗，收據都仲喺手機度；
        // 用返儲存後嘅記錄（已補上相片檔名），等上傳嗰陣搵到相片一齊上傳。
        guard let savedRecord = vm.saveReceiptRecord(record, image: image) else {
            isBusy = false
            statusMessage = l10n.text("儲存失敗，請再試一次", "Save failed, please try again")
            return
        }
        Task {
            do {
                try await vm.uploadReceiptToDrive(savedRecord)
                await MainActor.run {
                    statusMessage = l10n.text("已備份到 Google Drive", "Backed up to Google Drive")
                    isBusy = false
                }
            } catch {
                await MainActor.run {
                    statusMessage = l10n.text(
                        "雲端備份失敗（\(error.localizedDescription)），收據仍已儲存喺手機",
                        "Cloud backup failed (\(error.localizedDescription)); the receipt is still saved on your phone"
                    )
                    isBusy = false
                }
            }
        }
    }

    private func exportPDF() {
        let data = ReceiptPdfExporter.buildPDFData(receipt: currentReceipt(), image: image)
        pdfDocument = ReceiptPDFDocument(pdfData: data)
        showFileExporter = true
    }

    private func sharePDF() {
        let data = ReceiptPdfExporter.buildPDFData(receipt: currentReceipt(), image: image)
        let fileName = ReceiptPdfExporter.pdfFileName(receipt: currentReceipt())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            shareItems = [url]
            showShareSheet = true
        } catch {
            statusMessage = l10n.text("分享失敗，請再試一次", "Share failed, please try again")
        }
    }

    /// v96（Android v54.66 對齊）：只將收據存入收據紀錄／開支記錄計入
    /// 每月開支，唔將商品加入購物清單。記錄以收據 id 寫檔覆寫同一筆，
    /// 之後再撳「全部加入清單」都唔會重複計數；「同時加入存貨」開咗
    /// 一齊入存貨（同一張收據只入一次嘅去重不變）。sheet 唔閂。
    private func addToReceiptRecord() {
        isBusy = true
        let record = currentReceipt()
        guard vm.saveReceiptRecord(record, image: image) != nil else {
            isBusy = false
            statusMessage = l10n.text("儲存失敗，請再試一次", "Save failed, please try again")
            return
        }
        let storageNote = alsoAddToStorage ? importCheckedToStorage() : ""
        let base = l10n.text(
            "已加入收據紀錄，計入每月開支",
            "Added to receipt records and counted in monthly spending"
        )
        statusMessage = storageNote.isEmpty ? base : base + " " + storageNote
        isBusy = false
    }

    private func addAllToList() {
        guard !vm.lists.isEmpty else {
            statusMessage = l10n.text("請先建立至少一個清單，才能新增商品項目", "Please create at least one list first")
            return
        }
        let result = vm.addReceiptItemsToCurrentList(
            lines: currentReceipt(checkedOnly: true).lines,
            storeName: receipt.storeName
        )
        if let error = result.error {
            statusMessage = error
            return
        }
        if alsoAddToStorage {
            // 入咗存貨就唔即刻閂，等用家睇到新增／更新同估計到期日提示。
            statusMessage = importCheckedToStorage()
            return
        }
        onDismiss()
    }
}

private struct ReceiptActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct ReceiptSheetActionButton: View {
    let systemImage: String
    let label: String
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.system(size: 16))
                Text(label)
                    .font(.system(size: 11))
                    .lineLimit(1)
            }
            .foregroundStyle(RBColor.warmIvoryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RBColor.darkCardSurface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(RBColor.darkWarmBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

private struct ReceiptLineEditorRow: View {
    @Environment(LocalizationManager.self) private var l10n
    @Binding var line: EditableReceiptLine
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Button {
                    line.checked.toggle()
                } label: {
                    Image(systemName: line.checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(line.checked ? RBColor.coralCTA : RBColor.warmMutedHint)
                }
                .buttonStyle(.plain)

                TextField(l10n.text("商品名", "Item name"), text: $line.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(RBColor.warmIvoryText)

                TextField("1", text: $line.qtyText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 16))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .frame(width: 44)
                    .onChange(of: line.qtyText) { _, next in
                        line.qtyText = next.filter(\.isNumber).prefix(4).description
                    }

                TextField("$", text: $line.priceText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 16))
                    .foregroundStyle(RBColor.warmIvoryText)
                    .frame(width: 72)
                    .onChange(of: line.priceText) { _, next in
                        line.priceText = String(next.filter { $0.isNumber || $0 == "." }.prefix(10))
                    }

                Button(action: onDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(RBColor.warmSandSubtext)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
            }
            if line.needsReview {
                Text(l10n.text("待覆核 — 請補填價錢或修改名稱", "Needs review — please fill in the price or edit the name"))
                    .font(.system(size: 12))
                    .foregroundStyle(RBColor.reviewWashText)
                    .padding(.leading, 34)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            line.needsReview ? RBColor.reviewWash : Color.clear,
            in: RoundedRectangle(cornerRadius: 12)
        )
    }
}

// MARK: - 3. Receipt history (⋮ menu)
struct ReceiptHistoryDialog: View {
    @Environment(ShoppingViewModel.self) private var vm
    @Environment(LocalizationManager.self) private var l10n
    let onOpenReceipt: (ScannedReceipt) -> Void
    let onDismiss: () -> Void

    @State private var pendingDelete: ScannedReceipt? = nil

    private func dateLabel(for receipt: ScannedReceipt) -> String {
        if !receipt.dateText.isEmpty { return receipt.dateText }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: receipt.createdAt)
    }

    var body: some View {
        StandardNavDialog(
            // v94：標題 icon 紫色圓底＋收據圖（Android v54.52/v54.54 對齊）
            title: l10n.text("收據記錄", "Receipt History"),
            systemImage: "receipt",
            accentColor: RBColor.plumSolid,
            onDismiss: onDismiss
        ) {
            if vm.receiptHistory.isEmpty {
                Text(l10n.text("未有已儲存嘅收據", "No saved receipts yet"))
                    .font(.system(size: 16))
                    .foregroundStyle(RBColor.warmSandSubtext)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 12) {
                    ForEach(vm.receiptHistory) { receipt in
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(RBColor.coralCTA.opacity(0.18))
                                    .frame(width: 36, height: 36)
                                Image(systemName: "receipt")
                                    .font(.system(size: 17))
                                    .foregroundStyle(RBColor.coralCTA)
                            }
                            Button {
                                onOpenReceipt(receipt)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(receipt.storeName.isEmpty ? l10n.text("未知店舖", "Unknown store") : receipt.storeName)
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(RBColor.warmIvoryText)
                                        .lineLimit(1)
                                    Text("\(dateLabel(for: receipt)) · \(receipt.lines.count) \(l10n.text("項", "items"))")
                                        .font(.system(size: 14))
                                        .foregroundStyle(RBColor.warmSandSubtext)
                                }
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Text(receipt.displayTotal().map { String(format: "$%.2f", $0) } ?? "—")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(RBColor.warmIvoryText)
                                .monospacedDigit()
                            Button {
                                pendingDelete = receipt
                            } label: {
                                Image(systemName: "trash.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(RBColor.warmSandSubtext)
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
        .task { vm.refreshReceiptHistory() }
        .alert(
            l10n.text("刪除收據？", "Delete receipt?"),
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { receipt in
            Button(l10n.text("刪除", "Delete"), role: .destructive) {
                vm.deleteReceiptRecord(receipt)
                pendingDelete = nil
            }
            Button(l10n.text("關閉", "Close"), role: .cancel) {
                pendingDelete = nil
            }
        } message: { receipt in
            Text(l10n.text(
                "將會刪除「\(receipt.storeName.isEmpty ? l10n.text("未知店舖", "Unknown store") : receipt.storeName)」嘅記錄同相片，無法還原。",
                "This will delete the record and photo for '\(receipt.storeName.isEmpty ? "Unknown store" : receipt.storeName)'. This cannot be undone."
            ))
        }
    }
}

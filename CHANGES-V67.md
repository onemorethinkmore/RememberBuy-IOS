# CHANGES — v67 (2026-12-08)

Wong's iOS change: 將 Android v54.19 嘅「收據掃描入單」移植到 iOS（demo v3，2026-12-08 ~00:59 HKT 批咗）。

## What it does

- 首頁頂部圖示行最前加咗「掃描收據」掣（粉紅收據 icon），⋮ 選單亦有「掃描收據」同「收據記錄」入口（同 Android v54.19 一致）。
- 撳入去可以影收據相（重用現有 `CameraImagePicker` 相機流程）或者由相簿揀收據相（`PhotosPicker`）。
- 辨識重用現有 Gemini 圖片管道（Firebase AI Logic，gemini-3.8-flash 主力＋gemini-3.5-flash-lite 備援，SDK 失敗再行 REST：Firebase Vertex → Gemini Developer），收據專用 structured JSON prompt（店名、日期、逐行商品名／數量／單價／行總價／原文、總額）。價錢一律用字串傳再轉 Double，唔會作大。
- 認唔到嘅行唔會丟棄：會顯示做「待覆核」行（名 = 收據原文、價錢留空等用家補填），可以逐行改名、數量、價錢或者刪除。
- 結果 bottom sheet（`ReceiptScanResultSheet`，同 `CheapestNearbyDialog` 一樣嘅底頁樣式）：標題「掃描結果 — {店名}」；每行有 checkbox＋可改名／數量／價錢＋刪除；合計只計已打勾嘅行；提示「價錢已記錄為實付價錢」；底部係「取消」／「全部加入清單」。
- 四個動作掣（同 demo v3 一樣）：
  - **儲存到手機**：收據記錄（JSON）＋相片存入 app Documents/receipts/，相片亦會存入系統相簿（已有 `NSPhotoLibraryAddUsageDescription`，唔使改 project.yml）。
  - **雲端備份**：收據 JSON＋相片上傳去 Google Drive 做新檔案（`Receipt_<店名>_<時間戳>.json/.jpg`，新加 `BackupManager.uploadReceiptFile`；主備份檔唔郁）。需要 Google 登入，同手動 Drive 備份一樣；失敗會話返收據仍已儲存喺手機。實作上先將收據存入手機，再用儲存後嘅記錄（已補上相片檔名）上傳，確保相片一齊上傳到。
  - **輸出 PDF**：`ReceiptPdfExporter`（iOS `UIGraphicsPDFRenderer`，唔使新 dependency）第 1 頁係店名／日期／商品表／合計，第 2 頁係收據原相，經系統檔案選擇器儲存。
  - **分享**：同一份 PDF 寫入暫存目錄，經 iOS 分享表分享。
- **全部加入清單**：已打勾嘅行加入而家嘅清單，價錢記錄為實付價錢，`storeName` 設為收據店名。重複處理：清單上已有嘅未購同名物品唔會重複——有價錢就更新價錢，冇價錢就唔郁；同一張收據入面嘅同名行會先合併（數量相加）。未有清單就出提示，咩都唔加。
- **收據記錄**（⋮ 選單）：列出本地已存嘅收據（店名、日期、項目數、合計）。撳一張會重開結果頁（可以再輸出 PDF／分享／再加入清單）。刪除會一併刪埋相片（先確認）。
- 收據記錄只存手機（Documents/receipts/，一張收據一個 JSON＋一張 JPG）。取消掃描唔會留低檔案（相片只會喺「儲存到手機」嗰陣先寫入）。**Firestore 規則／schema 唔使改**，冇新 collection。

## How it is implemented

- 新加 `Models/ReceiptModels.swift`：`ReceiptLineItem`（名、數量、單價、行總價、原文、needsReview；`effectiveTotal()`）＋ `ScannedReceipt`（店名、日期、總額、行、相片檔名、建立時間毫秒；`computedTotal()`／`displayTotal()`）。兩個 struct 都有手寫 `init(from:)`，缺咗欄位會用預設值，唔會因為舊 JSON 而解碼失敗。
- 新加 `Services/ReceiptRecognizer.swift`：`recognizeReceipt(from:)`。先將相縮到 ≤1024px（重用 `BarcodeAndAIService.downscaleForUI`），再按次序試：Firebase AI SDK gemini-3.8-flash → SDK gemini-3.5-flash-lite → REST（Firebase Vertex 3.8／3.5-lite）→ REST（Gemini Developer 3.8／3.5-lite）；全程 45 秒上限。JSON 用 brace 抽取＋`Decodable` DTO 解析，價錢字串經 `parseMoney`（去 $、逗號、HK）轉 Double；唔係收據／搵唔到商品行會拋中文錯誤。App Check 失敗會有登記 debug token 嘅提示（同圖片搜尋一樣）。
- 新加 `Services/ReceiptStore.swift`：本地儲存（save/load/list/delete、相片存取）。取消掃描唔會留低檔案——相片只會喺「儲存到手機」嗰陣先寫入，所以唔使 discard 函數。
- 新加 `Services/ReceiptPdfExporter.swift`：`UIGraphicsPDFRenderer` PDF（A4；第 1 頁摘要表，第 2 頁原相）＋ `ReceiptPDFDocument`（`FileDocument`，俾 `fileExporter` 用）。
- 新加 `Dialogs/ReceiptScanDialogs.swift`：`ReceiptScanSourceDialog`（影相／相簿＋辨識中＋錯誤顯示，重用 `CameraImagePicker`）、`ReceiptScanResultSheet`（底頁：可改行、合計、四個動作掣、取消／全部加入清單）、`ReceiptHistoryDialog`（`StandardNavDialog` 列表＋刪除確認）。
- `Services/BackupManager.swift`：新加 `uploadReceiptFile(fileName:data:mimeType:)`（重用現有 `driveAccessToken`＋multipart 上傳；`uploadBackup`／`downloadBackup`／主備份檔唔郁）。
- `ViewModels/ShoppingViewModel.swift`：新加 `receiptHistory`＋`refreshReceiptHistory()`、`addReceiptItemsToCurrentList(lines:storeName:)`（合併邏輯同 Android 一致）、`saveReceiptRecord(_:image:)`、`deleteReceiptRecord(_:)`、`saveReceiptImageToPhotos(_:)`（`PHPhotoLibrary` add-only）、`uploadReceiptToDrive(_:)`。新加 `import Photos`／`import UIKit`。
- `Views/MainShoppingView.swift`：`ActiveNavDialog` 新加 `.receiptScan`／`.receiptHistory`；頂部圖示行最前加收據 icon；⋮ 選單加「掃描收據」／「收據記錄」；`dialogOverlay` 新加兩個 case；新加 `receiptResult`／`receiptResultImage` state＋結果底頁 overlay；選單底部版本徽章 v66.0 → v67.0。
- `Dialogs/FeatureDialogs.swift`：`AboutDialog` 標題 v66.0 → v67.0，功能簡介加咗「收據掃描入單」。
- **project.yml 唔使改**：新 Swift 檔喺 `RememberBuy/` 下面，XcodeGen 嘅 `sources: path: RememberBuy` 會自動包括；相機／相簿／寫入相簿權限說明已經喺 `info.properties` 入面。

版本：選單底部版本徽章 v66.0 → v67.0；`AboutDialog` 標題入面嘅 v66.0 → v67.0（兩個地方而家一致）。

## Static checks (this machine has no Xcode/Swift compiler; GitHub Actions/Codemagic build is the compile check)

- 6 個新檔案＋4 個改過嘅檔案全文讀回：改動位置（辨識、儲存、PDF、Drive 上傳、ViewModel 方法、對話框、圖示行／選單、版本號）完整；大括號／括號／方括號平衡。
- 殘留檢查：`v66.0` 喺全部 Swift 檔已經搵唔到；`Receipt`／`receiptResult`／`addReceiptItemsToCurrentList` 等新符號全部有定義有引用；`CameraImagePicker`／`BarcodeAndAIService.downscaleForUI`／`BackupManager.uploadReceiptFile`／`ReceiptStore.loadImage`／`ReceiptPdfExporter`／`ReceiptPDFDocument` 全部喺現有／新加檔案入面有定義。
- `performGoogleSignIn`、`uploadBackup`／`downloadBackup` 等現有符號冇改動；冇改 Firebase 規則／設定；冇改 Android；冇改 Codemagic。
- 已知同 Android 嘅差異：iOS「儲存到手機」會將相片存入系統相簿（Android 係存入 Downloads）；iOS「輸出 PDF」用系統檔案選擇器（Android 用 SAF picker）；其餘行為一致。

## Fix (2026-12-08 13:53 HKT, same v67.0 — no version bump)

- GitHub Actions run #69 FAILED：`ReceiptPdfExporter.swift` 漏咗 `import SwiftUI`，`FileDocument`／`ReadConfiguration`／`WriteConfiguration` 唔喺 scope 入面（3 個錯），連帶 `ReceiptScanDialogs.swift` 嘅 `.fileExporter` 冇合適多載（第 4 個錯）。`BackupManager.swift` 嘅 `RememberBuyBackupDocument` 有 `import SwiftUI`，所以冇事。
- 修正：`Services/ReceiptPdfExporter.swift` 加返 `import SwiftUI` 一行。其餘檔案唔郁。

## Fix 2 (2026-12-08 15:52 HKT, same v67.0 — no version bump)

- GitHub Actions run #70 同 Codemagic build #56 一齊 FAILED，兩個都係同一個錯：`ReceiptScanDialogs.swift:483:10` — `no exact matches in call to instance method 'fileExporter'`。`import SwiftUI` 嗰個 fix 已經生效（`ReceiptPdfExporter.swift` 零錯誤），淨返呢個呼叫位置嘅問題。
- 原因：`.fileExporter` 呢個多載要直接傳文件值（`document: D?`，D: FileDocument），但寫咗 `document: $pdfDocument`（Binding），編譯器將 D 推斷做 `Binding<ReceiptPDFDocument?>`，唔符合 `FileDocument`。同一個 app 入面 `FeatureDialogs.swift` 備份輸出嗰個 `.fileExporter` 傳 `document: backupDocument`（冇 `$`），所以冇事。
- 修正：`Dialogs/ReceiptScanDialogs.swift:485`，`document: $pdfDocument` → `document: pdfDocument`（刪走 `$` 一個字符）。其餘檔案唔郁。

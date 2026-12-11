# v88 — 影相權限拒絕自動改用相簿 ＋ 收據失敗重試分流核實

對齊 Android v54.45（GitHub 984aaed，2026-12-11）。Android 嗰邊修咗兩個 bug：(1) 影相「Permission Denial」— 拍照搜尋／收據掃描從來冇申請過 CAMERA 權限；(2) App Check「Too many attempts」＋收據失敗對話框「再試」開錯選擇器。iOS 檢查結果如下。

## 1. 相機權限 — iOS 本來已經正確，只補自動改用相簿 ✅（有改動）

- 核實：iOS 兩個拍照流程（`AIImageSearchDialog.startCameraFlow()`、`ReceiptScanSourceDialog.startCameraFlow()`）本來已經喺啟動相機之前檢查權限 — `NSCameraUsageDescription`（project.yml:63/89＋Info.plist 都有）、`UIImagePickerController.isSourceTypeAvailable(.camera)`、`AVCaptureDevice.authorizationStatus`，未決定就 `requestAccess`，拒絕就顯示友善提示。Android 嗰種「未申請權限就啟動相機 intent」嘅問題喺 iOS 唔存在。
- 唯一同 Android v54.45 嘅差距：拒絕權限嗰陣，Android 會自動改用相簿上載同一流程；iOS 之前只係顯示提示，要用戶自己撳相簿掣。今版補返：
  - 兩個對話框新增 `showAlbumPicker` 狀態＋`.photosPicker(isPresented:selection:matching:)`；權限被拒（即場拒絕／之前已拒絕）嗰陣，顯示提示之餘自動打開相簿揀相。
  - 提示文字改為「相機權限未開啟，已自動改為由相簿揀相；亦可前往「設定 → 記住買」開啟相機。」
  - 授權後即刻影返原本流程（拍照搜尋／收據掃描分開，唔會撈亂），同以前一樣。

## 2. 收據失敗對話框「再試」分流 — iOS 本來已經正確 ✅（無改動，核實咗）

- Android 嘅 bug：收據掃描失敗嗰陣，對話框標題同「再試」掣一律當圖片搜尋（撳「再試」會錯開圖片搜尋選擇器）。
- iOS 核實：收據掃描根本冇獨立失敗對話框 — 錯誤直接以紅字顯示喺 `ReceiptScanSourceDialog` 入面（標題本身已經係「掃描收據」，關閉掣係「關閉」），選擇器留喺原地，上面有「影收據相」＋「由相簿揀收據相」兩個掣，所以再試一定係開返收據來源選擇器，唔會開錯去圖片搜尋。
- 圖片搜尋嗰邊嘅「重新拍照 / 選擇其他圖片」掣亦係重置返同一圖片搜尋選擇器，冇撈亂。兩邊都唔使改。

## 3. App Check — iOS 唔郁

- Android v54.45 嗰 `ensureValidAppCheckToken` 30 秒冷卻節流係 Android Debug provider 專用；iOS 用 DeviceCheck，唔適用，今版完全冇掂 App Check。iOS 拍照搜尋頁本身有顯示 Debug Token 嘅卡（sideload 測試用），維持不變。

## 其他

- 版本：badge／About v87.0 → **v88.0**，零殘留；MARKETING_VERSION 維持 1.0.0。
- 驗證：改動檔案用識處理字串插值嘅檢查器掃過（v87 嗰次淨係數括號，走漏咗 `CouponStore.swift:154` 插值漏括號，今次唔會再犯同一個錯）；無本地 Swift compiler，編譯靠 Codemagic。

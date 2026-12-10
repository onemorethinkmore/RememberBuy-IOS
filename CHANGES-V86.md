# v86 — 每月開支統計改為浮動細視窗（Android v54.43 對齊）

## 更正（Wong 2026-12-10 澄清）

- 之前問題：v85 將「每月開支統計」改為 NavigationStack push 獨立新頁，但嗰頁仲係佔滿全屏，開住嗰陣成個主頁都睇唔到。Wong 澄清：要浮動細視窗，後面主頁見得到 — 唔係全屏頁，唔係標準全屏 Activity／新頁；撳下面 icon 開視窗，好似其他頁咁。
- 而家：
  - 新增 `ExpenseStatsFloatingWindow`（`ExpenseStatsDialog.swift`）：置中細窗＋半透明變暗背景（dim 0.55，同 Android v54.43 一致），四邊留空、20pt 圓角，後面主頁見得到；直向闊 92%／高 84%，橫向闊 72%／高 88%（闊上限 600pt）；撳視窗外面、頂欄返回掣、關閉掣都返主頁。
  - `ExpenseStatsDialog` 加 `floating` 參數：浮動視窗入面底色唔伸延去 safe area，等底色唔會畫出圓角卡外面；內容、頂欄（返回＋紅色圖表 icon＋標題＋關閉 X）不變。
  - v85 嗰 NavigationStack 已經拆走（佢只係為咗開支統計嗰 push 而加），`navigationDestination`／`fullScreenCover` 殘留清晒；開支統計而家經主頁 `.overlay` 開浮動視窗，同其他頁嘅浮動視窗一樣開法，蓋過底欄＋FAB。
  - 入口不變：底欄紅色圖表 icon 同 ⋮ 選單「每月開支統計」。
  - 開支內容／數據邏輯不變（今個月總額、同上月比較 %、6 個月柱圖、超市比例、空狀態；本地 `ReceiptStore`，唔經 Firestore；每次開頁重讀收據）。
  - 空狀態「掃描收據」掣：先關浮動視窗，再開收據掃描來源選擇（Android v54.43 對齊）。

## 其他

- 版本：badge／About v85.0 → v86.0；MARKETING_VERSION 維持 1.0.0。
- 驗證：靜態檢查通過（改動檔案大括號／括號平衡；冇殘留 `NavigationStack`／`navigationDestination`／`fullScreenCover`、冇殘留 v85.0）；無本地 Swift compiler，編譯靠 Codemagic。

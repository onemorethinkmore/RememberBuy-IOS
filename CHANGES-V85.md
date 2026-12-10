# iOS v85 — 每月開支統計改為獨立新視窗（Android v54.42 對齊）

Wong 2026-12-10 更正：開支統計唔要全屏覆蓋，要開新視窗。

## 改咗咩

- **開支統計改為獨立新視窗**：v84 用咗 `.fullScreenCover` 冚住主頁（同 Android v54.41 一樣），而家拆走，改用 `NavigationStack` push 開獨立新頁——iOS 嘅新視窗：
  - 主頁包喺 `NavigationStack` 入面；撳底欄紅色圖表 icon 或 ⋮ 選單「每月開支統計」就 push 入新頁。
  - 新頁有自己頂欄（返回＋紅色圖表 icon＋標題＋關閉 X，同 v78 嗰個自訂頂欄），系統導覽列已隱藏。
  - 推入嗰陣主頁底欄＋「新增」FAB 會一齊換走（佢哋係主頁內容一部分）；返回／關閉／向右滑就返主頁，主頁原封不動。
  - 空狀態撳「掃描收據」：先返主頁（pop），再開收據掃描來源選擇（Android v54.42 對齊）。
- 開支內容／數據邏輯不變：今個月總額、同上月比較 %、6 個月柱圖、超市比例、空狀態；本地 `ReceiptStore`，唔經 Firestore，冇分類拆分。每次開頁都會重讀收據。
- 其餘 v84 內容不變：格價頁語音入搜尋欄、主頁價格追蹤行先、今日特價百佳深藍／惠康深紅、地圖三間藥房標示。

## 驗證

- 靜態檢查通過（改動檔案大括號／括號平衡；冇殘留 `fullScreenCover` 開支統計、冇殘留 `activeDialog = .expenseStats`；版本 badge／About v85.0，零殘留）。
- 冇本地 Swift compiler，編譯靠 Codemagic（parent 觸發）。

# v87 — 價錢跌咗即刻通知 ＋ 優惠券到期提醒

Android v54.44 對齊（GitHub e03548b）。

## 1. 價錢跌咗即刻通知（價格追蹤）

- 對象：已經加入「價格追蹤」嘅商品（現有 watch list）。
- 觸發：任何一次新鮮查價發現價錢**低過上次記錄嘅價錢超過 $0.05**，即刻發本地通知，唔使等 6 小時背景嗰輪。手動查價（「立即檢查」）同 6 小時背景 worker 查價都一樣通知，共用同一去重路徑。新加入追蹤嗰陣唔計（未有「上次價錢」）。
- 通知內容：每件貨獨立一個通知 — 標題「價錢跌咗：〈商品名〉」，內容「〈邊間平〉 HK$舊價 → HK$新價」。撳通知開價格追蹤頁（新增 UNUserNotificationCenter delegate；之前撳通知只會開 App，唔會去指定頁）。
- 去重：同一件貨同一個新價，同一日最多通知一次；同一日再跌低啲（唔同新價）先會再通知。去重記錄存本地 UserDefaults（`rb_price_drop_notified_v1`，90 日清理，上限 200 條），唔同步。
- 限制：只計「相對上次記錄價錢下跌」；受「背景特價通知」總開關（`rb_price_monitor_bg_enabled`）同系統通知權限控制。呢個獨立通知係**額外**嘅 — 同一次下跌，現有嘅特價摘要通知（`價格追蹤提醒`）一樣會照發。
- 技術：`PriceNotificationService.evaluate` 新增回傳 `priceDrop`（舊價／新價／邊間平）；`notifyPriceDropIfNew`（`PriceDropDedup` 純去重）由 `runBackgroundPriceCheck` 同前景 `refreshAllPriceWatches` 共用。

## 2. 優惠券到期提醒（會員卡錢包）

- 入口：會員卡錢包新增「優惠券」分頁；⋮ 選單新增「優惠券到期提醒」鏡像入口（同錢包一樣紫色，Tag icon）；撳到期提醒通知會直接開錢包優惠券分頁。
- 加入優惠券（手動，v1 唔使條碼／QR）：商戶／品牌（快選：百佳、惠康、萬寧、屈臣氏、759阿信屋、易賞錢、yuu，或者手打）、名稱（必填）、到期日（圖形日曆選擇器，必填）、備註（可唔填）。
- 提醒：到期前 **3 日**同到期**當日**各發一次本地通知（一個通知列出最多 5 張券，撳入去開優惠券分頁）；同一張券同一種提醒唔重複發。觸發途徑有兩個：每日一次背景任務（`CouponReminderService` BGAppRefreshTask，有有效券先排程）＋開 App 時即刻檢查一次。
- 列表：有效券按到期日由近到遠排，顯示商戶、名稱、到期日同「仲有 N 日到期」／「今日到期」／「聽日到期」；已過期嘅券灰色顯示「已過期」，可以刪除；用咗嘅券可以撳剔標示「已使用」（再撳取消），已使用嘅券唔會再提醒。
- 儲存：本地 only — `Documents/loyalty_cards/coupons.json`（同會員卡 `cards.json` 同一個目錄、同一模式），永遠唔寫 Firestore、唔同步、唔 log。去重記錄存本地 UserDefaults（`rb_coupon_notified_v1`，60 日清理，上限 500 條）。
- 限制：提醒只係本地通知，唔係鬧鐘 — 如果部機殺咗 app 又冇開過，背景嗰輪先會發；刪除／用咗嘅券唔會再提醒；未設到期日唔可以儲存。背景任務實際執行時間由 iOS 系統決定。

## 其他

- 修正：Codemagic build #82 喺 `CouponStore.swift:154` 編譯失敗（`Cannot find ')' to match`／`Unterminated string literal`）— 嗰行字串插值 `\(CouponReminders.daysLabel(days: days)` 漏咗插值本身嘅收括號，補返做 `\(CouponReminders.daysLabel(days: days))`。其餘 v87 改動檔案已用識處理字串插值嘅檢查器逐個掃過，括號／引號全部平衡。
- 外觀／語言：沿用現有設計語言（錢包紫、⋮ 選單鏡像），暗黑模式＋自訂主色同繁體中文／英文一樣跟返主頁設定。
- 驗證：靜態檢查（改動檔案括號平衡）；無本地 Swift compiler，編譯靠 Codemagic。

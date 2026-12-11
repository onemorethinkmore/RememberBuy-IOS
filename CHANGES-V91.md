# v91（2026-12-11，Android v54.48 對齊）

## 1. 今日特價優惠牌截斷（修好）
- **iOS 本來都有同樣問題**：特價行下行入面，優惠牌 `Text` 用 `lineLimit(1)`＋`minimumScaleFactor(0.8)`，後面仲有一個 `Spacer()`，闊度唔夠嗰陣長優惠（例如「買2件$14.00」）會截到得「買…」（同 Android v54.48 嘅根因一樣）。
- **修正**（`TodaySpecialsDialog.swift`）：優惠牌 `lineLimit` 由 1 改為 2，加 `layoutPriority(1)`，等佢優先攞位、最多換兩行顯示完整文字。商品名繼續全闊置頂、＋掣位置不變。

## 2. 三頁頂部樣式跟「掃描收據」頁（每月開支／關鍵字特價／會員卡）
- **每月開支**（`ExpenseStatsDialog.swift`）：刪走頂欄返回箭嘴（呢頁本身冇粉紅底；右邊 X 本來已經係 34pt 圓灰底 `closeCancelButtonBg`，唔使改）；內容下面新增固定底部「取消」掣（同 `StandardNavDialog` 底部掣一樣款式，唔跟住內容捲）。浮動細視窗尺寸／dim／內容／入口不變。
- **關鍵字特價**（`KeywordSubscriptionsDialog.swift`）：呢頁用 `StandardNavDialog`，頂欄 X 本來已經係圓灰底、冇粉紅底、冇返回箭嘴，唔使改；底部原有「關閉」掣改做「取消」。
- **會員卡**（`LoyaltyWalletDialog.swift`）：同樣用 `StandardNavDialog`，頂欄已經啱，唔使改；底部原有「關閉」掣改做「取消」（會員卡／優惠券兩個分頁共用同一個對話框，一次改晒）。卡片展示／編輯內頁嘅返回／關閉掣唔喺今次範圍，冇改。
- 為咗唔影響其他用 `StandardNavDialog` 嘅頁（例如今日特價、收據記錄、外觀設定），`StandardNavDialog` 新加咗 `dismissLabel` 參數（預設「關閉」），淨係關鍵字特價同會員卡傳入「取消」。

## 3. 收據掃描結果頁底部掣俾畫面底邊遮住（修好）
- **iOS 嘅情況**：結果頁係 overlay 底 sheet，成頁係一個撐到內容咁高嘅 VStack，底部只係固定 14pt padding，冇留安全區高度；多行收據嗰陣兩個掣（「全部加入清單／關閉」）會俾手勢導覽列／Home indicator 遮住一半（同 Wong 喺 Android 截圖見到嘅一樣）。
- **修正**（`ReceiptScanDialogs.swift`）：中間內容（收據行＋合計＋四個動作掣＋提示）全部放喺一個可捲 ScrollView 入面，底部兩個掣固定喺下面唔跟住捲，下面留返安全區高度（`proxy.safeAreaInsets.bottom`）；成張 sheet 最高 92% 屏幕高。行項目、合計、四個動作掣、提示、掣本身嘅功能全部不變；結果頁頂欄 X 唔喺今次範圍，冇改。

## 其他
- 版本：v91.0（MARKETING_VERSION 維持 1.0.0）。
- 冇改 Firestore schema／rules；收據、卡片、關鍵字全部本地儲存不變。
- 上機請對照：今日特價長優惠顯示完整文字；三頁頂欄冇返回箭嘴、X 圓灰底、底部「取消」；用一張多行收據（6 行以上）測試，唔使捲兩個掣都完整可見、可撳。

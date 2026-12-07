# CHANGES — v64 (2026-12-07)

Wong's 7 iOS changes (mirroring Android v54.12 where noted; #3 skipped by Wong):

1. **首頁對調＋頂部留白**：直向首頁 `inlineQuickAddBar`（語音搜尋欄）同 `priceMonitorBanner`（價格追蹤卡）對調位置 — 而家語音欄喺上面，價格追蹤卡喺下面（橫向版維持不變）。直向 `VStack` 頂部 padding 由 10pt 加到 20pt（`MainShoppingView.swift`）。
2. **刪除零清單空狀態按鈕**：零份清單空狀態入面嗰個「+ 建立新清單」大按鈕已刪除（`categoryGroupsStack` 內；直向＋橫向共用同一個 view，所以一次過生效）。建立第一份清單仲可以用清單列上面嘅「+ 建立新清單」條狀按鈕、右下角「+ 新增」懸浮按鈕，或者喺語音搜尋欄輸入商品名。空狀態提示文字不變（條狀按鈕仍然存在）。
3. （Wong 跳過 #3，地圖修正唔做。）
4. **建立清單對話框 — 已經喺 v62 完成**：`CreateNewListDialog` 標題本身已經係「建立新清單」，底部亦已經係 [建立清單（左）][關閉（右）]（v62 做咗）。今次只係將文件開頭過時嘅註解「底部『取消』『建立清單』」更正為「底部『建立清單』『關閉』」。編輯清單對話框冇掂過。
5. **協作邀請碼改為 4 位隨機數字**：新建立／升級／重設嘅邀請碼由 8 位英數字改為 4 位數字（0000–9999）。
   - 雲端（已登入）：`FirestoreService.generateUniqueInviteCode(db:)`，每次查 `listInvites` 確保唔同現有碼撞（最多試 20 次，撞晒會報錯而唔係靜靜覆蓋；同 Android v54.12 一致）。`createSharedList` 及 `regenerateInviteCode` 兩個雲端產生點都改用佢。
   - 訪客模式（本機清單）：`ShoppingViewModel.generateLocalInviteCode()`，同樣 4 位數字，避開本機已有嘅碼。`upgradeActiveListToShared`、`createSharedList`、`regenerateInviteCode` 三個訪客分支都改用佢。
   - 加入流程：`FirestoreService.joinSharedList` 本來就冇長度檢查（只係大寫＋去空白再查 `listInvites` 文件）。但係讀回全文時發現 `ShoppingViewModel.joinSharedList` 其實有個 6–12 長度檢查（`guard normalized.count >= 6 && ... <= 12`）— 4 位碼會被佢擋住，呢個就係 v64 修正咗：而家接受「4 位數字」或「6–12 位英數字」，錯誤提示亦改為「請輸入 4 位數字或 6 至 12 位英數字邀請碼」（同 Android v54.12 一致）。舊碼繼續加入到。
   - 加入對話框提示文字由「輸入 6-12 位英數字邀請碼」改為中性嘅「輸入邀請碼」（`FeatureDialogs.swift`）。
   - `SharedList.inviteCode` 註解已更新（`ShoppingModels.swift`）。
   - **Firestore 規則唔使改**：`isValidInviteCode` 接受 4 位數字或 6–12 位英數字嘅規則已經喺 2026-12-07 09:04 HKT 部署咗去指定資料庫。
6. **⋮ 選單加固定帳戶列**：`moreMenuOverlay` 最頂（固定位置，喺 `ScrollView` 外面，捲動都唔會走）加咗帳戶列 — 藍色圓形 `person.2.fill` 圖示＋名稱文字。已登入顯示 Google 顯示名稱（無名就顯示 email）；未登入顯示「訪客模式」。名稱經 `ShoppingViewModel` 新增嘅 `accountDisplayName`／`accountEmail`（讀 `Auth.auth().currentUser`）提供；`isSignedIn` 本身已經係 `@Observable` 狀態，登入／登出會觸發重繪。冇加登入按鈕（Wong 只係要個名）。
7. **首頁三行收窄**：狀態 pills（全部／待購買／已購買）、商品種類 chips、商店種類 chips 之間嘅行距由 12pt 收窄到 4pt — 三行包咗入同一個 `VStack(spacing: 4)`（直向＋橫向都做咗）。其他行之間維持 12pt 不變。

版本：選單底部版本徽章 v63.0 → v64.0；`AboutDialog` 標題入面過時嘅 v54.0 → v64.0（兩個地方而家一致）。

## Static checks (this machine has no Xcode/Swift compiler; GitHub Actions/Codemagic build is the compile check)
- 5 個改過嘅檔案大括號全部平衡；括號經除去字串字面量後全部平衡（`ShoppingViewModel.swift` 原始 798/802 係字串入面嘅括號，v63 已有，唔係新問題；修正加入長度檢查後 code-only 係 766/766）。
- 殘留檢查：`0..<8`、`ABCDEFGHJKLMNPQRSTUVWXYZ`、`6-12 位英數字`、`建立新採購清單` 喺全部 Swift 檔已經搵唔到；新符號 `generateUniqueInviteCode`（FirestoreService 1 定義＋2 引用）、`generateLocalInviteCode`（VM 1 定義＋3 引用）、`accountDisplayName`／`accountEmail`（VM 定義，MainShoppingView 引用）、`moreMenuAccountName` 全部有定義有引用。
- `performGoogleSignIn` 等現有符號冇改動；冇改 Firebase 規則／設定；冇改 Android。
- 全文讀回 5 個改過嘅檔案，確認改動位置完整。

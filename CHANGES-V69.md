# CHANGES — v69 (2026-12-09)

iOS parity increment 2：將 Android v54.22「存貨低水位提醒」＋
v54.23「今日特價顏色／清單掣次序」＋ v54.28「加入掣轉圓形」
移植到 iOS（Wong 2026-12-09 07:37 HKT「跟住 iOS 都改埋」）。
核對 iOS 現況發現「今日特價」成個功能（Android v54.21）iOS 未有，
所以今版連功能一齊補返，篩選掣直接用 v54.23 新顏色。

## What it does

### 存貨低水位提醒（Android v54.22）
- 首頁價格追蹤卡／到期橫幅下面加淺藍色「存貨低水位」橫幅，
  只喺有存貨數量去到提醒水平先出現，顯示數量＋頭三件樣本
  （例如「米 剩1包」）。其他首頁 layout 不變（直／橫版都係）。
- 撳橫幅開低水位頁：頂部「自動加入購物清單」開關；所有存貨
  低水位排先並淺藍底突出，每行顯示剩餘數量、提醒水平 stepper
  （預設 1，0–99）；低水位行有綠色「加入清單」掣（附
  「存貨低水位（剩 X）」備註，加完變 ✓ 防重複）。
- 自動加入（開關開咗）：存貨跌到提醒水平自動加入目前清單，
  每個低水位 episode 只加一次；清單已有同名未購商品就跳過；
  數量升返高過水平就重置 episode，下次再跌會再加。
  檢查點：開 App、改存貨數量、新增存貨、改提醒水平、開開關。
- 提醒水平／開關／episode 記錄只存手機（同到期日一樣，
  Firestore storageItems rules 唔接受新欄位），唔同步。
  刪除存貨會一併清走對應設定。

### 今日特價（Android v54.21 功能 + v54.23 顏色）
- 首頁語音／快速加入欄縮短，旁邊加橙紅色「今日特價」掣
  （直／橫版都係，其他 layout 不變，同 Android 一致）。
- 特價頁：搜尋（品牌／商品名／分類）、連鎖店篩選掣連即時數量
  （全部／百佳／惠康）、OPW cat1 分類 chips（按優惠數排序）、
  每列店舖徽章＋商品名＋分類＋價錢＋優惠徽章＋綠色 + 掣；
  同一商品兩間都有優惠會出兩列相鄰方便比較
  （排序：分類 → 商品名 → 連鎖店）。
- 篩選掣永遠用連鎖店色：百佳藍 #005EB8、惠康紅 #E31837
  （未選 55% 透明度、選中實色），行內徽章實色，掣文字單行唔換行。
- 撳 + 加入目前清單：附特價、「百佳特價：買2件慳$4.00」備註
  同店舖標籤，OPW 分類對應返 app 分類；加完變 ✓。
  未有清單會提示先建立（同快速加入一致）。
- 數據唔使額外請求：用查價已經載入嘅消委會 OPW 目錄
  （session 快取）篩出百佳／惠康 offers。

### 清單掣次序（Android v54.23）
- 核對後 iOS 次序本身已啱：[清單][+建立新清單][編輯清單紫色
  鉛筆][刪除清單][多人協力最後]；今版補返「編輯清單只喺有
  目前清單先出現」（之前零清單都顯示）。

### 「加入」圓形掣（Android v54.28）
- 首頁語音／快速加入欄「加入」掣底由藥丸形轉圓形，
  同掃碼掣一樣大（36pt 圓底），珊瑚色不變，白字置中。

## How it is implemented

- 新加 `Services/LowStockStore.swift`：`LowStockSettings`
  （levels／autoAdd／autoAddedIds）本地儲存
  （Documents/low_stock/settings.json + UserDefaults 鏡像）。
- 新加 `Dialogs/LowStockDialog.swift`：低水位頁。
- 新加 `Dialogs/TodaySpecialsDialog.swift`：今日特價頁
  （LazyVStack 處理千幾列；OPW 分類 → app 分類對應表）。
- `Services/SupermarketPriceService.swift`：新 `TodaySpecial`
  model + `loadTodaySpecials()`；OPW index 加 itemCode／cat1 分類。
- `ViewModels/ShoppingViewModel.swift`：`lowStockSettings` 狀態同
  載入、`isLowStock`／`lowStockItems`、水平／開關 setter、
  `checkLowStockAutoAdd`（episode 去重＋同名未購跳過＋升返重置）、
  數量調整／新增／刪除存貨觸發檢查同清理。
- `Views/MainShoppingView.swift`：低水位橫幅（直／橫）、
  語音欄 + 今日特價掣 row、加入圓形掣、編輯清單顯示條件、
  兩個新 overlay、版本徽章 v68.0 → v69.0。
- `Dialogs/FeatureDialogs.swift`：About v68.0 → v69.0，
  功能簡介加低水位提醒／今日特價。
- **project.yml 唔使改**：新 Swift 檔喺 `RememberBuy/` 下面，
  XcodeGen 自動包括。冇改 Info.plist、Firestore rules／schema、
  Codemagic／GitHub Actions 設定，冇新 dependency。

版本：選單底部版本徽章 v68.0 → v69.0；`AboutDialog` 標題
v68.0 → v69.0（MARKETING_VERSION 維持 1.0.0，同以往一樣）。

## Static checks (this machine has no Xcode/Swift compiler; Codemagic build is the compile check)

- 改動檔案括號平衡（同 v68 對比增量平衡）；新符號全部有定義有引用；
  `v68.0` 喺 Swift 檔已經搵唔到。
- 同 Android 差異：今日特價入清單備註／分類對應同 Android 一致；
  iOS OPW 目錄係 session 快取（Android 6 小時檔案快取），
  開特價頁嗰陣如果未查過價會即時下載一次 OPW 目錄。
  低水位自動加入檢查點同 Android 效果一致（Android 用 home effect）。

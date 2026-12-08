# CHANGES — v68 (2026-12-09)

iOS parity increment 1：將 Android v54.20 嘅「價錢走勢圖」＋「存貨到期日」移植到 iOS（Wong 2026-12-09 01:49 HKT 指示記低新功能跟進 iOS 版；走勢圖係之後消委會歷史價回填 v54.25 移植嘅前置）。

## What it does

### 價錢走勢圖
- 本地價錢歷史：每次成功查價（前景「立即檢查」／加入追蹤嗰次查價／背景 BGAppRefreshTask 查價）就為嗰件追蹤商品記錄一個快照（惠康價／百佳價／最低價）。每件商品每日最多一個點，同日價錢有變先更新；保留最近 120 日、每件最多 150 個點。查唔到價唔記錄，唔會用舊價扮新數據，絕對唔補填假歷史（誠實本地累積，同 Android 一致）。
- 首頁價格追蹤輪播卡同價格追蹤管理卡：有 ≥2 個數據點先顯示迷你走勢線（sparkline）＋「過去30日最低 $X」。
- 撳追蹤商品（首頁輪播卡或管理卡）開「價錢走勢」頁：商品相／名、3 個月走勢圖（百佳藍線 #005EB8／惠康紅線 #E31837，斷線代表嗰日冇嗰間店價錢，最低點有「最低 $X」標記，月份標籤）、數據點數、目前價格（惠康／百佳兩行，最平有綠色「最平」徽章）＋過去30日最低、「已加入追蹤」掣（已追蹤所以停用，同 Android 一致）、「查看詳情」返去價格追蹤管理。歷史 0–1 個點會顯示註明話記錄累積緊。
- 移除追蹤商品會一併清走佢嘅本地歷史。

### 存貨到期日
- 存貨每行加咗日曆掣設定到期日：快選 +3日／+7日／+14日或者揀日期，可以清除；新增存貨表單亦可以設定到期日（選填）。
- 存貨行顯示到期標籤（例如「剩 3 天 (12/25)」／「今日到期」／「已過期 2 天」），過期紅色、3 日內橙色、其餘灰色。
- 首頁價格追蹤卡下面加「就快到期」橫幅：只喺有已過期或者 3 日內到期商品先出現（未購清單商品嘅到期日＋存貨本地到期日都計，同 Android 一致），顯示數量＋頭三件樣本（例如「牛奶 2日後 · 雞蛋 今日到期」）。
- 撳橫幅開「到期清單」：分「已過期」／「即將到期」兩組，每行有狀態點、剩餘日數、日期同來源徽章（清單／存貨）；撳清單商品開返編輯商品，撳存貨開存貨頁。
- 到期日只存手機，唔同步：Firestore `storageItems` rules 係嚴格 allowlist，唔接受 expiry 欄位，所以同 Android 一樣存本地，唔改 rules／schema。刪除存貨會一併清走本地到期日。

## How it is implemented

- 新加 `Models/PriceHistoryModels.swift`：`PriceHistoryPoint`（atMillis／wellcomePrice／parknshopPrice／lowestPrice，`effectiveLowest`）＋ `PriceTrendSummary`（過去 30 日最低＋最多 30 個 sparkline 點）。
- 新加 `Services/PriceHistoryStore.swift`：本地儲存（Documents/price_history/history.json + UserDefaults 鏡像，NSRecursiveLock 串行化前景／背景讀寫）；`recordSnapshot`（每日一點、120 日／150 點上限）、`loadAll`、`removeWatch`。
- 新加 `Services/StorageExpiryStore.swift`：本地儲存（Documents/storage_expiry/expiries.json + UserDefaults 鏡像）；`saveExpiry`／`clearExpiry`／`loadAll`／`daysUntilExpiry`（日曆日計）。
- 新加 `Dialogs/PriceTrendDialog.swift`：走勢頁（`StandardNavDialog`）、`PriceSparkline`、手畫 3 個月圖（SwiftUI Path，唔使新 dependency）；百佳藍 #005EB8／惠康紅 #E31837（`RBColor.parknshopBlue`／`wellcomeRed` 新 token）。
- 新加 `Dialogs/ExpiryListDialog.swift`：到期清單（已過期／即將到期分組）＋存貨行到期標籤／顏色 helper。
- `Services/PriceNotificationService.swift`：`evaluate` 成功查到價嗰陣記錄快照（前景刷新同背景查價共用，查唔到價唔記錄）。
- `ViewModels/ShoppingViewModel.swift`：`priceHistory`／`storageExpiries` 狀態同載入；加入追蹤記錄第一個快照；刷新後重新載入歷史；刪除追蹤／存貨清走對應本地數據；`setStorageExpiry`、`expiryListEntries()`（清單＋存貨合併）、`priceTrendSummary(for:)`；`addStorageItem` 加可選到期日參數。
- `Views/MainShoppingView.swift`：輪播卡 sparkline＋過去30日最低、撳卡開走勢圖（管理掣不變）、到期橫幅（直／橫版都喺價格追蹤卡下面）、走勢／到期清單 overlay；版本徽章 v67.0 → v68.0。
- `Dialogs/FeatureDialogs.swift`：價格追蹤管理卡 sparkline＋撳卡開走勢圖；存貨行到期標籤＋日曆掣＋到期日編輯彈窗（快選／揀日／清除）；新增存貨表單到期日選填；About v67.0 → v68.0，功能簡介加價錢走勢圖／存貨到期提醒。
- **project.yml 唔使改**：新 Swift 檔喺 `RememberBuy/` 下面，XcodeGen `sources: path: RememberBuy` 自動包括。冇改 Info.plist、Firestore rules／schema、Codemagic／GitHub Actions 設定，冇新 dependency。

版本：選單底部版本徽章 v67.0 → v68.0；`AboutDialog` 標題 v67.0 → v68.0（兩個地方一致；MARKETING_VERSION 維持 1.0.0，同以往一樣）。

## Static checks (this machine has no Xcode/Swift compiler; GitHub Actions/Codemagic build is the compile check)

- 改動檔案全文讀回檢查；大括號平衡（同 v67 對比增量平衡）；新符號全部有定義有引用；`v67.0` 喺 Swift 檔已經搵唔到。
- 已知同 Android 嘅差異：走勢線顏色用百佳藍／惠康紅（Android v54.20 原本惠康橙／百佳紅，之後 v54.23 店舖色已改藍／紅，iOS 直接跟新色）；iOS 存貨本身冇編輯表單，所以到期日用行上面嘅日曆掣＋彈窗設定（Android 喺存貨編輯框入面）；到期清單撳存貨行開存貨頁（Android 開存貨編輯框）。其餘行為一致。
- 歷史由 v68 起累積：裝咗之後要查幾次價（唔同日子）先有線睇；消委會歷史價回填係之後嘅 parity increment，今版冇。

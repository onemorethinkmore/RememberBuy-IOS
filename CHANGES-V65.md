# CHANGES — v65 (2026-12-07)

Wong's 3 iOS changes (全部喺同一個版本）：

1. **「附近邊間最平」（由 Android v54.16 移植）**：商品卡下面加綠色最平價錢行，撳開底部比較表。
   - 價錢只嚟自消委會 OPW 指數（每間連鎖店嘅網上價：惠康／百佳），唔掂惠康／百佳即時網站，亦唔用參考價。`SupermarketPriceService.findBestOpwMatch(query:)`（新加）將 Android 嘅 `searchOpwSafe` 移植過嚟：OPW JSON 全份載入一次之後喺記憶體入面查、token 配對（多 token 先要全部命中，唔得就試內容 token、再試容許少一個）、HK 變體正規化（佰→百、蕃→番…）、評分排序（完整命中 +60、雙店齊全 +25），有效價錢係特價均價優先（「買2件$14」→ 總價／件數；「買2件慳$4」→（現價×件數−慳咗）／件數），否則現價。搵唔到就冇價錢，唔會作價。
   - 新檔案 `Models/CheapestNearbyModels.swift`（`ChainPrice`／`NearbyBranchOption`／`CheapestNearbyLine`、`normalizeCheapestName`、`chainTitle`、`formatShortPrice`（"$32"／"$32.5"）、`formatKmDistance`（永遠 1 個小數公里）、`buildNearbyOptions`（每間有價錢嘅連鎖店一行，按價錢由平到貴排；有定位就帶最近分店＋距離）、`cheapestLineFor`、`formatDistanceLabel`（地圖用：1000 米以下顯示米，否則公里）— 全部同 Android 一致。
   - `ShoppingViewModel` 新加 `cheapestNearbyLocator`（獨立 `StoreLocatorService` 實例）、`cheapestNearbyPrices`（今次 session 嘅快取，以 normalize 後嘅商品名做 key）、`ensureCheapestNearbyData(itemNames:)`（每 session 做一次：OPW 價錢＋定位＋分店表；定位只喺已經授權嗰陣先攞，**首頁絕對唔彈權限**）、`refreshCheapestNearbyLocation()`（比較表「開啟定位」按鈕先會彈權限）、`cheapestNearbyOptions(for:)`／`cheapestNearbyLine(for:)`（即時由價錢＋分店表＋定位計出嚟，定位一到自動更新，唔使手動重計）。
   - `MainShoppingView.swift`：商品卡日期行下面加綠色行（`mappin.and.ellipse` ＋「附近最平：百佳 $32 · 0.8km」；冇定位就唔顯示距離；有價錢先顯示；已購唔顯示；撳開比較表）。首頁 `.task`＋`.onChange(of: vm.activeItems.map(\.name))` 預載 OPW 價錢（重覆叫安全，已經快取／載入緊嘅名會跳過）。
   - 新對話框 `CheapestNearbyDialog`（`FeatureDialogs.swift`，底部彈出式）：標題「附近邊間最平 — ＜商品名＞」＋提示「價錢為連鎖店網上價，個別分店或有差異」；行按價錢由平到貴排，最平嗰行淺綠底＋綠邊＋「最平」徽章；每行顯示分店名＋該連鎖店價錢＋分店距離（價錢按連鎖店計，唔係按分店計），下面顯示地區；冇定位嗰陣行只顯示連鎖店名＋價錢，下面有「未有定位，只顯示各連鎖店價錢」＋珊瑚色「開啟定位」按鈕；底部「關閉」按鈕。價錢資料本身係空嗰陣顯示「呢件貨暫無格價資料」（正常情況下唔會見到，因為冇價錢就唔會有綠色行）。
   - **Firestore 規則／schema 唔使改**：呢個功能唔寫入 Firestore。直向＋橫向共用同一個商品卡，所以一次過生效。
2. **地圖同 Android 睇齊（Wong 21:09 HKT 要求）**：對照 Android 地圖對話框之後，iOS 本來已經有大部份嘢（標頭計數＋全部／百佳／惠康 filter chips、搜尋欄＋地區快選 chips、地圖上面 百（藍）／惠（紅）標記＋綠色「我」圖例＋「我的位置」按鈕、分店詳情卡：連鎖店徽章＋地區 chip＋距離＋詳細地址＋營業時間＋電話＋「複製地址」＋「Google 地圖導航」、分店列表按距離排、撳標記／列表揀分店）— 今次補返爭嗰啲：
   - **分店數目（pageSize＋去重＋快取）**：`StoreLocatorService.fetchParknShopStores` 嘅 PnS API `pageSize=400` → `1000`（同 Android 一致，目標係 Android 嗰 491 間：百佳 130＋惠康 361）。去重邏輯由舊嘅經緯度門檻（55 米內乜都合併）改為 Android v54.12 嗰套：用 haversine 計米數，35 米內**都要名相似先合併**（同一商場可以有兩間同品牌分店，例如 TASTE + PARKnSHOP，唔可以齋靠距離合併），90 米內同樣要名相似；名相似判斷（`sameBranchLikely`）包括通用名（淨係得品牌名，例如 OSM 淨係寫「惠康」）、名互相包含、名包含對方地區名（iOS 冇 Android 嘅 subDistrict 欄位，用 district 代替）。iOS 唔記每間分店嘅來源，所以 90 米規則一律用名相似把關（等同 Android 嘅跨來源規則）。`normalizeStoreName` 已刪除（由 `sameBranchLikely` 取代）。
   - **分店表磁碟快取 v3**：`hk_supermarket_stores_v3.json`（caches 目錄，7 日有效；同 Android 檔名＋TTL 一致）。`SupermarketStore` 加咗 Codable（extension 實現，經緯度分開存，memberwise init 唔受影響）。`loadAllHKBranches()` 而家先讀記憶體／磁碟快取，冇先至拉網絡；拉唔到新資料就用過期快取頂住（好過得返 100 間 baseline）；加咗 `isLoading` 保護，VM 同地圖對話框同時叫都唔會重覆拉網絡。地圖右上角重新整理按鈕（forceRefresh）維持不變。
   - **最近分店推薦卡**：地圖對話框詳情區頂部新加「根據你的位置推薦最近分店」— 最近百佳＋最近惠康各一張卡（「最近百佳」＋距離＋分店名；距離 1000 米以下顯示米，否則公里），撳卡即揀嗰間分店＋地圖對中放大；已揀嗰張卡用連鎖店色高亮。冇定位嗰陣顯示藍色提示卡「開啟定位即可顯示你的位置及推薦最近百佳、惠康分店」＋「立即定位」按鈕（被拒絕嗰陣地圖上面已經有紅色提示＋「設定」按鈕，唔重覆顯示）。
   - **定位一到自動揀最近分店**（同 Android 一致）：`onChange(of: locator.userLocation)` 而家喺定位到達嗰陣自動揀最近嗰間（百佳／惠康之中最近嗰間），除非用戶已經手動揀過（撳標記／列表／推薦卡會記低）或者正在搜尋。
   - 注意：iOS 數目未必同 Android 嘅 491 完全一樣，因為 iOS 額外拉 Overpass OSM 分店（Android 都有，但來源組合唔同），而且首次要等網絡拉返先有完整數目；快取寫入後下次冷啟動即刻有。
3. **⋮ 選單加「登入」按鈕（由 Android v54.14 移植；v64 嗰陣刻意冇做，而家 Wong 要求加返）**：`MainShoppingView.swift` 嘅 `moreMenuOverlay` 帳戶列最右邊，未登入嗰陣加珊瑚色（#FF6B4A，同 Android `CoralCTA` 一致）圓角藥丸「登入」按鈕（白色粗體字，橫向 padding 14pt）。撳落去閂選單，再用現有嘅 iOS Google 登入流程（`vm.signInWithGoogle()`，同協作對話框用緊同一個，冇新造 auth 流程；登入失敗／取消唔會有額外提示，同 Android 一致）。已登入狀態維持 v64 不變（顯示 Google 名稱／email，冇按鈕）。

版本：選單底部版本徽章 v64.0 → v65.0；`AboutDialog` 標題入面嘅 v64.0 → v65.0（兩個地方而家一致）。

## Static checks (this machine has no Xcode/Swift compiler; GitHub Actions/Codemagic build is the compile check)
- 6 個改過／新增嘅檔案大括號全部平衡；括號經除去字串字面量後全部平衡。
- 殘留檢查：`v64.0`、`pageSize=400`、`normalizeStoreName` 喺全部 Swift 檔已經搵唔到；新符號 `findBestOpwMatch`（SupermarketPriceService 定義，VM 引用）、`ChainPrice`／`NearbyBranchOption`／`CheapestNearbyLine`／`buildNearbyOptions`／`cheapestLineFor`／`formatShortPrice`／`formatKmDistance`／`formatDistanceLabel`（CheapestNearbyModels.swift 定義，VM／對話框引用）、`cheapestNearbyLocator`／`cheapestNearbyPrices`／`ensureCheapestNearbyData`／`refreshCheapestNearbyLocation`／`cheapestNearbyOptions`／`cheapestNearbyLine`（VM 定義，MainShoppingView／CheapestNearbyDialog 引用）、`CheapestNearbyDialog`（FeatureDialogs 定義，MainShoppingView 引用）、`nearestByChain`／`nearestStoreCard`／`didManuallySelectStore`（SupermarketMapDialog 內部）、`sameBranchLikely`／`isGenericStoreName`／`haversineMeters`／`readCachedStores`／`writeCachedStores`（StoreLocatorService 內部）全部有定義有引用。
- `performGoogleSignIn` 等現有符號冇改動；冇改 Firebase 規則／設定；冇改 Android；冇改 Codemagic。
- 全文讀回 6 個改過／新增嘅檔案，確認改動位置完整。

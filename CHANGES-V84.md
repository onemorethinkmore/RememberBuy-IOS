# iOS v84 — 格價頁語音改做搜尋 + 首頁橫幅置頂 + 今日特價牌色 + 開支統計獨立全屏 + 地圖加三間藥房

對齊 Android v54.41（GitHub 9ddbf02）。

## 1. 格價頁語音 = 搜尋，唔係加入清單

- 之前：格價頁語音辨識結果經 `onVoiceResult` 交返主頁，開 `VoiceShoppingDialog` 解析並加入購物清單——喺格價頁講「鮮奶」，會無啦啦加件「鮮奶」入清單。
- 而家：`SupermarketPriceDialog` 嘅語音列直接將辨識結果填入 `keyword` 搜尋欄並即刻 `performSearch()`（用返現有格價搜尋）；`onVoiceResult` 參數已移除。主頁語音新增流程（`VoiceShoppingDialog` 解析加入）原封不動。
- 語音 pill、語言選擇（粵語 zh-HK／國語 zh-TW／英語 en-US）、聆聽中 UI 全部不變。

## 2. 首頁橫幅置頂

- 「價格追蹤」`priceMonitorBanner` 同「到期提醒」`expiryReminderBanner` 移到首頁直屏最頂，價格追蹤第一、到期提醒第二，喺語音新增 bar 上面。低水位橫幅位置不變（語音新增 bar 下面）。
- 橫屏左欄本來已經係兩個橫幅行先，唔使改。

## 3. 今日特價連鎖 pill 永遠全色

- 之前：`chainPill` 將未選中嘅連鎖 pill 減淡到 alpha 0.55，所以見到淺藍／淺粉紅。
- 而家：百佳 pill 永遠深藍 `#005EB8`、惠康 pill 永遠深紅 `#E31837`，選中定未選中填充色都一樣；選中加 2pt 白色邊、未選中 1pt 同色邊區分。「全部」pill 完全不變。

## 4. 每月開支統計係真正獨立全屏視窗

- 之前：`ExpenseStatsDialog` 經 `dialogOverlay` 呈現；雖然本身係全屏內容，但 v83 導覽列移到底部之後，開住開支統計嗰陣底部導覽列／新增 FAB 嘅區域仍然喺下面。
- 而家：改用 `.fullScreenCover` 呈現（`activeDialog == .expenseStats`），蓋過底部導覽列同 FAB；`dialogOverlay` 嘅 `.expenseStats` case 改為 `EmptyView`，唔會重疊兩層。開支統計頁本身不變：自己頂欄（返回＋標題＋關閉）、內容同掃收據入口原封不動。喺統計頁撳掃收據會關閉全屏再開收據掃描對話框。

## 5. 格價藥房：冇加任何連鎖（同 Android v54.41 研究結論一致）

格價比較維持只有惠康／百佳兩間，冇加任何藥房，亦冇虛構價錢、冇爬蟲：

- **消委會 OPW**：只覆蓋超級市場，冇藥房價錢數據。
- **萬寧 Mannings**：官網係 Adobe Commerce（GraphQL），即使帶瀏覽器 User-Agent 都被 Varnish 回 403，攞唔到價錢。
- **屈臣氏 Watsons**：官網有機械人防護，回 403；亦冇公開 API，只有收費嘅第三方爬蟲服務。
- **龍豐 Lung Fung**：`eshop.lungfung.hk` 冇公開搜尋 API；而且佢賣嘅係自家品牌／平行進口貨，同 OPW 嘅商品對唔上，價錢唔可以直接比較。
- 所以呢版格價 UI 完全冇改（刻意唔加任何藥房提示／佔位），只係喺呢份 CHANGES 記錄原因。

## 6. 地圖加三間藥房：萬寧、屈臣氏、龍豐

- 地圖連鎖由 7 間變 10 間：`StoreBrand` 加咗 `mannning`、`watsons`、`lungFung`，`chainTitle` 係萬寧／Mannings、屈臣氏／Watsons、龍豐／Lung Fung。
- 品牌色：萬寧橙 `#FF8300`、屈臣氏青 `#00A0B0`、龍豐深紅 `#C8102E`。地圖 pin 字母：萬寧 `M`／`萬`、屈臣氏 `屈`（英文 `W` 已經係惠康，所以用 `屈` 字避免混淆，同 Android 一致）、龍豐 `L`／`龍`。
- 即時查詢：`fetchOverpassPharmacyStores`，同 759／佳宝細查詢一樣模式（`shop` 任意類型，`name`／`brand` 配對 萬寧|Mannings／屈臣氏|Watsons／龍豐|Lung Fung，全港 bbox），同其他 Overpass 查詢平行跑，用返現有 mirror 列表。`classifyBrand()` 加咗三間藥房嘅配對（名夠明確，喺通用規則之前檢查）。
- 內置快照：新檔案 `OsmFallbackPharmacy.swift`（由 Android `osm_fallback_pharmacy.json` 直接轉做 Swift literal，185 間，2026-12-10，OSM／ODbL）：萬寧 102、屈臣氏 66、龍豐 17。**注意：OSM 覆蓋唔完整**——實際分店數目多過呢個快照（尤其萬寧／屈臣氏全港有幾百間），快照只係喺即時查詢攞唔到／攞得太少嗰陣頂住先，唔係完整分店名單。
- 補底邏輯同 759／佳宝一樣：`withFallbackTopUp` 擴展到三間藥房，即時數量低過門檻就用快照頂上（萬寧 20、屈臣氏 10、龍豐 5），`isSameBranch` 處理即時同快照重疊。
- 地圖對話框：連鎖篩選、件數、圖例同 markers 經 `StoreBrand.allCases` 自動包括三間；marker 撳落去一樣顯示名／地址／距離；每間連鎖店最近分店一樣包括藥房。`isCompleteStoreSet` 由 7 間改為 10 間（要 10 間齊先算完整，唔完整嘅 live set 唔會寫入 7 日檔案快取；舊 v5 快取得 7 間，會自動判定唔完整再拉網絡）。
- 冇掂嘅嘢：格價比較（上面第 5 項，維持惠康／百佳兩間）；「附近邊間最平」推薦維持百佳／惠康（`buildNearbyOptions` 只用兩間連鎖嘅價錢）。

## 其他

- 版本：badge / About v83.0 → v84.0；MARKETING_VERSION 維持 1.0.0。
- 驗證：靜態檢查（改動檔案大括號／括號平衡、v83.0 零殘留）；無本地 Swift compiler，編譯靠 Codemagic。

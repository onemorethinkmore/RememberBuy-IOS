# 「記住買」iOS Sideload Debug 版說明（只供自己測試）

日期：2026-12-03
用途：解決免費 Apple ID sideload 版「拍照／圖片上傳搜尋商品價錢」出現 403 嘅問題。
**警告：呢版只適合你自己部 iPad／iPhone 測試，唔好用嚟上 App Store、唔好派俾其他用戶。正式版要轉返 App Attest。**

## 點解原本會 403（已喺 Firebase Console 核實，2026-12-03）

用 onemorethinkmore@gmail.com 登入 Firebase Console 唯讀檢查結果：

- iOS 用緊 Firebase project **rememberbuy-ios（853954834979）**，iOS app `com.rememberbuy.ios` 同 GoogleService-Info.plist 對得上，AI Logic（Gemini Developer API）已啟用。
- 但 App Check → Apps 入面，iOS app 係「未註冊」，debug token 數量係 0。
- App Check → APIs 入面，Firebase AI Logic 係 Baseline 未強制執行（2027-01-21 先強制）、Replay protection 已停用。
- Google Cloud 入面相關 API 已啟用，但 iOS API key 嘅 allowlist 有 firebasevertexai、冇 generativelanguage，所以 code 入面直連 Gemini 嗰條 fallback 會俾 key restriction 擋。
- App Check API 指標見到 ExchangeAppAttestAttestation 1 次、100% 錯誤：免費 sideload 過唔到 App Attest。
- Android 版 remember-buy 入面 Android app 已用 Fraud Defense 註冊 App Check，攞到有效 token，所以 Android 正常。
- voltaic-inn-189016 係舊帳戶 zero908@gmail.com 喺 Google AI Studio 開發到一半嘅 project（Wong 2026-12-03 確認）；專案 ZIP 轉去新帳戶 onemorethinkmore@gmail.com 繼續開發之後，Firebase 喺新帳戶開咗 rememberbuy-ios / remember-buy，所以用新帳戶登入見唔到 voltaic-inn-189016，以 rememberbuy-ios 為準。README_XCODE_SETUP.md 已喺清理版（v2）改返正確 project，詳見 PROJECT-MAPPING.md。

## 呢版改咗咩（3 個檔案 + v2 文件清理）

v2（2026-12-03 清理版，取代之前嗰份 sideload debug ZIP）：程式碼同 sideload debug 版一樣，只改文件同註解——`README_XCODE_SETUP.md` 改返用 rememberbuy-ios（唔再叫人去 voltaic-inn-189016 開 iOS App）、`Package.swift` 註解改返 rememberbuy-ios、新增 `PROJECT-MAPPING.md` 講清舊／新帳戶三個 project 嘅對照。CI build 結果同上一版一樣，唔使因為文件清理而改任何 Firebase 設定。

1. `RememberBuy/App/RememberBuyApp.swift`
   - 加咗 `useSideloadDebugProvider = true`：Release build 都強制用 AppCheckDebugProvider，唔再用 App Attest。
   - 正式版將佢改返 `false` 就會行返原本 DEBUG 用 Debug、Release 用 App Attest 嘅邏輯。

2. `RememberBuy/Dialogs/FeatureDialogs.swift`
   - 加 `import FirebaseAppCheck`。
   - 刪走寫死嘅假 debug token，改為用 `AppCheckDebugProvider(app:)?.currentDebugToken()` 顯示部機真 token。
   - Token 卡下面加咗登記步驟說明。

3. `RememberBuy/Services/BarcodeAndAIService.swift`
   - 403 時嘅提示文字改為叫你去登記真 Debug Token，唔再建議將 Generative Language API 加落公開 Firebase iOS key。

冇改：Firebase project、GoogleService-Info.plist、bundle ID、CI workflow、其他功能。

## 使用步驟

1. 將呢份專案推上 GitHub / Codemagic，同之前一樣 build unsigned IPA，再用 Sideloadly 裝入 iPad（免費 Apple ID，7 日要重簽）。
2. 開 App，去「拍照／上載圖片」嗰個畫面，下面會見到「測試版 App Check Debug Token」卡，入面嗰串就係部機真 token。撳「複製 Token」。
3. 用電腦開 Firebase Console，登入 **onemorethinkmore@gmail.com**，揀 project **rememberbuy-ios**。
4. 左邊揀 App Check → Apps → `com.rememberbuy.ios` 右邊 ⋮ → **Manage debug tokens** → 新增／登記，貼上啱啱複製嘅 token，俾佢一個名（例如「Wong iPad sideload」），儲存。
   - 每個 app 最多 20 個 debug token；重裝 App 之後 token 會變，要重新登記新嗰個，舊嘅可以喺 Console 刪走。
   - Token 係秘密，唔好貼去公開地方、唔好 commit 入公開 repo。
5. 完全關閉 App 再重新開啟（等佢重新攞 App Check token），再試「拍照搜尋」／「從相簿上載圖片」。
6. 如果仲係 403，將成段 error 文字／截圖貼返去「記住買 iOS 版跟進」對話，要睇係 FirebaseAI、AI Logic REST 定 Gemini REST 邊段失敗，同後面嘅 error code。

## 正式版點轉返

1. `RememberBuyApp.swift` 將 `useSideloadDebugProvider` 改為 `false`。
2. 刪走 `FeatureDialogs.swift` 入面成張 Debug Token 卡（正式用戶唔應該見到 token）。
3. 用付費 Apple Developer 帳戶（US$99／年）簽名，加 App Attest entitlement（production），喺 Firebase Console（rememberbuy-ios）App Check → Apps 註冊 App Attest，行 TestFlight 測試。
4. 喺 Firebase Console 撤銷所有測試用 debug token。

## 未能喺呢部機驗證嘅嘢

呢部機係 Linux，冇 Xcode，唔可以真正編譯 iOS App。以上修改係逐檔案人工改，`currentDebugToken()` 係 Firebase iOS SDK 官方 API（Swift 簽名 `func currentDebugToken() -> String`）。最終係咪 build 到、裝到之後係咪攞到 token，要靠 GitHub Actions／Codemagic 實際 build 一次同你部 iPad 實測先作準。

# 「記住買」Firebase 專案對照（2026-12-03）

Wong 2026-12-03 確認嘅歷史：最初用舊帳戶 `zero908@gmail.com` 喺 Google AI Studio 開發到一半，之後將專案 ZIP 轉去新帳戶 `onemorethinkmore@gmail.com` 繼續開發，Firebase 係用新帳戶開嘅，所以用新帳戶登入 Firebase Console 係見唔到舊 project 嘅。

## 三個 project 點分

| Project | 專案編號 | 帳戶 | 用途 | 設定檔 |
|---|---|---|---|---|
| `voltaic-inn-189016` | 445138617797 | 舊帳戶 `zero908@gmail.com` | Google AI Studio 舊 project（web applet），已停用，唔好再用嚟開 iOS／Android App | Android 專案入面 `firebase-applet-config.json`（web appId `1:445138617797:web:...`，遺留檔案，原生 Android build 唔用呢份） |
| `remember-buy`（顯示名 Remember Buy） | 768203542031 | 新帳戶 `onemorethinkmore@gmail.com` | Android 原生 App `com.aistudio.rememberbuy.mzvqkp` | Android 專案 `app/google-services.json` |
| `rememberbuy-ios` | 853954834979 | 新帳戶 `onemorethinkmore@gmail.com` | iOS App `com.rememberbuy.ios`（App ID `1:853954834979:ios:43feb7b040042c0622f796`） | 本專案 `RememberBuy/Resources/GoogleService-Info.plist` |

## 要注意嘅位

- iOS 同 Android 係兩個唔同 Firebase project，Firestore／Auth 資料唔會自動互通；備份 JSON 格式相容，但雲端同步唔通，呢點係現況，唔係設定錯誤。
- `remember-buy` 入面另外有一個同 bundle ID `com.rememberbuy.ios` 嘅 iOS app 註冊（App ID `1:768203542031:ios:...`，同 rememberbuy-ios 嗰個唔同）。iOS build 用緊嘅 plist 係 rememberbuy-ios 嗰份，唔好撈亂兩個 App ID。
- Google 登入嘅 iOS `CLIENT_ID` 以 plist 為準：`853954834979-4um3ds1dok2qapbii75hfspnfil7gpkl.apps.googleusercontent.com`，`REVERSED_CLIENT_ID` 已填入 `Info.plist`，兩邊要完全一致。舊 project 嘅 OAuth Web Client ID（`445138617797-...`）唔好再用喺 iOS。
- 2026-12-03 用新帳戶唯讀核實：rememberbuy-ios 嘅 AI Logic（Gemini Developer API）已啟用；iOS app 喺 App Check 未註冊、debug token 0 個；Firebase AI Logic Baseline 未強制執行（2027-01-21 先強制）、Replay protection 已停用；Android app 已用 Fraud Defense 註冊 App Check，所以 Android 拍照搜尋正常、iOS 出 403。Sideload 測試點處理見 `README-SIDELOAD-DEBUG.md`。
- 之後所有 Firebase Console 操作（App Check 登記、AI Logic、API key）都要登入新帳戶 `onemorethinkmore@gmail.com`，揀返對應平台嘅 project：iOS 揀 `rememberbuy-ios`，Android 揀 `remember-buy`。

# 「記住買」Firebase 專案對照（2026-12-03）

Firebase Console 帳戶：`onemorethinkmore@gmail.com`。

## 兩個 project 點分

| Project | 專案編號 | 帳戶 | 用途 | 設定檔 |
|---|---|---|---|---|
| `remember-buy`（顯示名 Remember Buy） | 768203542031 | `onemorethinkmore@gmail.com` | Android 原生 App `com.aistudio.rememberbuy.mzvqkp` | Android 專案 `app/google-services.json` |
| `rememberbuy-ios` | 853954834979 | `onemorethinkmore@gmail.com` | iOS App `com.rememberbuy.ios`（App ID `1:853954834979:ios:43feb7b040042c0622f796`） | 本專案 `RememberBuy/Resources/GoogleService-Info.plist` |

## 要注意嘅位

- iOS 同 Android 係兩個唔同 Firebase project，Firestore／Auth 資料唔會自動互通；備份 JSON 格式相容，但雲端同步唔通，呢點係現況，唔係設定錯誤。
- `remember-buy` 入面另外有一個同 bundle ID `com.rememberbuy.ios` 嘅 iOS app 註冊（App ID `1:768203542031:ios:...`，同 rememberbuy-ios 嗰個唔同）。iOS build 用緊嘅 plist 係 rememberbuy-ios 嗰份，唔好撈亂兩個 App ID。
- Google 登入嘅 iOS `CLIENT_ID` 以 plist 為準：`853954834979-4um3ds1dok2qapbii75hfspnfil7gpkl.apps.googleusercontent.com`，`REVERSED_CLIENT_ID` 已填入 `Info.plist`，兩邊要完全一致。
- 2026-12-03 唯讀核實：rememberbuy-ios 嘅 AI Logic（Gemini Developer API）已啟用；iOS app 喺 App Check 未註冊、debug token 0 個；Firebase AI Logic Baseline 未強制執行（2027-01-21 先強制）、Replay protection 已停用；Android app 已用 Fraud Defense 註冊 App Check，所以 Android 拍照搜尋正常、iOS 出 403。Sideload 測試點處理見 `README-SIDELOAD-DEBUG.md`。
- 所有 Firebase Console 操作（App Check 登記、AI Logic、API key）都要登入 `onemorethinkmore@gmail.com`，揀返對應平台嘅 project：iOS 揀 `rememberbuy-ios`，Android 揀 `remember-buy`。

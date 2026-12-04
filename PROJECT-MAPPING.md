# 「記住買」Firebase 專案對照（2026-12-04 更新）

Firebase Console 帳戶：`onemorethinkmore@gmail.com`。

## 現況：iOS 同 Android 已經用同一個 project

| Project | 專案編號 | 用途 | 設定檔 |
|---|---|---|---|
| `remember-buy`（顯示名 Remember Buy） | 768203542031 | Android App `com.aistudio.rememberbuy.mzvqkp` **同** iOS App `com.rememberbuy.ios` | Android：`app/google-services.json`；iOS：本專案 `RememberBuy/Resources/GoogleService-Info.plist` |

- iOS App ID：`1:768203542031:ios:a197d2549b340fafeddd7a`
- Google 登入 iOS `CLIENT_ID`：`768203542031-in7p3t984v7b7kgrpn8q4jce3j6etubb.apps.googleusercontent.com`
- `REVERSED_CLIENT_ID`：`com.googleusercontent.apps.768203542031-in7p3t984v7b7kgrpn8q4jce3j6etubb`，已填入 `Info.plist` 同 `project.yml` 嘅 `CFBundleURLSchemes`，三邊要完全一致。
- 舊嘅 `rememberbuy-ios`（853954834979）project 已經唔再用。專案入面所有舊 ID（`853954834979`、`1:853954834979:ios:...`）都係過時資料，請忽略。

## Firestore 資料庫（跨平台協作關鍵）

- Android 用嘅唔係 `(default)` 資料庫，而係命名資料庫 `ai-studio-android-29739433-54ea-41ab-b350-7b667fdd5ffb`（Android 專案 `res/values/firebase_applet_config.xml` 嘅 `firestore_database_id`）。
- iOS 已經喺 `FirestoreService.swift` 指向同一個資料庫 ID。
- 注意：Android 專案 `firebase.json` 寫嘅係另一個 ID（`…b8983c74…`），同 App 實際使用嘅唔一致。請喺 Firebase Console（remember-buy）→ Firestore 確認邊個資料庫存在，`firestore.rules` 要發佈喺 App 實際用緊嗰個。

## 要注意嘅位

- 所有 Firebase Console 操作（App Check 登記、AI Logic、API key、Firestore rules）都要登入 `onemorethinkmore@gmail.com`，揀 project **`remember-buy`**。
- App Check debug token 要登記喺 `remember-buy` → App Check → Apps → iOS app `com.rememberbuy.ios`。之前登記喺 `rememberbuy-ios` 嘅 token 對而家冇用，要重新登記。
- `remember-buy` 嘅 Firebase AI Logic（Gemini Developer API）有冇啟用、iOS API key 嘅 allowlist 有冇包括 Firestore／Identity Toolkit／Token Service／Installations／App Check／Firebase AI Logic，呢啲未經核實，要喺 Console 確認。
- plist 入面有 `ANDROID_CLIENT_ID`，iOS 檔正常唔會有，睇落係手動合併過。唔會令 build 出錯，但建議由 Console 嘅 iOS app 重新下載 plist。

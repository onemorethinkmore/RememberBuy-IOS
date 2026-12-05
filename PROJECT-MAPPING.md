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

## 協作清單即時同步（v16 起）

- iOS 會監聽 `sharedLists`（我所屬嘅清單）同 `sharedLists/{id}/items`，Android 加／改／刪／勾選項目會即時出現喺 iOS，反之亦然。
- 協作清單會顯示喺主畫面清單切換器（圖示為 `person.2.fill`），項目寫入 `sharedLists/{id}/items`，唔會寫入私人空間 `users/{uid}/items`。
- 同步失敗（例如規則 `permission-denied`）會喺「多人共同協作」視窗嘅「我的協作清單」上方顯示紅字錯誤。
- 協作清單嘅項目唔會存入本機訪客備份，離線時靠 Firestore 內建離線快取。
- 建立者唔可以直接退出清單（Firestore 規則 Action 4 限制）。

## 價格追蹤本地通知（v17 起，v18 併入）

- `PriceNotificationService` 用 iOS 背景刷新（BGAppRefreshTask，最早 6 小時後，實際時間由 iOS 決定）查價，跌到目標價、較上次跌價或有新優惠時出本地通知，用 `lastAlertSignature` 去重。
- 本地通知唔使 APNs／付費開發者帳戶，sideload 版可用；第一次加入價格追蹤時會要求通知權限。
- 開 App 時會即時查一次價；App 喺前景時 iOS 預設唔會顯示通知橫幅。

## 協作成員顯示（v19 起）

- 「多人共同協作」視窗會顯示協作成員（人數 x/20、頭像字母、名稱、「(我)」標記、建立者／協作者標籤），資料來自 `sharedLists/{id}/members`，即時更新，跟 Android 一致。

## 協作視窗功能（v20 起，同 Android 對齊）

- **傳送邀請**：用系統分享表傳送邀請文字同邀請碼。
- **轉存為單人操作清單並退出**：將雲端項目複製去新嘅私人清單。非建立者 = 退出協作；建立者 = 解散協作清單（刪除邀請碼、項目、成員同共享清單），其他成員將無法再存取（Android 同樣會刪除，但佢嘅確認文字寫「其他成員不受影響」，同實際行為唔一致）。
- **退出此協作清單**：只喺非建立者顯示。

## v41 變更摘要

- 建立／編輯清單頁面同 Android 一致（7 色系、6 類型標籤，`iconName` 會同步）。
- 協作清單被解散：成員 App 會保留最後內容並彈出「儲存為單人清單」提示（通知同商品快取存本機，重開 App 仲喺度）；建立者轉存前會見到成員名單，亦可選「只複製為單人清單（保留協作）」。Android 成員需 Android 端另行實作同類提示。
- 私人清單／商品加入即時監聽：佇列未清空、同步失敗、快取或有未送出寫入嘅快照一律唔套用；佇列清空後自動套用。其他裝置刪除嘅私人清單／商品會喺本機移除。
- App 返前景時自動重新同步（`refreshOnForeground`）。
- 私人寫入更新失敗（not-found／permission-denied）時，改用帶 `createdAt` 嘅 create 補寫。

# RememberBuy (記住買) iOS / iPadOS 建置與實機安裝指南

## 方法 A：無 Mac 機專用（GitHub Actions 自動產出 .ipa + Windows 裝入 iPhone / iPad）

本壓縮檔已內建 `project.yml` 與 `.github/workflows/build-ipa.yml`，不需 Mac 即可雲端編譯：

1. **上傳到 GitHub 私有倉庫（Private Repo）**：
   - 在 GitHub 建立一個 **Private** Repository（例如 `remember-buy-ios-app`，只係 GitHub 倉庫名，同 Firebase project 無關）。
   - 將本 ZIP 解壓縮後的**所有檔案（包含隱藏資料夾 `.github/`）**上傳並 Push 到 `main` 分支。
2. **（建議）加入 Firebase 設定檔**：
   - 用 `onemorethinkmore@gmail.com` 登入 Firebase Console，專案揀 `remember-buy`（專案編號 768203542031），iOS App 已經存在（Bundle ID: `com.rememberbuy.ios`，App ID: `1:768203542031:ios:a197d2549b340fafeddd7a`），下載 `GoogleService-Info.plist`。本 ZIP 入面 `RememberBuy/Resources/GoogleService-Info.plist` 已經係呢個 project 嘅版本，一般唔使重新下載。
   - **做法 1（較安全）**：將 `GoogleService-Info.plist` 轉成 Base64，到 GitHub Repo → **Settings → Secrets and variables → Actions → New repository secret**，新增名稱為 `GOOGLE_SERVICE_INFO_PLIST_BASE64` 的 Secret。
   - **做法 2（私有 Repo 直接放）**：直接放入 `RememberBuy/Resources/GoogleService-Info.plist`。
   - *註：即使暫不放入此檔，App 仍會以「離線訪客模式」正常開啟供測試介面、條碼掃描、語音記帳與分店地圖。*
3. **下載編譯好的 `.ipa`**：
   - 到 GitHub Repo 上方點擊 **Actions** 分頁 → 等待 `Build Unsigned iOS IPA` 出現綠色勾號（約 3–6 分鐘）。
   - 點進該次執行記錄，在最下方 **Artifacts** 下載 `RememberBuy-Unsigned-IPA`，解壓後取得 `RememberBuy-Unsigned.ipa`。
4. **裝入 iPhone / iPad 測試（免費 Apple ID 可用）**：
   - 在 Windows 電腦安裝免費工具 **Sideloadly**（https://sideloadly.io）或 **AltStore / SideStore**。
   - 用 USB 線連接 iPhone 或 iPad，將 `RememberBuy-Unsigned.ipa` 拖入 Sideloadly，輸入你的 Apple ID 簽章安裝（免費帳號每 7 天需續簽一次）。
   - 第一次開啟前，請在 iPhone / iPad：**設定 → 一般 → VPN 與裝置管理** 信任自己的 Apple ID，並於 **設定 → 隱私權與安全性 → 開發者模式** 開啟開發者模式。

---

## 方法 B：使用 Mac + Xcode 建置（傳統方式）
1. 開啟 Xcode 15.4+（或終端機執行 `brew install xcodegen && xcodegen generate` 直接開啟生成的 `RememberBuy.xcodeproj`）。
2. Bundle Identifier: `com.rememberbuy.ios` ／ Minimum Deployment: **iOS 17.0**（支援 iPhone 與 iPad）。
3. Package Dependencies 已設定於 `project.yml` 與 `Package.swift`：
   - `https://github.com/firebase/firebase-ios-sdk.git` (`FirebaseAuth`, `FirebaseFirestore`, `FirebaseAppCheck`, `FirebaseAI`)
   - `https://github.com/google/GoogleSignIn-iOS.git` (`GoogleSignIn`, `GoogleSignInSwift`)

## Firebase 專案對照（2026-12-04 更新，詳見 PROJECT-MAPPING.md）
- **iOS 同 Android 共用同一個 project**: Firebase Project ID `remember-buy`，專案編號 `768203542031`，帳戶 `onemorethinkmore@gmail.com`。
- **iOS**: Bundle ID `com.rememberbuy.ios`，App ID `1:768203542031:ios:a197d2549b340fafeddd7a`
- **iOS OAuth Client ID**（`GoogleService-Info.plist` 入面嘅 `CLIENT_ID`）: `768203542031-in7p3t984v7b7kgrpn8q4jce3j6etubb.apps.googleusercontent.com`；`REVERSED_CLIENT_ID` 係 `com.googleusercontent.apps.768203542031-in7p3t984v7b7kgrpn8q4jce3j6etubb`，已填入 `RememberBuy/App/Info.plist` 同 `project.yml` 嘅 `CFBundleURLSchemes`，三邊要完全一致。
- **Android**: Package `com.aistudio.rememberbuy.mzvqkp`，設定檔係 Android 專案入面嘅 `google-services.json`。
- **Firestore 資料庫**: Android 用命名資料庫 `ai-studio-android-29739433-54ea-41ab-b350-7b667fdd5ffb`，iOS 已指向同一個，所以兩邊可以共享協作清單（細節同注意事項見 PROJECT-MAPPING.md）。
- 舊 project `rememberbuy-ios`（853954834979）已經唔再使用。
- 若啟用 Google 登入，請將 `GoogleService-Info.plist` 內的 `REVERSED_CLIENT_ID` 填入 `RememberBuy/App/Info.plist` 的 `CFBundleURLSchemes`，並在 Signing & Capabilities 啟用 `Background Modes` 與 `App Attest`（正式版先需要 App Attest；sideload 測試版見 `README-SIDELOAD-DEBUG.md`）。

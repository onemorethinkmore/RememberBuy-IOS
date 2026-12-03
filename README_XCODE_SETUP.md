# RememberBuy (記住買) iOS / iPadOS 建置與實機安裝指南

## 方法 A：無 Mac 機專用（GitHub Actions 自動產出 .ipa + Windows 裝入 iPhone / iPad）

本壓縮檔已內建 `project.yml` 與 `.github/workflows/build-ipa.yml`，不需 Mac 即可雲端編譯：

1. **上傳到 GitHub 私有倉庫（Private Repo）**：
   - 在 GitHub 建立一個 **Private** Repository（例如 `rememberbuy-ios`）。
   - 將本 ZIP 解壓縮後的**所有檔案（包含隱藏資料夾 `.github/`）**上傳並 Push 到 `main` 分支。
2. **（建議）加入 Firebase 設定檔**：
   - 用新帳戶 `onemorethinkmore@gmail.com` 登入 Firebase Console，專案揀 `rememberbuy-ios`（專案編號 853954834979），iOS App 已經存在（Bundle ID: `com.rememberbuy.ios`，App ID: `1:853954834979:ios:43feb7b040042c0622f796`），下載 `GoogleService-Info.plist`。本 ZIP 入面 `RememberBuy/Resources/GoogleService-Info.plist` 已經係呢個 project 嘅版本，一般唔使重新下載。
   - **唔好用舊帳戶 `zero908@gmail.com` 嘅 `voltaic-inn-189016` project**：嗰個係 Google AI Studio 舊帳戶時期嘅 project（專案編號 445138617797），專案 ZIP 轉去新帳戶繼續開發之後，Firebase 已經喺新帳戶開咗 `rememberbuy-ios`（iOS）同 `remember-buy`（Android），用新帳戶登入係見唔到 `voltaic-inn-189016` 嘅。詳細對照見 `PROJECT-MAPPING.md`。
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

## Firebase 專案對照（2026-12-03 核實，詳見 PROJECT-MAPPING.md）
- **iOS（本專案）**: Firebase Project ID `rememberbuy-ios`，專案編號 `853954834979`，帳戶 `onemorethinkmore@gmail.com`，Bundle ID `com.rememberbuy.ios`，App ID `1:853954834979:ios:43feb7b040042c0622f796`
- **iOS OAuth Client ID**（`GoogleService-Info.plist` 入面嘅 `CLIENT_ID`）: `853954834979-4um3ds1dok2qapbii75hfspnfil7gpkl.apps.googleusercontent.com`；`REVERSED_CLIENT_ID` 係 `com.googleusercontent.apps.853954834979-4um3ds1dok2qapbii75hfspnfil7gpkl`，已填入 `RememberBuy/App/Info.plist` 嘅 `CFBundleURLSchemes`，兩邊要完全一致。
- **Android**: Firebase Project ID `remember-buy`，專案編號 `768203542031`，帳戶同上，Package `com.aistudio.rememberbuy.mzvqkp`，設定檔係 Android 專案入面嘅 `google-services.json`，同 iOS 係兩個唔同 project，Firestore 資料唔會自動互通。
- **舊 project（唔好用）**: `voltaic-inn-189016`（專案編號 `445138617797`）係舊帳戶 `zero908@gmail.com` 喺 Google AI Studio 開發到一半嘅 project，專案 ZIP 轉去新帳戶之後就冇再用；Android 專案入面 `firebase-applet-config.json` 指去呢個 project 係 AI Studio web applet 嘅遺留檔案，Android 原生 build 用嘅係 `google-services.json`（remember-buy），唔係呢份。
- 若啟用 Google 登入，請將 `GoogleService-Info.plist` 內的 `REVERSED_CLIENT_ID` 填入 `RememberBuy/App/Info.plist` 的 `CFBundleURLSchemes`，並在 Signing & Capabilities 啟用 `Background Modes` 與 `App Attest`（正式版先需要 App Attest；sideload 測試版見 `README-SIDELOAD-DEBUG.md`）。
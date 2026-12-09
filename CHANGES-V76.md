# v76.0 — 主頁小工具（Android v54.33 移植）

## 新增

- **主頁小工具（WidgetKit）**，新 extension target `RememberBuyWidget`
  （bundle ID `com.rememberbuy.ios.widget`，embed 入 App 嘅 PlugIns）：
  - 細版：記住買 + 目前清單未購數量（連清單名）。
  - 中版：再加今日特價總數、關注中有特價數、訂閱配對數；
    未寫過嘅數字嗰行隱藏，唔顯示假零。
  - 撳小工具開 App；中英跟 App 語言設定；淺／暗跟系統。
- **數據**：App 將數字寫入 App Group 快照（`Shared/WidgetSnapshot.swift`，
  App 同 extension 共用），extension 只讀快照，唔上網、唔登入。
  更新時機：加／買／改／刪商品、切換清單、返前景、開今日特價頁、
  背景查價完；寫入即 reload timeline，另有 30 分鐘後備刷新。
- **App Group ID 寫死** `group.com.rememberbuy.ios`（同兩個 entitlements
  檔案一致）：iOS 冇 API 俾 App 讀返自己嘅 entitlements（試過 SecTask
  系列，係 macOS-only，Codemagic #69 compile 失敗），所以要由
  SideStore／AltStore／付費開發者帳戶原封不動 provision 呢個 exact ID，
  小工具先有數據；provision 嗰陣如果改咗名，小工具會顯示空狀態
  （App 照常運作，containerURL nil 檢查會靜默跳過寫入）。

## 簽名改動（重要）

- `codemagic.yaml` archive 照舊完全唔簽名，但 package 前用 `codesign`
  直接 **ad-hoc 簽名** `.app` 同 widget extension 並嵌入 entitlements
  （先簽 Frameworks 入面嘅 nested code，再簽 extension，最後簽 App）。
  試過喺 archive 階段用 `CODE_SIGN_IDENTITY="-"`，iOS 27.2 SDK 直接拒絕
  （Codemagic #68），所以改 package 階段簽。
  原因：SideStore／AltStore 要由 IPA 內嵌嘅 entitlements 先知要
  provision App Group；無簽名 IPA 冇 entitlements，小工具永遠冇數據。
  Ad-hoc 簽名嘅 IPA 一樣係俾 sideload 工具重簽安裝，原本流程不變。
- App 同 extension 都加咗 App Group entitlement
  （`group.com.rememberbuy.ios`，見兩個 `.entitlements` 檔案同 project.yml）。

## 安裝方法同限制（誠實講明）

- **加小工具**：長撳主頁 → 左上角「＋」→ 搜尋「記住買」→ 揀細／中版加入。
  之後開一次 App，小工具就會有數字。
- **用 SideStore／AltStore 裝**：安裝時問到 app extensions 要揀**保留**，
  佢哋會自動 provision App Group，小工具先有數據。
  注意：extension 會用多一個 App ID（免費帳戶每週 10 個上限），
  喺 AltStore／SideStore 亦可能佔多一個免費 app 名額（3 個上限）。
- **用 Sideloadly 裝（而家嘅方法）**：Sideloadly 會剝走 App Group
  entitlement，小工具會顯示空狀態（「開 App 後會顯示未購數量」），
  但 App 本身照常安裝同運作，唔會整爛。想要小工具數據就要轉
  SideStore／AltStore，或者用付費開發者帳戶（US$99／年）簽名。
- 冇改 Firestore、冇新 dependency；`project.yml` 只加 widget target、
  entitlements 同共用檔案，Info.plist 仍然由 XcodeGen 生成。

## 未驗證

- 本機冇 Swift compiler，只做靜態檢查；compile 靠 Codemagic。
- 真機：SideStore／AltStore 保留 extension 後小工具係咪有數據、
  Sideloadly 裝完 App 係咪照常、ad-hoc 簽名 IPA 重簽係咪順利，
  要裝 v76 後實測。

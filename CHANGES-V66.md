# CHANGES — v66 (2026-12-08)

Wong's iOS change: 「價格追蹤」卡片輪播由淡入淡出改為**循環向左滑動**。

## What it does

- 價格追蹤卡片（首頁紅色漸變橫額入面嗰張深色卡）而家用滑動過渡，取代 v58/v62 嗰個 `.transition(.opacity)` 淡入淡出。
- **自動輪播（3.5 秒，間隔不變）**：每 3.5 秒向左滑一張 — 舊卡向左邊滑出，新卡由右邊滑入。
- **循環 wrap-around**：去到最後一張，下一張係第一張，繼續向左滑，唔會跳返去右邊，亦唔會反方向。
- **手動滑動**：向左掃去下一張（向左滑），向右掃去上一張（向右滑）；wrap 一樣適用（最後一張向左掃 → 第一張；第一張向右掃 → 最後一張），永遠跟住掃嘅方向滑。
- **Dots（最多 8 個）＋計數器（`n/m`）＋3.5 秒自動輪播**全部保留；左右 chevron 按鈕保留（左 = 上一張向右滑，右 = 下一張向左滑）。
- 卡片內容同版面其他嘢完全唔變（標題列、特價徽章、價錢行、撳開價格監控對話框）。

## How it is implemented (`Views/MainShoppingView.swift`，只改呢個檔）

- 新加 `WatchCarouselDirection`（`.forward` = 向左滑去下一張，`.backward` = 向右滑去上一張）＋ `@State watchCarouselDirection`（預設 `.forward`）。
- 新加 `moveWatchCarousel(to:direction:)`：方向同 index 喺同一個 `withAnimation(.easeInOut(duration: 0.35))` transaction 入面一齊改；自動輪播、DragGesture、左右 chevron、dots 全部經呢個 helper 改 index，唔再直接改 `watchCarouselIndex`。
- 卡片本身（`.id(safeIndex)` 嗰個 HStack）嘅 `.transition(.opacity)` 改為方向感知嘅 asymmetric slide：
  - 插入：`.move(edge: 方向係 forward 就 .trailing，否則 .leading）`
  - 移除：`.move(edge: 方向係 forward 就 .leading，否則 .trailing）`
  - 因為新舊卡都係同一個卡位，wrap-around 自然係同一方向繼續滑，唔使特別處理。
- 卡片外面加咗一個 `ZStack { ... }.clipped()`：將滑動卡片困喺卡位範圍內，滑動期間唔會露出紅色漸變背景外面（`.clipped()` 一定要落喺唔郁嘅容器上面，直接落喺郁緊嘅卡上面係冇用嘅，因為個 clip 會跟住卡一齊郁）。
- Dots 撳落去：目標 index 大過而家就向左滑，細過就向右滑；撳而家嗰粒唔郁。得一張卡嗰陣：timer 同 drag 本身已經 guard 咗 `count > 1` 先郁；chevron 撳落去 index 唔變，唔會有過渡。
- **Firestore 規則／schema 唔使改**：純 UI 過渡改動，唔寫入 Firestore。直向＋橫向共用同一個 `priceMonitorBanner`，所以一次過生效。

版本：選單底部版本徽章 v65.0 → v66.0；`AboutDialog` 標題入面嘅 v65.0 → v66.0（兩個地方而家一致）。

## Static checks (this machine has no Xcode/Swift compiler; GitHub Actions/Codemagic build is the compile check)

- `MainShoppingView.swift` 全文讀回：改動位置（方向 enum＋state、helper、卡片 ZStack／transition、drag／chevron／dots／timer 全部 call sites、版本號）完整；大括號／括號／方括號平衡。
- 殘留檢查：`v65.0` 喺全部 Swift 檔已經搵唔到；`.transition(.opacity)` 喺價格橫額已經搵唔到；`watchCarouselIndex` 而家淨係得 3 處（declaration、helper 入面寫入、`safeIndex` 讀取），冇漏改嘅直接寫入；`moveWatchCarousel` 有 1 個定義＋6 個 call sites（drag ×2、左 chevron、dots、右 chevron、timer），全部齊。
- 新符號 `WatchCarouselDirection`／`watchCarouselDirection`／`moveWatchCarousel`（MainShoppingView 定義，同一檔案內引用）全部有定義有引用。
- `performGoogleSignIn` 等現有符號冇改動；冇改 Firebase 規則／設定；冇改 Android；冇改 Codemagic。

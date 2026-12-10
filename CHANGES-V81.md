# CHANGES — v81 (2026-12-10)

跟 Android v54.38（GitHub 05ef20e）一項改動：主頁「語音輸入」按鈕（粵語／國語／英語）。

## What changed

### 語音輸入列（MainShoppingView.swift，直屏）
- 頂欄下面加咗全闊語音輸入列（拍照上傳／掃碼搜尋 icon 行下面）：藍色咪圓掣 +「語音輸入」+ 語言牌（地球 icon + 粵語／國語／英語）。橫屏唔顯示——左欄已有語音新增 bar，唔重複（同 Android v54.38 一致）。
- 撳咪（或中間文字）即用上次揀嘅語言開始聆聽；聆聽中咪變紅色停止掣，實時顯示辨識緊嘅文字；聆聽完自動開語音對話框，解析結果用返現有流程加入清單。
- 撳語言牌開選擇表：粵語 (zh-HK)／國語 (zh-TW)／英語 (en-US)，揀完即刻用該語言開始聆聽；有提示——裝置唔支援所選語言時，辨識可能會用返預設語言或提示未能辨識。
- 記住語言：上次揀嘅語言存喺 UserDefaults（key `voice_locale_tag`，同 Android app_settings 一樣），重開 App 都記得；同語音對話框入面嘅語言選擇共用同一設定（對話框撳語言 chip 都會記住）。

### 重用，冇新語音 pipeline（SpeechRecognizerService.swift / FeatureDialogs.swift）
- 辨識同新增流程完全重用現有 `SpeechRecognizerService` + `SpeechRecognizerService.parseItems` + `VoiceShoppingDialog` 嘅「全部加入清單」：聆聽到嘅文字傳入對話框，同一解析、同一加到清單。冇改辨識邏輯。
- 新增 `VoiceInputLocale`（zh-HK／zh-TW／en-US，load/save），`VoiceShoppingDialog` 加 `initialLocale`／`initialTranscript` 參數（直接撳快速新增欄咪掣開就用預設值）。
- 注意：iOS 語音對話框嘅語言選擇本身已經係 zh-HK／zh-TW／en-US（Android v54.38 係由 zh-CN 改做 zh-TW），所以呢度冇語言循環要改。

## 其他
- 中英文對照、暗黑模式用返現有 token（DarkCardSurface／WarmIvoryText／OceanBlueSolid／CrimsonSolid），頂欄 icon 同清單區原封不動。
- 快速新增欄個咪掣（開語音對話框）同掃碼掣不變。

## Version
- Badge / About：v80.0 → v81.0。MARKETING_VERSION 維持 1.0.0。

## Verification
- Static check only (no local Swift compiler): diff limited to MainShoppingView.swift + FeatureDialogs.swift + SpeechRecognizerService.swift + version strings + this file; brace/paren/bracket balance checked; v80.0 zero residue.
- Compile verification via Codemagic (parent triggers).
- On-device check pending: 直屏語音輸入列位置同顯示、撳咪用上次語言開始聆聽、實時文字＋停止掣、聆聽完自動開對話框解析加入、語言選擇揀完即開始聆聽、重開 App 記得語言、橫屏唔顯示呢列、淺色／暗黑模式。

# iOS v82 — 語音輸入由主頁移入格價頁 (Android v54.39 parity)

## 位置更正（Wong 2026-12-10 指出）
- v81 嗰條主頁「語音輸入」列已拆走，主頁回復 v80 排版；舊語音新增 bar／快速新增欄咪掣開語音對話框嘅行為原封不動。
- 語音輸入而家喺「惠康 vs 百佳」格價頁（`SupermarketPriceDialog`），全闊 pill 直接放喺「拍照 / 上載圖片」／「掃描條碼」下面、搜尋框上面。橫屏格價頁 controlsSection 共用同一段排版，一樣喺嗰兩粒掣下面。

## 格價頁語音輸入（功能同 v81 一樣）
- 藍色咪圓掣 +「語音輸入」+ 語言牌（粵語 zh-HK／國語 zh-TW／英語 en-US）；撳咪即用上次語言開始聆聽，聆聽中變紅色停止掣、實時顯示辨識緊嘅文字；撳語言牌開選擇對話框，揀完記住並即刻用該語言開始聆聽；上次語言存喺 UserDefaults `voice_locale_tag`，重開 App 都記得，同語音對話框共用同一設定。
- 冇新 pipeline：重用現有 `SpeechRecognizerService` + `VoiceShoppingDialog` 解析／加入流程；語音輸入列抽咗做共用 `VoiceInputBar`（`FeatureDialogs.swift`）。
- 聆聽完開 `VoiceShoppingDialog` 做解析／加入（同 v81 一樣）。留意：語音對話框關閉後會返主頁，格價頁唔會留低（同 v81 主頁行為一致）。

## iOS 偏差（同 Android v54.39）
- Android 格價頁喺由編輯商品對話框開格價頁時唔傳 controller，語音 pill 唔顯示；iOS 格價頁只由主頁開，speech controller 由格價頁自己建立，一定有，所以 pill 恆常顯示。

## 版本
- Badge / About：v81.0 → **v82.0**；MARKETING_VERSION 維持 1.0.0。

## 上機待測
- 主頁已冇語音欄；格價頁「拍照 / 上載圖片」／「掃描條碼」下面有語音輸入。
- 撳咪用上次語言開始聆聽、實時文字＋停止掣、聆聽完自動開對話框解析加入。
- 語言選擇揀完即開始聆聽、重開 App 記得語言；淺色／暗黑模式。

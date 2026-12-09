# CHANGES — iOS v72 (2026-12-09)

暗黑模式 + 自訂主色 (port Android v54.26). Version badge/About v71.0 → v72.0.

## What it does

- ⋮ menu → 「外觀設定」: mode 跟隨系統/淺色/暗黑 (segmented pills),
  8 accent swatches （珊瑚 default, 紅， 粉紅， 紫， 藍， 綠， 橙， 青）
  with check + ring on selected, live preview chips
  （＋建立新清單 / 今日特價 on top-bar tint), note that store/category
  colours stay unchanged. Persisted in UserDefaults
  (`rb_theme_mode`, `rb_theme_accent_hex`), applied immediately,
  follow-system via `preferredColorScheme(nil)`.
- Accent applies to primary buttons (`RBColor.coralCTA` is now the
  chosen accent) + top icon row tint (`lightPinkTopBar` derived from
  accent) + 「全部」 category. Brand/store/category colours unchanged
  （百佳 blue #005EB8, 惠康 red #E31837, chain badges, category palettes).
- Dark palette (Android v54.26): bg #12141A, card #1E222C,
  elevated #262A34, border #343A46, text #F5F5F5, subtext #A5AAB4,
  hint #7C828E. Not pure black. Home aisle photo is dimmed by the
  dark gradient in dark mode.

## Implementation

- `ThemeStore` (@Observable singleton in ColorTheme.swift) holds
  mode + accent; app root reads `ThemeStore.shared.mode.colorScheme`.
- Semantic tokens (surface/elevated/border/text/subtext/hint/input
  border) are now dynamic `UIColor` trait colours — light values are
  exactly the previous hexes, dark values per palette — so ~800
  existing `RBColor.*` references switch without edits.
- New wash tokens (amber/watched/trend/orange/red/rose/green/blue/
  review/neutral/disabled/chartGrid) replace hardcoded light tints
  in TodaySpecials, PriceTrend, ExpiryList, ReceiptScan and
  FeatureDialogs; white card/input backgrounds (radius ≥10 surfaces
  and capsule bars) now use card/elevated tokens. Intentional whites
  stay: text/icons on colour, icon tiles on coloured banners,
  product-photo backgrounds, scanner overlays, PDF export.
- Cyan neutral pills keep fixed dark text (`onDarkButtonNeutral`)
  in both modes.
- New file `Dialogs/AppearanceDialog.swift` (sources glob picks it
  up). No Firestore/project.yml/Info.plist change, no new dependency.
- zh/en strings throughout.

## Verification

- No local Swift compiler; static checks only (brace/paren balance,
  v71.0 residue zero, new symbols defined+referenced). Compile via
  Codemagic (parent triggers). Dark pages not screenshot-verified —
  on-device check recommended.

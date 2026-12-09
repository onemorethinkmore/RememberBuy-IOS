# CHANGES — v78 (2026-12-09)

跟 Android v54.35 三項改動（Wong 截圖要求）。

## What changed

- 「各店舖的商品」: the 「未指定店舖」/ "No Store" row now
  uses the same price-tag badge shape as the other stores
  (grey fill, white text, 32pt), instead of a grey circle
  icon plus plain text. The grey count pill is unchanged.
- 每月開支統計 / Monthly Spending is now a full-screen page
  instead of a dialog: its own top bar (back chevron, red
  chart icon, title, close X on the right), same content
  (month total, vs last month, 6-month bars, store share,
  source note). Empty-state "Scan Receipt" closes the page
  and opens the receipt scanner. Entry icon and menu item
  unchanged.
- Top icon row icons enlarged ~25% uniformly: circle
  28→35pt, glyph 16→20pt, touch target 38×48pt. The row
  still scrolls horizontally; the ⋮ button is now fixed at
  the right edge instead of scrolling with the row. Colours
  and order unchanged.

## Notes

- Version badge / About: v77.0 → v78.0.
- No Firestore, project.yml or Info.plist changes; no new
  dependency. zh/en and dark-mode tokens throughout.
- Compile verification via Codemagic (no local Swift
  compiler).

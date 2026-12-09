# CHANGES — v79 (2026-12-09)

跟 Android v54.36「今日特價」行重新設計（Wong 截圖：商品名俾
標籤／價錢／優惠牌／加號夾到剩返「Fre…」）。

## What changed

- 今日特價 offer row redesigned: product name full width on
  top (bold, max 2 lines), brand · category subline full
  width below it, then a bottom row with the smaller store
  tag （百佳 blue / 惠康 red), red bold price, offer badge,
  and the green + button at the right (added ✓ state
  unchanged).
- Watch （關注中， amber) and keyword subscription （訂閱，
  blue) badges now sit below the subline; if both match,
  both badges are shown (previously the subscription badge
  was hidden on watched rows). Row wash/border priority
  unchanged (amber first).
- Chain filter pills 全部 / 百佳 / 惠康 are now equal width
  with counts always visible (text scales down slightly
  instead of truncating).
- Search, category chips, counts, pinned ordering and
  add-to-list behaviour unchanged. No Firestore, project.yml
  or Info.plist changes; no new dependency. zh/en and dark
  tokens preserved.

## Verification

- Static check only (no local Swift compiler): diff limited
  to TodaySpecialsDialog.swift + version strings in
  MainShoppingView.swift / FeatureDialogs.swift + this file;
  brace/paren balance checked; v78.0 zero residue.
- Compile verification via Codemagic (parent triggers).
- On-device check pending: long product names readable,
  pills show all three counts.

# CHANGES — v75 (2026-12-09)

New-feature parity increment B: Android v54.32 會員卡錢包.
Version badge/About v74.0 → v75.0.

## 會員卡錢包 (Android v54.32)

- New purple card icon in the existing top icon row after the
  keyword-subscription bell (same 28pt circle style as
  neighbours), plus ⋮ menu mirror after 關鍵字特價訂閱.
  No new navigation bar, neighbours unchanged.
- Card list: colour blocks with card name + number; tap a card
  for full-screen display, pencil to edit, trash to delete
  (confirm alert, 關閉 rightmost).
- Add/edit: preset chips （易賞錢 blue / 屈臣氏 teal / 萬寧 red /
  百佳 / 惠康 / 759阿信屋 / 優品360 / 真好城 / 大生 / 佳宝） fill
  name + colour in one tap; custom name, 10-colour palette,
  manual number entry or scan the card barcode. Format
  auto-detect (12–13 digits → EAN-13, otherwise Code 128,
  scanned QR → QR) and manually switchable. Live preview.
- Raw scan mode (camera / album / manual, no product lookup):
  scanner now also reports the code type
  (`onDetectedWithType` on BarcodeScannerPreview,
  `detectBarcodeWithSymbology` for album photos) so QR /
  EAN-13 / Code 128 are told apart.
- Full-screen display: white background, card-colour title
  block, large barcode with quiet zones, number below,
  screen at maximum brightness while shown (restored after),
  關閉 bottom-right.
- Barcode generation, no new dependency: Code 128 and QR via
  CoreImage built-in filters — iOS renders a real QR (unlike
  Android v54.32, which shows QR numbers as large text);
  EAN-13 drawn from the Android encoder's pattern tables
  (12 digits get the check digit appended, wrong check digit
  corrected; verified against the classic 5901234123457
  vector, 95 modules).
- Privacy: cards stored only on this phone
  (Documents/loyalty_cards/cards.json), never Firestore,
  never synced, card numbers never logged.

No Firestore schema/rules change, no project.yml/Info.plist
change, no new dependency. zh/en, dark-mode tokens.

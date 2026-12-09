# CHANGES — v77 (2026-12-09)

會員卡錢包跟 Android v54.34：易賞錢／yuu 預設 QR + 誠實提示。
（iOS 本身已經用 CoreImage 生成真 QR，今次補預設同提示。）

## What changed

- 易賞錢 / MoneyBack preset now defaults the format to QR,
  and a new yuu preset (brand purple #5B2D8E) also defaults
  to QR. Other presets keep the current format, so a scanned
  barcode is not clobbered.
- Honest hints (zh/en) in add/edit and full-screen show:
  scan the QR in the MoneyBack app or enter the 11-digit
  member ID; if the app QR is dynamic it may expire — earning
  points also works by giving the cashier the member
  number/phone, while redeeming points needs the MoneyBack
  app QR. yuu gets the same treatment: scan the yuu app QR
  or enter member/mobile number; its QR may also refresh
  dynamically, number fallback for earning, redemption needs
  the yuu app. Generic QR cards get a shorter
  "if it doesn't scan, give them the number" hint.

## Notes / limits

- The QR is generated from the stored content exactly as
  entered/scanned. A static copy of a dynamic/rotating
  MoneyBack/yuu QR may stop working; the member number shown
  with the QR is the fallback for earning points.
- Cards remain local-only, never synced, never logged.
  No Firestore schema/rules change, no project.yml/Info.plist
  change, no new dependency.
- Version v76.0 → v77.0.
- On-device test pending: add 易賞錢 / yuu cards (scan app QR /
  enter ID), show full-screen, cashier scan for points.

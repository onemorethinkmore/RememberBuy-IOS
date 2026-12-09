# CHANGES — v74 (2026-12-09)

New-feature parity increment A: Android v54.29 開支統計 +
v54.31 關鍵字訂閱 + v54.30 地圖 759/佳宝後備修復.
Version badge/About v73.0 → v74.0.

## 開支統計 (Android v54.29)

- New red chart icon in the existing top icon row after 掃描收據
  (same 28pt circle style as neighbours), plus ⋮ menu mirror
  after 收據記錄. No new navigation bar.
- Page from local receipt records (ReceiptStore,
  Documents/receipts/, never Firestore): this-month total (red),
  vs-last-month %, 6-month bar chart (current red, earlier
  ParknShop blue), this-month store share （惠康 red / 百佳 blue /
  其他 grey) with share bar, source note, empty state with
  掃描收據 button into the existing scan flow.
- Honest data: month from receipt date (YYYY-MM-DD) else save
  time; total is receipt total or sum of priced lines; receipts
  with neither are skipped and counted in the source note.
  Receipt lines carry no category, so no category breakdown.

## 關鍵字訂閱 (Android v54.31)

- New blue bell icon in the top icon row next to the expense
  icon, plus ⋮ menu mirror.
- Subscription page: add/remove keyword chips (min 2 chars,
  duplicates rejected), each chip shows today's match count.
  Keywords local only (UserDefaults), no Firestore change.
- 今日特價： keyword matches pinned below watched matches,
  blue highlight + 「訂閱：<關鍵字>」 badge + blue count banner.
- BGAppRefresh background check also matches subscribed
  keywords and notifies 「你訂閱嘅關鍵字今日有特價！」;
  dedup signature keyword+chain+itemCode+offer+price, 14-day
  prune, cap 500; respects notification permission (nothing
  marked without it); a special already watch-notified in the
  same run is not keyword-notified again. Keyword-only users
  (no price watches) still get the background check.

## 地圖 759/佳宝後備 (Android v54.30)

- Bundled snapshot as a Swift literal
  (`OsmFallback759KaiBo.swift`): 759阿信屋 48 + 佳宝 15
  branches, fetched from OpenStreetMap via Overpass
  2026-12-09 (© OpenStreetMap contributors, ODbL). Embedded
  as code because project.yml has no resources entry for
  loose assets, so a JSON file might not reach the build.
  If live Overpass returns <10 759 / <5 佳宝 pins, the
  snapshot tops those chains up (live first, deduped).
- Split Overpass query: small 759/佳宝 query in parallel with
  the main query; endpoint order overpass-api.de first;
  60s timeout (server queueing).
- Cache honesty: completeness judged on live data before
  snapshot top-up; only complete 7-chain sets earn the 7-day
  disk cache, incomplete sets retry on next map open.
  Cache bumped `hk_supermarket_stores_v4.json` → `v5`.

No Firestore schema/rules change, no project.yml/Info.plist
change, no new dependency. zh/en, dark-mode tokens.

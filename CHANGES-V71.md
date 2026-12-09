# CHANGES — iOS v71 (2026-12-09)

Parity increment 4: Android v54.25 消委會歷史價回填 (OPW 90-day
price-history backfill into the price-trend chart).

## What it does
- Opening the price-trend sheet for an OPW-covered watch (itemCode
  starts with P0) with fewer than 14 local points offers a one-time
  download of the past 90 days of Consumer Council prices (about
  10 MB) to fill in the chart: 「下載消委會過去 90 日價錢（約 10 MB，
  一次性）嚟補齊走勢圖？」 with 唔使住 / 下載回填. Declining is
  remembered — no repeated prompt, just a small
  「載入消委會歷史價錢（約 10 MB）」 button. Never auto-downloads
  at app start; after consent, later watches backfill in the
  background automatically. Loading state shown in the sheet.
- Data: DATA.GOV.HK Historical Archive API (list-file-versions
  first, then get-file), pricewatch_zh-Hant.csv, monthly zips for
  past months + daily zips for the current month, 90 days,
  line-parsed keeping only tracked itemCodes, PARKNSHOP/WELLCOME
  rows. Archives cached in Caches/opw_history (persistent, separate
  from the session-only OPW catalogue cache) and reused for new
  watches.
- iOS has no built-in zip-container reader and the project has no
  zip library, so a minimal zip reader is included (central
  directory; stored entries direct, deflate via the Compression
  framework — COMPRESSION_ZLIB is raw DEFLATE on Apple platforms,
  matching zip entries). No new dependency. Verified against the
  live archive format (deflate entries, dated CSV filenames).
- Merge: backfilled points in a separate file
  (Documents/price_history/history_opw.json + UserDefaults mirror);
  local snapshot wins same-day; 120-day / 150-point caps. State
  file records consent, downloaded archives, attempted watches
  (not-found retries after 30 days). Brand/name verified before
  adopting a code's history; no interpolation; silent failure keeps
  the existing chart and retries next open.
- Source line in the trend sheet: 「歷史價錢來源：消費者委員會
  格價資訊通（經 DATA.GOV.HK）；本地記錄由查價當日起累積」
  (+ EN). OPW price is list price while local snapshots use the
  effective offer price, so the backfilled line can sit higher
  during promos; local-wins merge applies. Only OPW-covered
  products (~2,759 codes) can be backfilled; others keep
  accumulating locally.
- Removing a watch also clears its backfilled points.
- No Firestore schema/rules, project.yml or Info.plist change.
  Version badge/About v70.0 → v71.0.

# CHANGES — iOS v73 (2026-12-09)

地圖加入五間商店 (port Android v54.27). Version badge/About v72.0 → v73.0.
Last increment of the current iOS parity queue (v54.20–v54.28).

## What it does

- Map page now covers seven chains: 百佳 (#005EB8 blue), 惠康 (#E31837 red),
  優品360 (#00A651 green), 759阿信屋 (#005BAC blue), 真好城 (#1F8FEB sky),
  大生 (#8B5CF6 purple), 佳宝 (#E84C8E pink). 百佳/惠康 pins, chips, legend,
  nearest cards and detail badge now use the brand blue/red (previously a
  sky/rose pair that would have clashed with 真好城).
- Per chain: map pins with one-glyph labels （百/惠/優/7/真/大/佳； EN P/W/B/7/J/D/K),
  a horizontally scrollable filter chip row with branch counts, scrollable
  legend, distance-sorted nearest-branch cards (horizontal scroll, one per
  chain), nearby branch rows and detail card with the price-tag StoreTagBadge,
  and chain-name search (e.g. 優品360 or 759 finds those branches).
- Header generalised to 「全港超市分店地圖」 with total branch count.
- Dark mode (v72) applies via existing theme tokens; chain colours are solid
  in both modes.
- Map only: price comparison / cheapest-nearby / 今日特價 stay 百佳+惠康
  two-chain, unchanged.

## Data sources and coverage (checked 2026-12-09)

Official locator data where it cleanly provides coordinates; OpenStreetMap
(Overpass) supplements every chain. Cache bumped
`hk_supermarket_stores_v3.json` → `v4` (7-day TTL). Official sources merge
ahead of OSM (ordered merge), deduplicated by proximity+chain+name as before.

- 真好城 JHC — official JSON API (jhceshop.com GetShopList), live-verified:
  257 Hong Kong branches (日本城 type only; sibling formats
  日記士多/生活提案/多來買 and Macau excluded; coordinatex=lat).
- 優品360 Best Mart 360 — official locator JSON POST
  (bestmart360.com sale_address/getList, brand=Best Mart 360),
  live-verified 2026-12-09: 188 listed, 182 within HK bounds (Macau filtered
  by coordinates). Defensive parse (lat/lng string or number); OSM pins
  (~24) still show if the endpoint fails.
- 大生 DS Groceries — official locator HTML (dsgroceries.com/location/),
  live-verified: 83 listing cards joined to data-markers coordinates
  (82 with markers, as Android). Parser sanity-checks ≥40 and falls back
  to OSM if the page shape changes.
- 759阿信屋 — OSM pins only (~47). Official locator is address-only with
  no coordinates.
- 佳宝 Kai Bo — OSM pins only (~14). Official site geo-blocks HK IPs.

Coverage for 759/佳宝 is therefore partial — well below those chains' real
branch counts. Chip counts show branches actually loaded.

## Implementation

- `StoreBrand` gains bestmart360/store759/jhc/dsGroceries/kaiBo with pin
  glyphs; `chainTitle` provides zh/en titles; `mapChainColor` in
  FeatureDialogs. Cheapest-nearby keeps its two-chain logic.
- Overpass query extended with the five chains (any `shop=*`, since e.g.
  真好城 is not tagged supermarket); `classifyBrand` matches precisely and
  excludes false positives （佳寶美容治療中心 beauty centre, bare 大生 such
  as 大生肉食公司）.
- New fetchers/parsers in StoreLocatorService (`fetchJhcStores`,
  `fetchBestMartStores`, `fetchDsGroceriesStores`/`parseDsGroceriesHtml`).
- No Firestore schema/rules change, no project.yml/Info.plist change, no
  new dependency.

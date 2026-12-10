# CHANGES — v80 (2026-12-10)

跟 Android v54.37（GitHub c99cb5f）三項改動。

## What changed

### 1. 商品卡直屏 redesign（MainShoppingView.swift）
- 商品名全闊置頂，16pt 粗體，最多兩行（之前 18pt 一行截斷）。
- 第二行改用 FlowLayout：分類 chip ＋ 數量／單位 pill ＋ 店舖標籤 ＋ 備註 ＋ 價錢（加粗到 15pt），闊度唔夠自動換行，唔再夾走商品名。
- 「附近邊間最平」行全闊、最多兩行（之前一行截斷）；撳開比較表不變。
- 新增到期日徽章（同 Android 商品卡一致；iOS 卡之前冇）：有到期日就顯示，已過期紅底、3 日內到期橙底、其他灰底白字／灰字。
- 底行一條線：日期（左）＋ 數量加減 stepper ＋ 查價／編輯／刪除三個圓掣（右），同一行對齊。
- 其餘不變：勾選圓圈喺左、已購灰字加刪除線同「已購」徽章、所有掣同行為、顏色次序、分類卡片頂欄。直橫屏同一套排版。
- 注意：iOS 主頁商品卡本身冇「優惠 pill」數據來源（Android 嗰個係 matchedDeal；iOS 特價喺「今日特價」頁同價格追蹤卡），所以冇得照搬嗰粒 pill；全闊兩行嗰個位由「附近邊間最平」行＋到期日徽章擔當。

### 2. 「各店舖的商品」計數修復（FeatureDialogs.swift）
- 計數同列表只計 listId 屬於現有清單、而且未買（!isPurchased）嘅商品；各店舖 count 同未指定 count 一致套用。標題下加細字說明「現有清單 · 未買」（EN: "Current lists · not bought yet"）。
- 孤兒商品（已刪清單留低）留喺 Firestore 唔刪，只係呢度唔計。已購商品喺列表唔再出現（之前會以灰字「已購」列出）。

### 3. 到期提醒橫幅實色卡底（MainShoppingView.swift）
- 之前用橙色 12% 透明底，壓住主頁超市相做背景，橙色標題字睇唔清。改到同價格追蹤卡一樣：實色卡底（`RBColor.darkCardSurface` token——淺色白色、暗黑深色卡面，唔係硬編白色）、14pt 圓角、橙色邊框保留；標題字改深色主文字 token（`warmIvoryText`）、橙色鐘 icon 同「›」保留；內容同點擊開到期清單行為不變。

## Version
- Badge / About：v79.0 → v80.0。MARKETING_VERSION 維持 1.0.0。

## Verification
- Static check only (no local Swift compiler): diff limited to MainShoppingView.swift + FeatureDialogs.swift + version strings + this file; brace/paren/bracket balance checked; v79.0 zero residue.
- Compile verification via Codemagic (parent triggers).
- On-device check pending: 長商品名顯示兩行、chips 換行唔截、底行對齊、到期徽章顏色、店舖計數對返現有清單未買數、到期橫幅白底睇得清。

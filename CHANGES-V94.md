# iOS v94.0 — Stage B 視覺對齊（Android v54.52–v54.56、v54.60–v54.63 餘下項目）

Wong 2026-12-19 指示 iOS 追平 Android v54.50–v54.68；Stage A（v93 四頁改版）之後，
Stage B 做埋餘下視覺項目。IG 漸變頂頭／底欄、橙色「+」、全部商店紫 chip、
全部種類 chip 無白邊、篩選行置中、Google 頭像、登出標籤已喺 Stage A 先做，今版唔重做。

## 對話框標題 icon（圓底＋白圖）
- `StandardNavDialog` 標題 icon 預設改圓底 34pt（之前圓角方形），全部對話框一齊跟 Android。
- 收據記錄：紫色（PlumSolid #8B5CF6）圓底＋收據圖（之前粉紅底）。
- 優惠券：紫色圓底＋票券圖（ticket.fill）；會員卡錢包：紫色圓底＋錢包圖（wallet.pass.fill）。
- 新增／編輯購物項目：標題前加購物車紅色（VividRedCTA）圓底 icon；表單咪掣轉紫色底。
- 到期清單（時鐘＋橙圓底）、存貨低水位（藍圓底）：標題 icon 圓底，底部「關閉」掣＋圓灰底 X 本來已有，核實保留。
- 自訂常備快捷商品：標題 icon 底色紫轉藍（OceanBlueSolid，同 Android 一致）；
  外觀設定：標題 icon 轉閃爍圖（sparkles）＋珊瑚圓底；管理／新增清單本來已係藍圓底購物袋，保留。

## 多人協力藍色
- 協作視窗標題 icon 珊瑚底轉藍底；「改為單人操作清單」「將此清單升級為多人即時協作」
  「加入協作」三粒紫掣轉藍底白字（OceanBlueSolid）。成員建立者／協作者狀態徽章顏色不變；
  「我的」頁入口同管理清單每行協力掣本來已藍，保留。

## 已購買全灰（Android v54.56）
- 成個分類買晒：分類卡標題列底、邊框、標題 icon 轉灰 #868E96。
- 個別已購行：剔號圈（之前綠色）、數量 stepper 兩粒掣＋數量字、格價／編輯／刪除三掣
  全部轉灰；名刪除線、分類／數量／店舖牌、價錢本來已灰，保留。掣照撳得。

## 收據掃描結果 sheet
- 「關閉」掣深灰底（#4B5563）白字（之前淺灰底深色字）。
- sheet 底色由寫死白色改做跟淺色／暗黑切換（darkCardSurface）：之前暗黑模式
  淺色字喺白底上面睇唔到，同 Android v54.52 灰白 bug 同類，一併修好。
- 底部掣固定＋安全區（v91 已修）核實保留，唔會俾 Home indicator 遮。

## 改名（Android v54.63）
- 「管理店舖」→「管理/新增商店」（Manage/Add Stores）：商店選擇視窗底行、
  各店舖的商品底行、新增／編輯商品表單店舖旁掣、商店管理視窗標題，全部改齊。
- 種類選擇視窗底行「新增自訂分類」→「管理/新增分類」（Manage/Add Categories）＋鉛筆 icon；
  分類管理視窗標題「管理自訂分類」→「管理/新增分類」；「我的」頁入口英文同步。
  存貨視窗分類 chip 不變（同 Android 一致）。

## 底部「取消」改「關閉」（Android v54.54，最終狀態提前做）
- 每月開支、關鍵字特價、會員卡、優惠券、價錢走勢、今日特價底部掣全部「關閉」，
  全 App 再冇獨立「取消」掣（複合詞如「取消訂閱」不變）。

## App icon IG 幻彩漸變（Android v54.61/v54.62）
- 籃圖案不變，底轉 IG 漸變（#833AB4→#C13584→#E1306C→#FD1D1D→#F77737→#FCB045）。
- PNG 二進制入唔到 GitHub snapshot push：1024 icon 以 base64 文字存
  `icon-src/AppIcon-1024.png.b64`，GitHub Actions 同 Codemagic build 前解碼入
  asset catalog，並用 sips 衍生 256px 關於頁 icon（AboutIcon.imageset）。
- 關於頁顯示幻彩 icon＋v94.0。本地工作副本／ZIP 入面嘅 PNG 已係幻彩版。

## GitHub Actions 打包同 Codemagic 睇齊
- `build-ipa.yml` Package 步驟：ad-hoc 簽 nested frameworks、widget extension
  （RememberBuyWidget.entitlements）同 app（RememberBuy.entitlements）先 zip，
  同 codemagic.yaml 一致，等 SideStore／AltStore 知要 provision App Group，
  主頁小工具先攞到數據。Privacy keys 驗證步驟保留；artifact retention 保留 Wong 嘅 3 日。

## 差異／限制
- 狀態列文字未強制白色（SwiftUI 無直接 API，同 Stage A 一致）。
- 分享清單視窗冇 Android 嗰粒「管理多人即時協作」掣，冇嘢可轉藍；協作入口喺「我的」頁。
- 本地無 Swift compiler，編譯由 GitHub Actions 驗證。

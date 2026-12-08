import Foundation

/// v68 價錢走勢（由 Android v54.20 移植）：本地價錢歷史快照。
///
/// App 本身只查即時價錢，冇歷史數據來源，所以走勢係誠實嘅本地累積：
/// 每次成功查價（手動／背景 BGAppRefreshTask）就為嗰件追蹤商品記錄
/// 一個快照（當日一個點，價錢有變先更新）。圖表只畫已記錄嘅數據，
/// 絕對唔會捏造或者補填歷史價錢。記錄只存手機（PriceHistoryStore），
/// 唔寫 Firestore，唔使改 rules / schema。
struct PriceHistoryPoint: Codable, Hashable {
    var atMillis: Int64
    var wellcomePrice: Double? = nil
    var parknshopPrice: Double? = nil
    var lowestPrice: Double? = nil

    /// 嗰日嘅最低價：優先用已計好嘅 lowestPrice，否則取兩間店較平嗰個。
    var effectiveLowest: Double? {
        lowestPrice ?? [wellcomePrice, parknshopPrice].compactMap { $0 }.min()
    }
}

/// 價格追蹤卡用嘅走勢摘要：過去 30 日最低價＋迷你走勢線數據。
struct PriceTrendSummary {
    var lowest30d: Double? = nil
    /// 由舊到新嘅每日最低價（最多 30 個點），畀卡上面條 sparkline 用。
    var sparkPoints: [Double] = []
    var pointCount: Int = 0

    static func from(points: [PriceHistoryPoint], nowMillis: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> PriceTrendSummary {
        guard !points.isEmpty else { return PriceTrendSummary() }
        let cutoff = nowMillis - 30 * 24 * 60 * 60 * 1000
        let recent = points.filter { $0.atMillis >= cutoff }
        let lowest = recent.compactMap { $0.effectiveLowest }.min()
        let spark = Array(recent.compactMap { $0.effectiveLowest }.suffix(30))
        return PriceTrendSummary(lowest30d: lowest, sparkPoints: spark, pointCount: points.count)
    }
}

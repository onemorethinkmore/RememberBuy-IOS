import Foundation

// MARK: - v67 「收據掃描入單」（同 Android v54.19 一致）
//
// 收據只存喺手機（app Documents/receipts/），可經 Drive 備份上傳；
// 呢個版本唔加任何 Firestore collection，唔使改 rules / schema。

struct ReceiptLineItem: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var name: String = ""
    var quantity: Int = 1
    /// 單價（每件）。睇唔到就 nil，由用家喺結果頁補填。
    var unitPrice: Double? = nil
    /// 該行總價（quantity × unitPrice）。睇唔到就 nil。
    var lineTotal: Double? = nil
    /// 收據上該行的原文。
    var rawText: String = ""
    /// true = 呢行拆唔晒（名／價錢有唔肯定），結果頁會提示用家覆核。
    var needsReview: Bool = false

    /// 該行應計入合計的金額：有行總價就用佢，否則單價 × 數量。
    func effectiveTotal() -> Double? {
        if let lineTotal { return lineTotal }
        if let unitPrice { return unitPrice * Double(max(1, quantity)) }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, name, quantity, unitPrice, lineTotal, rawText, needsReview
    }

    init(
        id: String = UUID().uuidString,
        name: String = "",
        quantity: Int = 1,
        unitPrice: Double? = nil,
        lineTotal: Double? = nil,
        rawText: String = "",
        needsReview: Bool = false
    ) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.unitPrice = unitPrice
        self.lineTotal = lineTotal
        self.rawText = rawText
        self.needsReview = needsReview
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        quantity = (try? c.decodeIfPresent(Int.self, forKey: .quantity)) ?? 1
        unitPrice = try? c.decodeIfPresent(Double.self, forKey: .unitPrice)
        lineTotal = try? c.decodeIfPresent(Double.self, forKey: .lineTotal)
        rawText = (try? c.decodeIfPresent(String.self, forKey: .rawText)) ?? ""
        needsReview = (try? c.decodeIfPresent(Bool.self, forKey: .needsReview)) ?? false
    }
}

struct ScannedReceipt: Codable, Hashable, Identifiable {
    var id: String = ""
    var storeName: String = ""
    /// 收據日期，格式 YYYY-MM-DD；睇唔到就留空。
    var dateText: String = ""
    /// 收據總金額；睇唔到就 nil（合計由各行加出嚟）。
    var total: Double? = nil
    var lines: [ReceiptLineItem] = []
    /// 收據相片檔名（Documents/receipts/ 入面）；未儲存就 nil。
    var imageFileName: String? = nil
    /// 建立時間（毫秒 epoch，同 Android 一致）。
    var createdAtMillis: Int64 = 0
    /// v89 收據分類（本地 only，同 Android v54.46 一致）：食品雜貨／日用品／
    /// 個人護理／藥品／其他或手打；舊收據冇呢個欄位就預設 ""（顯示「未分類」）。
    /// 只存喺本地收據 JSON，唔經 Firestore，唔做分類統計。
    var category: String = ""
    /// v96 手動開支（Android v54.64 對齊）：true = 用家喺開支統計手動輸入嘅
    /// 一筆開支，唔係掃描收據；同收據存同一個 ReceiptStore，月結自然係
    /// 收據＋手動。冇相、冇逐行明細；收據記錄頁同最近收據會濾走。
    var isManual: Bool = false
    /// v96 手動開支嘅商品／項目名稱（isManual 先有值）。
    var itemName: String = ""

    var createdAt: Date { Date(timeIntervalSince1970: TimeInterval(createdAtMillis) / 1000) }

    /// 各行金額加總（只計有價錢嘅行）；收據本身無總額時用呢個。
    func computedTotal() -> Double? {
        var sum = 0.0
        var any = false
        for line in lines {
            if let t = line.effectiveTotal() {
                sum += t
                any = true
            }
        }
        return any ? sum : nil
    }

    func displayTotal() -> Double? { total ?? computedTotal() }

    enum CodingKeys: String, CodingKey {
        case id, storeName, dateText, total, lines, imageFileName, createdAtMillis, category, isManual, itemName
    }

    init(
        id: String = "",
        storeName: String = "",
        dateText: String = "",
        total: Double? = nil,
        lines: [ReceiptLineItem] = [],
        imageFileName: String? = nil,
        createdAtMillis: Int64 = 0,
        category: String = "",
        isManual: Bool = false,
        itemName: String = ""
    ) {
        self.id = id
        self.storeName = storeName
        self.dateText = dateText
        self.total = total
        self.lines = lines
        self.imageFileName = imageFileName
        self.createdAtMillis = createdAtMillis
        self.category = category
        self.isManual = isManual
        self.itemName = itemName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        storeName = (try? c.decodeIfPresent(String.self, forKey: .storeName)) ?? ""
        dateText = (try? c.decodeIfPresent(String.self, forKey: .dateText)) ?? ""
        total = try? c.decodeIfPresent(Double.self, forKey: .total)
        lines = (try? c.decodeIfPresent([ReceiptLineItem].self, forKey: .lines)) ?? []
        imageFileName = try? c.decodeIfPresent(String.self, forKey: .imageFileName)
        createdAtMillis = (try? c.decodeIfPresent(Int64.self, forKey: .createdAtMillis)) ?? 0
        category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? ""
        isManual = (try? c.decodeIfPresent(Bool.self, forKey: .isManual)) ?? false
        itemName = (try? c.decodeIfPresent(String.self, forKey: .itemName)) ?? ""
    }
}

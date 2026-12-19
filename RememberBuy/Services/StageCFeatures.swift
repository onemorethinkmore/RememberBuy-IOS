import Foundation
import SwiftUI
import UIKit

// MARK: - Stage C (v95) local-logic features
//
// Ports of the Android v54.57–v54.65 local features:
// similar products, monthly budget, list templates, receipt-to-storage,
// category expenses and list share image. Everything here is local-only:
// no Firestore, no network, no fabricated prices.

// MARK: - 1. Similar products (Android SimilarProducts.kt)

/// One similar product shown under the price-compare search results.
struct SimilarProduct: Identifiable, Hashable {
    let itemCode: String
    let productName: String
    let brandName: String
    let categoryName: String
    let wellcomePrice: Double?
    let wellcomeOffer: String?
    let parknshopPrice: Double?
    let parknshopOffer: String?

    var id: String {
        itemCode.isEmpty ? brandName + "|" + productName : itemCode
    }

    /// Cheapest of the two chain prices; nil when neither chain has a price.
    var lowestPrice: Double? {
        switch (wellcomePrice, parknshopPrice) {
        case let (wellcome?, parknshop?): return min(wellcome, parknshop)
        case let (wellcome?, nil): return wellcome
        case let (nil, parknshop?): return parknshop
        case (nil, nil): return nil
        }
    }
}

/// A search result the similar products are matched against.
struct SimilarProductSeed {
    let itemCode: String
    let productName: String
    let brandName: String
    let cat1: String
    let cat2: String
    let cat3: String
}

/// A candidate from the downloaded OPW table.
struct SimilarProductCandidate {
    let itemCode: String
    let productName: String
    let brandName: String
    let cat1: String
    let cat2: String
    let cat3: String
    let lowestPrice: Double?
}

enum SimilarProductMatcher {

    // Spec: number + unit (optional trailing 裝), e.g. 236毫升、6罐裝、1.5公斤、500g.
    // Unit words are only removed after a number, so 麵包 / 薯片 keep their characters.
    private static let specRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[0-9]+(\\.[0-9]+)?\\s*(毫升|公升|公斤|安士|升|克|磅|件|包|盒|支|罐|袋|瓶|排|條|片|粒|個|隻|樽|筒|卷|塊|對|雙|ml|cl|kg|oz|pcs|pack|g|l)?裝?"
    )
    private static let packWords = ["家庭裝", "孖裝", "套裝", "大包裝", "經濟裝"]
    private static let englishStopWords: Set<String> = [
        "ml", "cl", "kg", "oz", "pcs", "pack", "the", "and", "for"
    ]

    private static func compatibilityNormalized(_ input: String) -> String {
        // NFKC: compatibility decomposition, then canonical composition.
        input.decomposedStringWithCompatibilityMapping
            .precomposedStringWithCanonicalMapping
            .lowercased()
    }

    /// Normalize: NFKC, lowercase, strip whitespace and punctuation.
    static func normalize(_ input: String) -> String {
        let lowered = compatibilityNormalized(input)
        var stripSet = CharacterSet.whitespacesAndNewlines
        stripSet.formUnion(.punctuationCharacters)
        let kept = lowered.unicodeScalars.filter { !stripSet.contains($0) }
        return String(String.UnicodeScalarView(kept))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Brand + product name dedupe key (exclusion of shown results, candidate dedupe).
    static func nameKey(brandName: String, productName: String) -> String {
        normalize(brandName + productName)
    }

    /// Product-name keywords: brand prefix and number+unit specs removed, then
    /// Chinese bigrams and English words of length >= 3.
    /// Example: 「維他奶 原味豆漿 236毫升」brand「維他奶」-> {原味, 味豆, 豆漿}
    static func keywords(productName: String, brandName: String) -> Set<String> {
        // Light normalization (spaces kept for English word splitting):
        // NFKC, lowercase, punctuation to spaces.
        var text = compatibilityNormalized(productName)
        text = String(text.unicodeScalars.map { scalar -> Character in
            CharacterSet.punctuationCharacters.contains(scalar) ? " " : Character(scalar)
        })
        // Remove specs (number + unit) and pack words.
        if let regex = specRegex {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }
        for pack in packWords {
            text = text.replacingOccurrences(of: pack, with: " ")
        }

        var result: Set<String> = []
        // English words (brand words excluded).
        let brandWords = Set(splitOnNonLowercaseASCII(compatibilityNormalized(brandName)))
        for word in splitOnNonLowercaseASCII(text) {
            if word.count >= 3 && !englishStopWords.contains(word) && !brandWords.contains(word) {
                result.insert(word)
            }
        }
        // Chinese bigrams: drop the brand prefix, then bigram each run of
        // consecutive CJK characters (U+4E00...U+9FFF).
        var compact = normalize(text)
        let brand = normalize(brandName)
        if !brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && compact.hasPrefix(brand) {
            compact = String(compact.dropFirst(brand.count))
        }
        var run: [Character] = []
        func flushRun() {
            if run.count >= 2 {
                for index in 0..<(run.count - 1) {
                    result.insert(String([run[index], run[index + 1]]))
                }
            }
            run = []
        }
        for character in compact {
            let isCJK = character.unicodeScalars.allSatisfy {
                $0.value >= 0x4E00 && $0.value <= 0x9FFF
            }
            if isCJK {
                run.append(character)
            } else {
                flushRun()
            }
        }
        flushRun()
        return result
    }

    private static func splitOnNonLowercaseASCII(_ text: String) -> [String] {
        text.split(whereSeparator: { character in
            !(character.isASCII && character >= "a" && character <= "z")
        }).map(String.init)
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func scoreAgainstSeed(
        seed: SimilarProductSeed,
        seedKeywords: Set<String>,
        candidate: SimilarProductCandidate,
        candidateKeywords: Set<String>
    ) -> Int? {
        let sameCat3 = !isBlank(seed.cat3) && normalize(seed.cat3) == normalize(candidate.cat3)
        let sameCat2 = !isBlank(seed.cat2) && normalize(seed.cat2) == normalize(candidate.cat2)
        let sameCat1 = !isBlank(seed.cat1) && normalize(seed.cat1) == normalize(candidate.cat1)
        let seedHasCategory = !isBlank(seed.cat1) || !isBlank(seed.cat2) || !isBlank(seed.cat3)
        let shared = seedKeywords.intersection(candidateKeywords).count

        let qualifies: Bool
        if sameCat3 {
            qualifies = true
        } else if sameCat2 {
            qualifies = shared >= 1
        } else if sameCat1 {
            qualifies = shared >= 2
        } else if !seedHasCategory {
            qualifies = shared >= 2
        } else {
            qualifies = false
        }
        guard qualifies else { return nil }

        var score: Int
        if sameCat3 {
            score = 60
        } else if sameCat2 {
            score = 35
        } else if sameCat1 {
            score = 12
        } else {
            score = 0
        }
        score += min(shared * 10, 40)
        if !isBlank(seed.brandName)
            && normalize(seed.brandName) == normalize(candidate.brandName) {
            score -= 4
        }
        return score
    }

    /// Pick similar products from the candidates: exclude already-shown items,
    /// dedupe, score, sort (score desc, lowest price asc with nil last,
    /// product name), then cap at `limit`. Empty when nothing qualifies.
    static func rank(
        seeds: [SimilarProductSeed],
        candidates: [SimilarProductCandidate],
        excludeCodes: Set<String>,
        excludeNameKeys: Set<String>,
        limit: Int = 10
    ) -> [SimilarProductCandidate] {
        if seeds.isEmpty || candidates.isEmpty || limit <= 0 { return [] }
        let seedKeywords = seeds.map { keywords(productName: $0.productName, brandName: $0.brandName) }
        let seedNameKeys = Set(seeds.map { nameKey(brandName: $0.brandName, productName: $0.productName) })

        // Candidate dedupe: same brand + name keeps only the cheapest (no price last).
        var groupOrder: [String] = []
        var groups: [String: [SimilarProductCandidate]] = [:]
        for candidate in candidates {
            if !isBlank(candidate.itemCode) && excludeCodes.contains(candidate.itemCode) {
                continue
            }
            let key = nameKey(brandName: candidate.brandName, productName: candidate.productName)
            if excludeNameKeys.contains(key) || seedNameKeys.contains(key) {
                continue
            }
            if groups[key] == nil {
                groupOrder.append(key)
                groups[key] = []
            }
            groups[key]?.append(candidate)
        }
        var deduped: [SimilarProductCandidate] = []
        for key in groupOrder {
            guard let group = groups[key], let first = group.first else { continue }
            var cheapest = first
            for candidate in group.dropFirst() {
                let candidatePrice = candidate.lowestPrice ?? Double.greatestFiniteMagnitude
                let cheapestPrice = cheapest.lowestPrice ?? Double.greatestFiniteMagnitude
                if candidatePrice < cheapestPrice {
                    cheapest = candidate
                }
            }
            deduped.append(cheapest)
        }

        var scored: [(candidate: SimilarProductCandidate, score: Int)] = []
        for candidate in deduped {
            let candidateKeywords = keywords(
                productName: candidate.productName, brandName: candidate.brandName)
            var best: Int? = nil
            for index in seeds.indices {
                if let score = scoreAgainstSeed(
                    seed: seeds[index],
                    seedKeywords: seedKeywords[index],
                    candidate: candidate,
                    candidateKeywords: candidateKeywords
                ) {
                    best = max(best ?? score, score)
                }
            }
            if let best {
                scored.append((candidate: candidate, score: best))
            }
        }

        let sorted = scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            let lhsPrice = lhs.candidate.lowestPrice ?? Double.greatestFiniteMagnitude
            let rhsPrice = rhs.candidate.lowestPrice ?? Double.greatestFiniteMagnitude
            if lhsPrice != rhsPrice { return lhsPrice < rhsPrice }
            return lhs.candidate.productName < rhs.candidate.productName
        }
        return sorted.prefix(limit).map { $0.candidate }
    }
}

// MARK: - 2. Monthly budget (Android MonthlyBudget.kt + BudgetNotifier.kt)

enum MonthlyBudgetLogic {
    /// Reminder thresholds (percent): once at 80%, again past 100%.
    static let thresholds = [80, 100]

    enum Level {
        case none, ok, near, over
    }

    /// Current month key, e.g. "2026-12" (dedupe; resets every month).
    static func monthKey(now: Date = Date()) -> String {
        let components = Calendar.current.dateComponents([.year, .month], from: now)
        return String(format: "%04d-%02d", components.year ?? 0, components.month ?? 0)
    }

    /// Month a receipt belongs to: receipt date first, stored time as fallback.
    static func receiptMonthKey(_ receipt: ScannedReceipt) -> String? {
        let parts = receipt.dateText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "-")
        if parts.count == 3,
           let year = Int(parts[0]),
           let month = Int(parts[1]),
           (2000...2100).contains(year),
           (1...12).contains(month) {
            return String(format: "%04d-%02d", year, month)
        }
        if receipt.createdAtMillis > 0 {
            return monthKey(
                now: Date(timeIntervalSince1970: Double(receipt.createdAtMillis) / 1000))
        }
        return nil
    }

    /// This month's receipt total (receipts without a positive total excluded).
    static func thisMonthTotal(receipts: [ScannedReceipt], now: Date = Date()) -> Double {
        let key = monthKey(now: now)
        var sum = 0.0
        for receipt in receipts where receiptMonthKey(receipt) == key {
            if let total = receipt.displayTotal(), total > 0 {
                sum += total
            }
        }
        return sum
    }

    /// Thresholds newly crossed going from `beforeTotal` to `afterTotal`.
    /// Budget 3000, 2000 -> 2600 crosses 80% (2400) -> [80];
    /// jumping straight to 3200 -> [80, 100]. No/invalid budget -> [].
    static func crossedThresholds(
        beforeTotal: Double, afterTotal: Double, budget: Double?
    ) -> [Int] {
        guard let budget, budget > 0, budget.isFinite else { return [] }
        return thresholds.filter { pct in
            let line = budget * Double(pct) / 100.0
            return beforeTotal < line && afterTotal >= line
        }
    }

    /// Fraction of the budget used (may exceed 1; display clamps itself).
    static func progressFraction(spent: Double, budget: Double?) -> Double {
        guard let budget, budget > 0, budget.isFinite else { return 0 }
        return max(spent / budget, 0)
    }

    static func level(spent: Double, budget: Double?) -> Level {
        guard let budget, budget > 0, budget.isFinite else { return .none }
        let fraction = spent / budget
        if fraction >= 1.0 { return .over }
        if fraction >= 0.8 { return .near }
        return .ok
    }

    /// Dedupe record value: "2026-12|80".
    static func notifiedKey(monthKey: String, threshold: Int) -> String {
        monthKey + "|" + String(threshold)
    }

    /// Keep only this month's and last month's dedupe records.
    static func pruneNotified(_ notified: Set<String>, now: Date = Date()) -> Set<String> {
        var keep: Set<String> = [monthKey(now: now)]
        if let previous = Calendar.current.date(byAdding: .month, value: -1, to: now) {
            keep.insert(monthKey(now: previous))
        }
        return notified.filter { entry in
            let month = entry.components(separatedBy: "|").first ?? entry
            return keep.contains(month)
        }
    }
}

/// Monthly budget local storage (UserDefaults, never synced).
enum MonthlyBudgetStore {
    private static let budgetKey = "rb_monthly_budget_amount"
    private static let notifiedKey = "rb_monthly_budget_notified"

    /// Configured monthly budget (HK$); nil when unset or invalid.
    static func loadBudget() -> Double? {
        guard let raw = UserDefaults.standard.object(forKey: budgetKey),
              let number = raw as? NSNumber else {
            return nil
        }
        let value = number.doubleValue
        return (value > 0 && value.isFinite) ? value : nil
    }

    static func saveBudget(_ amount: Double?) {
        if let amount, amount > 0, amount.isFinite {
            UserDefaults.standard.set(amount, forKey: budgetKey)
        } else {
            UserDefaults.standard.removeObject(forKey: budgetKey)
        }
    }

    static func loadNotified() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: notifiedKey) ?? [])
    }

    static func saveNotified(_ notified: Set<String>) {
        UserDefaults.standard.set(Array(notified), forKey: notifiedKey)
    }
}

/// Monthly budget reminder: when a receipt change pushes this month's spend
/// across 80% / 100% of the budget, post one local notification per threshold
/// per month. Crossing both at once only posts the highest (100%), but both
/// are recorded as notified so 80% is not posted later.
enum MonthlyBudgetNotifier {

    static func checkAfterReceiptChange(
        before: [ScannedReceipt], after: [ScannedReceipt]
    ) async {
        guard let budget = MonthlyBudgetStore.loadBudget() else { return }
        let now = Date()
        let beforeTotal = MonthlyBudgetLogic.thisMonthTotal(receipts: before, now: now)
        let afterTotal = MonthlyBudgetLogic.thisMonthTotal(receipts: after, now: now)
        let crossed = MonthlyBudgetLogic.crossedThresholds(
            beforeTotal: beforeTotal, afterTotal: afterTotal, budget: budget)
        if crossed.isEmpty { return }

        let month = MonthlyBudgetLogic.monthKey(now: now)
        var notified = MonthlyBudgetLogic.pruneNotified(
            MonthlyBudgetStore.loadNotified(), now: now)
        let fresh = crossed.filter { threshold in
            !notified.contains(
                MonthlyBudgetLogic.notifiedKey(monthKey: month, threshold: threshold))
        }
        // Record every crossed threshold as handled whether or not the
        // notification can be posted (e.g. permission denied), so saving
        // another receipt does not retry it.
        for threshold in crossed {
            notified.insert(
                MonthlyBudgetLogic.notifiedKey(monthKey: month, threshold: threshold))
        }
        MonthlyBudgetStore.saveNotified(notified)
        guard let threshold = fresh.max() else { return }
        guard await PriceNotificationService.isAuthorized() else { return }

        let isEnglish = UserDefaults.standard.string(forKey: "rb_app_language") == "en"
        let spentText = formatMoney(afterTotal)
        let budgetText = formatMoney(budget)
        let title: String
        if threshold >= 100 {
            title = isEnglish ? "Over your monthly budget" : "已超出每月預算"
        } else {
            title = isEnglish ? "Budget 80% used" : "每月預算用咗 80%"
        }
        let body: String
        if isEnglish {
            body = "This month you've spent HK$" + spentText
                + " of your HK$" + budgetText + " budget."
        } else {
            body = "今個月已使 HK$" + spentText + "，預算係 HK$" + budgetText + "。"
        }
        await PriceNotificationService.postNotification(
            title: title,
            body: body,
            identifier: "monthly-budget-" + month + "-" + String(threshold),
            categoryIdentifier: "monthlyBudget"
        )
    }

    /// HK$ amount text: whole dollars drop the ".00", otherwise two decimals.
    private static func formatMoney(_ value: Double) -> String {
        let text = String(format: "%.2f", value)
        if text.hasSuffix(".00") {
            return String(text.dropLast(3))
        }
        return text
    }
}

// MARK: - 3. List templates (Android ListTemplates.kt)

struct TemplateItem: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var name: String = ""
    var category: String = "其他"
    var quantity: Int = 1
    var unit: String = "個"

    enum CodingKeys: String, CodingKey {
        case id, name, category, quantity, unit
    }
}

extension TemplateItem {
    /// Tolerant decoding: missing fields fall back to the defaults above.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "其他"
        quantity = try container.decodeIfPresent(Int.self, forKey: .quantity) ?? 1
        unit = try container.decodeIfPresent(String.self, forKey: .unit) ?? "個"
    }
}

struct ListTemplate: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var name: String = ""
    var items: [TemplateItem] = []
    /// true = built-in preset (cannot be deleted); custom templates are false.
    var isPreset: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, name, items, isPreset
    }
}

extension ListTemplate {
    /// Tolerant decoding: missing fields fall back to the defaults above.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        items = try container.decodeIfPresent([TemplateItem].self, forKey: .items) ?? []
        isPreset = try container.decodeIfPresent(Bool.self, forKey: .isPreset) ?? false
    }
}

enum ListTemplatePresets {
    private static func item(
        _ name: String, _ category: String, _ unit: String = "個", quantity: Int = 1
    ) -> TemplateItem {
        TemplateItem(name: name, category: category, quantity: quantity, unit: unit)
    }

    static let all: [ListTemplate] = [
        ListTemplate(
            id: "preset_hotpot",
            name: "打邊爐",
            items: [
                item("肥牛片", "肉品", "盒"),
                item("豬肉片", "肉品", "盒"),
                item("魚蛋", "冷凍", "包"),
                item("牛丸", "冷凍", "包"),
                item("蟹柳", "冷凍", "包"),
                item("生菜", "蔬菜", "棵"),
                item("茼蒿", "蔬菜", "扎"),
                item("金菇", "蔬菜", "包"),
                item("冬菇", "蔬菜", "包"),
                item("豆腐", "乾貨", "盒"),
                item("炸魚皮", "乾貨", "包"),
                item("烏冬", "乾貨", "包"),
                item("沙茶醬", "調味料", "樽"),
                item("汽水", "飲料", "支", quantity: 2)
            ],
            isPreset: true
        ),
        ListTemplate(
            id: "preset_bbq",
            name: "BBQ",
            items: [
                item("雞翼", "肉品", "包"),
                item("豬扒", "肉品", "包"),
                item("牛扒", "肉品", "包"),
                item("腸仔", "冷凍", "包"),
                item("魚蛋", "冷凍", "包"),
                item("粟米", "蔬菜", "條", quantity: 4),
                item("蕃薯", "蔬菜", "個", quantity: 4),
                item("棉花糖", "零食", "包"),
                item("蜜糖", "調味料", "樽"),
                item("燒烤叉", "日常用品", "包"),
                item("錫紙", "日常用品", "卷"),
                item("紙巾", "日常用品", "包")
            ],
            isPreset: true
        ),
        ListTemplate(
            id: "preset_travel",
            name: "去旅行",
            items: [
                item("旅行裝洗頭水", "日常用品", "支"),
                item("牙刷", "日常用品", "支"),
                item("牙膏", "日常用品", "支"),
                item("濕紙巾", "日常用品", "包"),
                item("充電線", "日常用品", "條"),
                item("旅行轉插頭", "日常用品", "個"),
                item("拖鞋", "日常用品", "對"),
                item("密實袋", "日常用品", "盒"),
                item("藥水膠布", "日常用品", "盒"),
                item("頸枕", "日常用品", "個"),
                item("眼罩", "日常用品", "個")
            ],
            isPreset: true
        ),
        ListTemplate(
            id: "preset_moving",
            name: "搬屋",
            items: [
                item("紙箱", "日常用品", "個", quantity: 10),
                item("封箱膠紙", "日常用品", "卷", quantity: 2),
                item("泡泡紙", "日常用品", "卷"),
                item("垃圾袋", "日常用品", "包"),
                item("清潔劑", "日常用品", "支"),
                item("抹布", "日常用品", "包"),
                item("工作手套", "日常用品", "對"),
                item("標籤貼紙", "日常用品", "包"),
                item("剪刀", "日常用品", "把"),
                item("飲用水", "飲料", "支", quantity: 2)
            ],
            isPreset: true
        )
    ]
}

/// Template-apply pure logic: items already on the target list (unpurchased,
/// same name) are not added again (counted as skipped); duplicates inside
/// the template itself merge their quantities first.
enum TemplateApplyPlanner {
    struct Plan {
        let toAdd: [TemplateItem]
        let skippedCount: Int
    }

    static func normalizeName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func plan(
        templateItems: [TemplateItem],
        existingUnpurchasedNames: [String]
    ) -> Plan {
        let existing = Set(existingUnpurchasedNames.map { normalizeName($0) })
        var order: [String] = []
        var merged: [String: TemplateItem] = [:]
        for raw in templateItems {
            let name = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { continue }
            let key = normalizeName(name)
            if var previous = merged[key] {
                previous.quantity += max(raw.quantity, 1)
                merged[key] = previous
            } else {
                var item = raw
                item.name = name
                item.quantity = max(raw.quantity, 1)
                merged[key] = item
                order.append(key)
            }
        }
        let mergedItems = order.compactMap { merged[$0] }
        let toAdd = mergedItems.filter { !existing.contains(normalizeName($0.name)) }
        return Plan(toAdd: toAdd, skippedCount: mergedItems.count - toAdd.count)
    }
}

/// Preset-template editing: the user's edited preset is stored as a local
/// override with the same id; display/apply uses the override's items while
/// name / id / isPreset stay the built-in preset's.
enum PresetTemplateOverrides {

    /// Clean edited items: drop blank names, quantity at least 1,
    /// blank unit/category fall back to defaults.
    static func sanitizeItems(_ items: [TemplateItem]) -> [TemplateItem] {
        items.compactMap { raw in
            let name = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { return nil }
            let unit = raw.unit.trimmingCharacters(in: .whitespacesAndNewlines)
            return TemplateItem(
                id: raw.id,
                name: name,
                category: CategoryPalette.sanitizeCategory(raw.category),
                quantity: max(raw.quantity, 1),
                unit: unit.isEmpty ? "個" : unit
            )
        }
    }

    /// Built-in presets plus local overrides, as actually shown/applied.
    static func merge(
        presets: [ListTemplate], overrides: [ListTemplate]
    ) -> [ListTemplate] {
        var byId: [String: ListTemplate] = [:]
        for override in overrides {
            byId[override.id] = override
        }
        return presets.map { preset in
            guard let override = byId[preset.id] else { return preset }
            let items = sanitizeItems(override.items)
            if items.isEmpty { return preset }
            var merged = preset
            merged.items = items
            return merged
        }
    }
}

/// Custom templates and preset overrides, stored only on this device under
/// Documents/list_templates/ (never synced).
enum ListTemplateStore {
    private static var directoryURL: URL? {
        guard let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        return documents.appendingPathComponent("list_templates", isDirectory: true)
    }

    private static var templatesURL: URL? {
        directoryURL?.appendingPathComponent("templates.json")
    }

    private static var overridesURL: URL? {
        directoryURL?.appendingPathComponent("preset_overrides.json")
    }

    private static func load(from url: URL?) -> [ListTemplate] {
        guard let url,
              let data = try? Data(contentsOf: url),
              let templates = try? JSONDecoder().decode([ListTemplate].self, from: data)
        else {
            return []
        }
        return templates
    }

    private static func write(_ templates: [ListTemplate], to url: URL?) {
        guard let url, let directory = directoryURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(templates)
            try data.write(to: url, options: .atomic)
        } catch {
            // Local-only convenience data; a failed write just keeps the old file.
        }
    }

    static func loadCustom() -> [ListTemplate] {
        load(from: templatesURL).map { template in
            var copy = template
            copy.isPreset = false
            return copy
        }
    }

    static func saveCustom(_ templates: [ListTemplate]) {
        write(templates.filter { !$0.isPreset }, to: templatesURL)
    }

    /// The user's edited preset overrides (empty when never edited).
    static func loadPresetOverrides() -> [ListTemplate] {
        load(from: overridesURL)
            .filter { $0.id.hasPrefix("preset_") }
            .map { template in
                var copy = template
                copy.isPreset = true
                return copy
            }
    }

    /// Save one preset's edited version (overrides the built-in original).
    /// An edit that sanitizes to no items is ignored.
    static func savePresetOverride(_ template: ListTemplate) {
        let items = PresetTemplateOverrides.sanitizeItems(template.items)
        if items.isEmpty { return }
        var override = template
        override.items = items
        override.isPreset = true
        let updated = loadPresetOverrides().filter { $0.id != template.id } + [override]
        write(updated, to: overridesURL)
    }

    /// Delete an override, restoring the built-in preset.
    static func clearPresetOverride(presetId: String) {
        write(
            loadPresetOverrides().filter { $0.id != presetId },
            to: overridesURL)
    }
}

// MARK: - 4. Receipt to storage (Android ReceiptToStorage.kt)

/// Scanned receipt auto-import into storage: guess a category from the item
/// name keywords, then give an estimated expiry by category. The expiry is
/// only an estimate (the UI says so) and stays editable in storage.
enum ReceiptToStorageLogic {

    /// Category -> estimated shelf life in days (from the day it is stored).
    static func estimatedExpiryDays(category: String) -> Int {
        switch category.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "海鮮": return 2
        case "肉品": return 3
        case "蔬菜": return 5
        case "生果": return 7
        case "飲料": return 30
        case "冷凍": return 60
        case "零食": return 60
        case "乾貨": return 90
        case "調味料": return 180
        case "日常用品": return 365
        default: return 14 // unknown category: a middle value, labelled an estimate
        }
    }

    /// Estimated expiry date (local midnight): today + estimated days.
    static func estimatedExpiryDate(category: String, now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        return calendar.date(
            byAdding: .day,
            value: estimatedExpiryDays(category: category),
            to: startOfToday
        ) ?? startOfToday
    }

    private static let keywords: [(category: String, words: [String])] = [
        ("海鮮", ["魚", "蝦", "蟹", "貝", "蜆", "蠔", "魷魚", "墨魚", "帶子", "海鮮", "三文魚"]),
        ("肉品", ["豬", "牛", "雞", "羊", "鴨", "肉", "扒", "翼", "排骨", "火腿", "煙肉", "腸仔", "午餐肉"]),
        ("冷凍", ["急凍", "冷凍", "雪糕", "魚蛋", "牛丸", "餃子", "雲吞", "蟹柳"]),
        ("蔬菜", ["菜", "瓜", "茄", "菇", "蔥", "蒜", "薑", "薯", "粟米", "蘿蔔", "豆角", "椒", "芹"]),
        ("生果", ["蘋果", "橙", "蕉", "梨", "提子", "西瓜", "芒果", "士多啤梨", "藍莓", "檸檬", "奇異果", "桃", "李"]),
        ("飲料", ["奶", "豆漿", "豆奶", "汽水", "果汁", "茶", "咖啡", "啤酒", "水", "可樂", "維他"]),
        ("零食", ["薯片", "餅", "糖", "朱古力", "花生", "果仁", "蝦片", "紫菜"]),
        ("調味料", ["醬", "豉油", "生抽", "老抽", "醋", "鹽", "糖", "胡椒", "麻油", "蠔油", "味精", "沙茶"]),
        ("乾貨", ["米", "麵", "粉", "麥皮", "燕麥", "罐頭", "午餐", "意粉", "烏冬", "米粉", "麵包", "蛋"]),
        ("日常用品", ["紙巾", "廁紙", "洗頭水", "沐浴", "牙膏", "牙刷", "洗衣", "洗潔精", "垃圾袋", "漂白", "消毒", "濕紙巾"])
    ]

    /// Guess a category from the item name; 「其他」 when nothing matches.
    /// Order matters: e.g. 魚蛋 must hit 冷凍 before 海鮮 and 生抽 must hit
    /// 調味料 before 蔬菜, so condiments / frozen / household are checked
    /// ahead of the fresh categories.
    static func guessCategory(itemName: String) -> String {
        let name = itemName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "其他" }
        let priority = [
            "調味料", "冷凍", "日常用品", "海鮮", "肉品",
            "蔬菜", "生果", "飲料", "零食", "乾貨"
        ]
        for category in priority {
            let words = keywords.first { $0.category == category }?.words ?? []
            if words.contains(where: { name.contains($0) }) {
                return category
            }
        }
        return "其他"
    }
}

/// Which receipts have already been imported into storage (local only,
/// so the same receipt is not imported twice). Keeps the last 200 ids.
enum ReceiptStorageImportStore {
    private static let key = "rb_receipt_storage_added_ids"
    private static let maxKept = 200

    static func hasImported(receiptId: String) -> Bool {
        let id = receiptId.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.isEmpty { return false }
        let ids = UserDefaults.standard.stringArray(forKey: key) ?? []
        return ids.contains(id)
    }

    static func markImported(receiptId: String) {
        let id = receiptId.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.isEmpty { return }
        var ids = UserDefaults.standard.stringArray(forKey: key) ?? []
        ids.removeAll { $0 == id }
        ids.append(id)
        if ids.count > maxKept {
            ids = Array(ids.suffix(maxKept))
        }
        UserDefaults.standard.set(ids, forKey: key)
    }
}

// MARK: - 5. Category expenses

struct CategoryExpense: Identifiable {
    let category: String
    let total: Double
    let receiptCount: Int

    var id: String { category }
}

/// This month's spend grouped by receipt category (local receipts only).
enum ExpenseCategoryStats {

    /// Current month only; receipts need a positive display total. The
    /// category is trimmed and a blank category stays blank (shown as
    /// uncategorized by the UI). Sorted by total desc, then category.
    static func summarize(
        receipts: [ScannedReceipt], now: Date = Date()
    ) -> [CategoryExpense] {
        let month = MonthlyBudgetLogic.monthKey(now: now)
        var totals: [String: Double] = [:]
        var counts: [String: Int] = [:]
        for receipt in receipts {
            guard MonthlyBudgetLogic.receiptMonthKey(receipt) == month,
                  let total = receipt.displayTotal(), total > 0 else {
                continue
            }
            let category = receipt.category
                .trimmingCharacters(in: .whitespacesAndNewlines)
            totals[category, default: 0] += total
            counts[category, default: 0] += 1
        }
        return totals
            .map { entry in
                CategoryExpense(
                    category: entry.key,
                    total: entry.value,
                    receiptCount: counts[entry.key] ?? 0)
            }
            .sorted { lhs, rhs in
                if lhs.total != rhs.total { return lhs.total > rhs.total }
                return lhs.category < rhs.category
            }
    }

    private static let customCycle = [
        "#00A0B0", "#E84C8E", "#5B8C00", "#B7791F", "#005BAC", "#C8102E"
    ]

    /// Fixed colours for the built-in receipt categories (Chinese and English
    /// names); custom categories cycle by their position in the summary.
    static func color(category: String, index: Int) -> Color {
        switch category.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "食品雜貨", "Groceries":
            return Color(hex: "#18B26B")
        case "日用品", "Household":
            return Color(hex: "#1F8FEB")
        case "個人護理", "Personal care":
            return Color(hex: "#EC759F")
        case "藥品", "Medicine":
            return Color(hex: "#F08A17")
        case "其他", "Other":
            return Color(hex: "#8B5CF6")
        case "":
            return Color(hex: "#8B94A1")
        default:
            let count = customCycle.count
            let slot = ((index % count) + count) % count
            return Color(hex: customCycle[slot])
        }
    }
}

// MARK: - 6. List share image (Android ListShareImage.kt)

/// Renders the current list as one clean image (not a screenshot, so no
/// shelf background or navigation bar) for sharing to WhatsApp etc.
/// Pink header uses the app-icon pink #EC759F. Long lists grow taller;
/// at most `maxItems` rows are drawn and the rest is noted at the end.
enum ListShareImageRenderer {
    static let maxItems = 300

    private static let width: CGFloat = 1080
    private static let margin: CGFloat = 64
    private static let headerHeight: CGFloat = 230
    private static let sectionHeight: CGFloat = 84
    private static let rowHeight: CGFloat = 92
    private static let footerHeight: CGFloat = 110
    private static let maxHeight: CGFloat = 16000

    private static let pink = UIColor(red: 0xEC / 255, green: 0x75 / 255, blue: 0x9F / 255, alpha: 1)
    private static let ink = UIColor(red: 0x2B / 255, green: 0x2B / 255, blue: 0x2B / 255, alpha: 1)
    private static let muted = UIColor(red: 0x8B / 255, green: 0x94 / 255, blue: 0xA1 / 255, alpha: 1)
    private static let lineColor = UIColor(red: 0xE8 / 255, green: 0xE2 / 255, blue: 0xDC / 255, alpha: 1)
    private static let checkGreen = UIColor(red: 0x18 / 255, green: 0xB2 / 255, blue: 0x6B / 255, alpha: 1)

    private struct ShareRow {
        let name: String
        let detail: String // e.g. "2 包 · 惠康"; empty when there is none
        let purchased: Bool
    }

    private static func shareRows(items: [ShoppingItem]) -> [ShareRow] {
        let sorted = items.sorted { lhs, rhs in
            if lhs.isPurchased != rhs.isPurchased {
                return !lhs.isPurchased && rhs.isPurchased
            }
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            return lhs.name < rhs.name
        }
        return sorted.map { item in
            let unit = (item.unit ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let quantityText = [String(item.quantity), unit]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let store = (item.storeName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = [quantityText, store]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            return ShareRow(name: item.name, detail: detail, purchased: item.isPurchased)
        }
    }

    /// Returns nil for an empty list (the caller shows a hint instead).
    static func render(
        listName: String,
        items: [ShoppingItem],
        isEnglish: Bool,
        now: Date = Date()
    ) -> UIImage? {
        if items.isEmpty { return nil }
        let rows = shareRows(items: items)
        let shown = Array(rows.prefix(maxItems))
        let hiddenCount = rows.count - shown.count
        let toBuy = shown.filter { !$0.purchased }
        let bought = shown.filter { $0.purchased }

        let nameFont = UIFont.systemFont(ofSize: 46)
        // Measure how many lines each name needs (long names wrap, row grows).
        func height(of row: ShareRow) -> CGFloat {
            let available = max(width - margin * 2 - 76 - 300, 200)
            let lines = wrapText(row.name, font: nameFont, maxWidth: available).count
            return rowHeight + CGFloat(max(lines - 1, 0)) * 56
        }
        var totalHeight = headerHeight + footerHeight + 32
        if !toBuy.isEmpty {
            totalHeight += sectionHeight + toBuy.reduce(0) { $0 + height(of: $1) }
        }
        if !bought.isEmpty {
            totalHeight += sectionHeight + bought.reduce(0) { $0 + height(of: $1) }
        }
        if hiddenCount > 0 { totalHeight += 72 }
        let imageHeight = min(max(totalHeight, 480), maxHeight)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: width, height: imageHeight), format: format)

        return renderer.image { context in
            let cg = context.cgContext
            UIColor.white.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: width, height: imageHeight))

            // Header: pink background + list name + date/counts.
            pink.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: width, height: headerHeight))
            let titleFont = UIFont.boldSystemFont(ofSize: 64)
            let appName = isEnglish ? "RememberBuy" : "記住買"
            let title = appName + " · " + listName
            drawText(
                ellipsize(title, font: titleFont, maxWidth: width - margin * 2),
                font: titleFont, color: .white, x: margin, baseline: 108)
            let dateFormatter = DateFormatter()
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateText = dateFormatter.string(from: now)
            let toBuyCount = rows.filter { !$0.purchased }.count
            let boughtCount = rows.count - toBuyCount
            let counts: String
            if isEnglish {
                counts = dateText + " · " + String(toBuyCount) + " to buy · "
                    + String(boughtCount) + " bought"
            } else {
                counts = dateText + " · 待購買 " + String(toBuyCount)
                    + " 件 · 已購買 " + String(boughtCount) + " 件"
            }
            drawText(
                counts, font: UIFont.systemFont(ofSize: 40),
                color: UIColor.white.withAlphaComponent(235.0 / 255.0),
                x: margin, baseline: 178)

            var y = headerHeight + 16
            let sectionFont = UIFont.boldSystemFont(ofSize: 44)
            let detailFont = UIFont.systemFont(ofSize: 40)

            func drawSection(title: String, sectionRows: [ShareRow]) {
                if sectionRows.isEmpty { return }
                drawText(title, font: sectionFont, color: pink, x: margin, baseline: y + 58)
                y += sectionHeight
                for row in sectionRows {
                    let currentRowHeight = height(of: row)
                    let baseline = y + 60
                    // Checkbox (ticked when purchased).
                    let box = CGRect(x: margin, y: baseline - 40, width: 48, height: 48)
                    let boxPath = UIBezierPath(roundedRect: box, cornerRadius: 10)
                    boxPath.lineWidth = 4
                    muted.setStroke()
                    boxPath.stroke()
                    if row.purchased {
                        let check = UIBezierPath()
                        check.move(to: CGPoint(x: box.minX + 9, y: box.midY))
                        check.addLine(to: CGPoint(x: box.midX - 2, y: box.maxY - 10))
                        check.addLine(to: CGPoint(x: box.maxX - 7, y: box.minY + 10))
                        check.lineWidth = 7
                        check.lineCapStyle = .round
                        check.lineJoinStyle = .round
                        checkGreen.setStroke()
                        check.stroke()
                    }
                    let available = max(width - margin * 2 - 76 - 300, 200)
                    let nameLines = wrapText(row.name, font: nameFont, maxWidth: available)
                    for (index, lineText) in nameLines.enumerated() {
                        drawNameLine(
                            lineText, font: nameFont, purchased: row.purchased,
                            x: margin + 76, baseline: baseline + CGFloat(index) * 56)
                    }
                    if !row.detail.isEmpty {
                        let detailText = ellipsize(row.detail, font: detailFont, maxWidth: 380)
                        let detailWidth = textWidth(detailText, font: detailFont)
                        drawText(
                            detailText, font: detailFont, color: muted,
                            x: width - margin - detailWidth, baseline: baseline)
                    }
                    y += currentRowHeight
                    let divider = UIBezierPath()
                    divider.move(to: CGPoint(x: margin, y: y - 8))
                    divider.addLine(to: CGPoint(x: width - margin, y: y - 8))
                    divider.lineWidth = 2
                    lineColor.setStroke()
                    divider.stroke()
                }
            }

            drawSection(title: isEnglish ? "To Buy" : "待購買", sectionRows: toBuy)
            drawSection(title: isEnglish ? "Purchased" : "已購買", sectionRows: bought)
            if hiddenCount > 0 {
                let moreText = isEnglish
                    ? "…and " + String(hiddenCount) + " more item(s)"
                    : "…仲有 " + String(hiddenCount) + " 件"
                drawText(
                    moreText, font: UIFont.systemFont(ofSize: 40), color: muted,
                    x: margin, baseline: y + 52)
                y += 72
            }

            // Footer.
            let footerFont = UIFont.systemFont(ofSize: 36)
            let footerText = isEnglish ? "Shared from RememberBuy" : "由「記住買」分享"
            let footerWidth = textWidth(footerText, font: footerFont)
            drawText(
                footerText, font: footerFont, color: muted,
                x: (width - footerWidth) / 2, baseline: imageHeight - 44)
        }
    }

    // MARK: Text helpers (NSString drawing, baseline-based like Android Canvas)

    private static func textWidth(_ text: String, font: UIFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private static func drawText(
        _ text: String, font: UIFont, color: UIColor, x: CGFloat, baseline: CGFloat
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        (text as NSString).draw(
            at: CGPoint(x: x, y: baseline - font.ascender),
            withAttributes: attributes)
    }

    private static func drawNameLine(
        _ text: String, font: UIFont, purchased: Bool, x: CGFloat, baseline: CGFloat
    ) {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: purchased ? muted : ink
        ]
        if purchased {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = muted
        }
        NSAttributedString(string: text, attributes: attributes).draw(
            at: CGPoint(x: x, y: baseline - font.ascender))
    }

    /// Greedy character wrap, at most 3 lines; overflow ends with an ellipsis.
    private static func wrapText(
        _ text: String, font: UIFont, maxWidth: CGFloat
    ) -> [String] {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [""]
        }
        var lines: [String] = []
        var rest = text
        while !rest.isEmpty {
            let count = fittingCharacterCount(rest, font: font, maxWidth: maxWidth)
            if count <= 0 { break }
            lines.append(String(rest.prefix(count)))
            rest = String(rest.dropFirst(count))
            if lines.count >= 3 {
                if !rest.isEmpty {
                    lines[lines.count - 1] = ellipsize(
                        lines[lines.count - 1] + rest, font: font, maxWidth: maxWidth)
                }
                break
            }
        }
        return lines.isEmpty ? [text] : lines
    }

    private static func ellipsize(
        _ text: String, font: UIFont, maxWidth: CGFloat
    ) -> String {
        if textWidth(text, font: font) <= maxWidth { return text }
        let ellipsisWidth = textWidth("…", font: font)
        let count = fittingCharacterCount(
            text, font: font, maxWidth: max(maxWidth - ellipsisWidth, 0))
        return String(text.prefix(count)) + "…"
    }

    /// How many leading characters fit within `maxWidth` (at least 1 when the
    /// text is non-empty and any width is available, so wrapping progresses).
    private static func fittingCharacterCount(
        _ text: String, font: UIFont, maxWidth: CGFloat
    ) -> Int {
        if text.isEmpty || maxWidth <= 0 { return 0 }
        var low = 0
        var high = text.count
        while low < high {
            let mid = (low + high + 1) / 2
            if textWidth(String(text.prefix(mid)), font: font) <= maxWidth {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return max(low, 1)
    }
}

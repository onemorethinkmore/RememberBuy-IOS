import Foundation
import Observation

enum AppLanguage: String, CaseIterable, Codable {
    case zhHantHK = "zh-Hant-HK"
    case en = "en"

    var displayLabel: String {
        switch self {
        case .zhHantHK: return "繁體中文"
        case .en: return "English"
        }
    }
}

@Observable
final class LocalizationManager {
    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "rb_app_language")
        }
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: "rb_app_language")
        self.language = AppLanguage(rawValue: saved ?? "") ?? .zhHantHK
    }

    func text(_ zh: String, _ en: String) -> String {
        language == .zhHantHK ? zh : en
    }

    func category(_ raw: String) -> String {
        guard language == .en else { return raw }
        switch raw {
        case "全部": return "All"
        case "蔬菜": return "Vegetables"
        case "生果": return "Fruits"
        case "肉品": return "Meat"
        case "海鮮": return "Seafood"
        case "飲料": return "Drinks"
        case "零食": return "Snacks"
        case "乾貨": return "Dry Goods"
        case "調味料": return "Condiments"
        case "日常用品": return "Daily Goods"
        case "冷凍": return "Frozen"
        case "其他": return "Others"
        default: return raw
        }
    }

    func unit(_ raw: String) -> String {
        guard language == .en else { return raw }
        switch raw {
        case "個", "件", "條", "顆", "粒": return "pcs"
        case "隻", "只": return "pcs"
        case "排": return "packs"
        case "包", "袋": return "bags"
        case "瓶", "支", "樽": return "btl"
        case "盒", "箱": return "box"
        case "份": return "srv"
        case "克": return "g"
        case "斤": return "catty"
        case "公斤": return "kg"
        case "磅": return "lb"
        case "罐": return "can"
        default: return raw
        }
    }
}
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
}
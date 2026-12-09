import Foundation
import Security
import WidgetKit

// v76 主頁小工具（Android v54.33 移植）：App 將數字寫入 App Group 快照，
// 小工具 extension 只讀快照，唔使登入、唔使網絡。
// 呢個檔案同時編入 App 同 RememberBuyWidget 兩個 target（見 project.yml）。
//
// 簽名現實（sideload）：
// - SideStore／AltStore 會自動 provision App Group，但可能改名（加 team 後綴），
//   所以唔可以寫死 group ID，要由自己嘅 signed entitlements 讀返出嚟。
// - Sideloadly 會剝走 App Group entitlement：resolvedGroupID() 會係 nil，
//   所有寫入靜默跳過，App 照常運作，小工具只顯示空狀態，唔會整爛安裝。
// - 付費開發者帳戶／TestFlight：用 entitlements 檔案入面嘅 group.com.rememberbuy.ios。

/// 小工具快照：未寫過嘅數字係 nil，小工具嗰行會隱藏，唔顯示假零。
struct WidgetSnapshot: Codable {
    var listName: String? = nil
    var unpurchasedCount: Int? = nil
    var specialsTotal: Int? = nil
    var watchMatchCount: Int? = nil
    var keywordMatchCount: Int? = nil
    /// App 寫入時嘅介面語言（小工具讀唔到 App 嘅 UserDefaults）
    var isEnglish: Bool = false
    var updatedAt: TimeInterval = 0
}

enum WidgetSnapshotStore {
    /// entitlements 檔案宣告嘅 App Group（付費簽名時用呢個）
    static let declaredGroupID = "group.com.rememberbuy.ios"
    private static let snapshotKey = "rb_widget_snapshot_v1"
    static let widgetKind = "RememberBuyWidget"

    /// 由自己嘅 signed entitlements 讀 App Group ID。
    /// SideStore／AltStore 改名後仍然讀到啱嗰個；冇 App Group（例如 Sideloadly
    /// 剝走咗）就回 nil，呼叫方靜默跳過。
    static func resolvedGroupID() -> String? {
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        let entitlement = "com.apple.security.application-groups" as CFString
        guard let value = SecTaskCopyValueForEntitlement(task, entitlement, nil) else { return nil }
        let groups = value as? [String] ?? []
        if groups.contains(declaredGroupID) { return declaredGroupID }
        return groups.first
    }

    private static var sharedDefaults: UserDefaults? {
        guard let groupID = resolvedGroupID() else { return nil }
        return UserDefaults(suiteName: groupID)
    }

    static func load() -> WidgetSnapshot? {
        guard let data = sharedDefaults?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// 合併寫入：只改 mutate 掂到嘅欄位，其餘保留（清單數字同特價數字
    /// 由唔同地方、唔同時間寫入，唔可以互相覆蓋）。
    static func update(_ mutate: (inout WidgetSnapshot) -> Void) {
        guard let defaults = sharedDefaults else { return }
        var snapshot = load() ?? WidgetSnapshot()
        mutate(&snapshot)
        // 語言跟 App 目前設定（rb_app_language 存喺 App 自己嘅 defaults）
        snapshot.isEnglish = UserDefaults.standard.string(forKey: "rb_app_language") == AppLanguageRaw.english
        snapshot.updatedAt = Date().timeIntervalSince1970
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    static func updateList(name: String?, unpurchasedCount: Int) {
        update { snapshot in
            snapshot.listName = name
            snapshot.unpurchasedCount = unpurchasedCount
        }
    }

    static func updateSpecials(total: Int, watchMatchCount: Int, keywordMatchCount: Int) {
        update { snapshot in
            snapshot.specialsTotal = total
            snapshot.watchMatchCount = watchMatchCount
            snapshot.keywordMatchCount = keywordMatchCount
        }
    }
}

/// 同 LocalizationManager 嘅 AppLanguage rawValue 對齊，但唔 import App 嘅檔案
/// （小工具 target 冇 LocalizationManager）。
private enum AppLanguageRaw {
    static let english = "en"
}

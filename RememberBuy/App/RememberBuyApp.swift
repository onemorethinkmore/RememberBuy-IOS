import SwiftUI
import FirebaseCore
import FirebaseAppCheck
import GoogleSignIn
import BackgroundTasks

final class RememberBuyAppCheckFactory: NSObject, AppCheckProviderFactory {
    // SIDELOAD TEST BUILD ONLY (2026-12-03):
    // A free Apple ID sideload (unsigned CI IPA + Sideloadly) cannot pass
    // App Attest, and the iOS app is not registered for App Check in the
    // remember-buy Firebase project, so Firebase AI Logic returns 403.
    // This flag forces the Debug provider even in Release builds so the
    // device-generated debug token (shown in AIImageSearchDialog) can be
    // registered in Firebase Console > App Check > Manage debug tokens.
    // BEFORE any App Store / TestFlight release: set this to false,
    // register App Attest in the console, add the App Attest entitlement,
    // and remove the debug-token UI card. Never ship the debug provider
    // to real users.
    private let useSideloadDebugProvider = true

    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        if useSideloadDebugProvider {
            return AppCheckDebugProvider(app: app)
        }
        #if DEBUG || targetEnvironment(simulator)
        return AppCheckDebugProvider(app: app)
        #else
        if #available(iOS 14.0, *) {
            return AppAttestProvider(app: app)
        }
        return DeviceCheckProvider(app: app)
        #endif
    }
}

@main
struct RememberBuyApp: App {
    @State private var viewModel = ShoppingViewModel()
    @State private var localization = LocalizationManager()

    init() {
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            AppCheck.setAppCheckProviderFactory(RememberBuyAppCheckFactory())
            if FirebaseApp.app() == nil {
                FirebaseApp.configure()
            }
        }
        if let clientID = GoogleOAuthClientHelper.resolveClientID() {
            GoogleOAuthClientHelper.applyClientID(clientID)
        }
        BackupManager.registerBackgroundTask()
        PriceNotificationService.registerBackgroundTask()
        CouponReminderService.registerBackgroundTask()
    }

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainShoppingView()
                .environment(viewModel)
                .environment(localization)
                .preferredColorScheme(ThemeStore.shared.mode.colorScheme) // v72 暗黑模式
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
                .onChange(of: scenePhase) { _, phase in
                    // 返回前景時重新同步私人／協作清單，令多部裝置保持一致
                    if phase == .active {
                        viewModel.updateWidgetSnapshot() // v76 小工具數字跟前景刷新
                        Task { await viewModel.refreshOnForeground() }
                    }
                }
                .task {
                    await viewModel.bootstrap()
                    BackupManager.scheduleWeeklyBackup()
                    PriceNotificationService.scheduleNextCheck()
                    // 開 App 時即時查一次價（跌價會出本地通知）
                    await viewModel.refreshAllPriceWatches()
                    // v87：開 App 時即刻檢查優惠券到期提醒（去重後發通知）
                    await CouponReminderService.checkAndNotifyIfNeeded()
                    CouponReminderService.scheduleNextCheckIfNeeded()
                }
        }
    }
}

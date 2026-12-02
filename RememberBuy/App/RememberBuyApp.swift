import SwiftUI
import FirebaseCore
import FirebaseAppCheck
import GoogleSignIn
import BackgroundTasks

final class RememberBuyAppCheckFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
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
    }

    var body: some Scene {
        WindowGroup {
            MainShoppingView()
                .environment(viewModel)
                .environment(localization)
                .preferredColorScheme(.light)
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
                .task {
                    await viewModel.bootstrap()
                    BackupManager.scheduleWeeklyBackup()
                }
        }
    }
}

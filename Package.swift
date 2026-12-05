// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RememberBuy",
    defaultLocalization: "zh-Hant-HK",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "RememberBuy", targets: ["RememberBuy"])
    ],
    dependencies: [
        // Firebase iOS SDK (Auth, Firestore, AppCheck, FirebaseAI)
        .package(url: "https://github.com/firebase/firebase-ios-sdk.git", from: "11.13.0"),
        // Google Sign-In for iOS (CLIENT_ID from remember-buy GoogleService-Info.plist)
        .package(url: "https://github.com/google/GoogleSignIn-iOS.git", from: "8.0.0")
    ],
    targets: [
        .target(
            name: "RememberBuy",
            dependencies: [
                .product(name: "FirebaseAuth", package: "firebase-ios-sdk"),
                .product(name: "FirebaseFirestore", package: "firebase-ios-sdk"),
                .product(name: "FirebaseAppCheck", package: "firebase-ios-sdk"),
                .product(name: "FirebaseAI", package: "firebase-ios-sdk"),
                .product(name: "GoogleSignIn", package: "GoogleSignIn-iOS"),
                .product(name: "GoogleSignInSwift", package: "GoogleSignIn-iOS")
            ],
            // 程式碼實際喺 RememberBuy/，唔係 SwiftPM 預設嘅 Sources/RememberBuy
            // （主要建置仍然係 XcodeGen + GitHub Actions，呢度只係令 swift build 搵到源碼）
            path: "RememberBuy"
        )
    ]
)
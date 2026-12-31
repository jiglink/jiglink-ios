// swift-tools-version: 5.10
import PackageDescription

// macOS only so that `swift test` runs the engine's tests without a simulator; the SDK is for iOS.
let package = Package(
  name: "Jiglink",
  platforms: [.iOS(.v15), .macOS(.v12)],
  products: [.library(name: "Jiglink", targets: ["Jiglink"])],
  targets: [
    .target(
      name: "Jiglink",
      resources: [.copy("PrivacyInfo.xcprivacy")],
      swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
    ),
  ]
)

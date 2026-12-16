// swift-tools-version: 6.2
import PackageDescription

// The same settings as project.yml's, so a target builds alike through either.
let settings: [SwiftSetting] = [
  .treatAllWarnings(as: .error),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
  name: "open-receipt",
  platforms: [
    .iOS("27.0"),
    .macOS("27.0"),
  ],
  products: [
    .library(name: "ReceiptKit", targets: ["ReceiptKit"]),
    .library(name: "SplitKit", targets: ["SplitKit"]),
    .executable(name: "ReceiptLab", targets: ["ReceiptLab"]),
    .executable(name: "ScreenshotComposer", targets: ["ScreenshotComposer"]),
  ],
  targets: [
    .target(
      name: "ReceiptKit",
      path: "Sources/ReceiptKit",
      swiftSettings: settings
    ),
    .target(
      name: "SplitKit",
      dependencies: ["ReceiptKit"],
      path: "Sources/SplitKit",
      swiftSettings: settings
    ),
    .executableTarget(
      name: "ReceiptLab",
      dependencies: ["ReceiptKit"],
      path: "Tools/ReceiptLab",
      exclude: ["ReceiptLab.entitlements"],
      swiftSettings: settings
    ),
    .executableTarget(
      name: "ScreenshotComposer",
      path: "Tools/Screenshots/Composer",
      swiftSettings: settings + [.defaultIsolation(MainActor.self)]
    ),
    .testTarget(
      name: "ReceiptKitTests",
      dependencies: ["ReceiptKit"],
      path: "Tests/ReceiptKit",
      swiftSettings: settings
    ),
    .testTarget(
      name: "SplitKitTests",
      dependencies: ["SplitKit", "ReceiptKit"],
      path: "Tests/SplitKit",
      swiftSettings: settings
    ),
    .testTarget(
      name: "ReceiptLabTests",
      dependencies: ["ReceiptLab", "ReceiptKit"],
      path: "Tests/ReceiptLab",
      swiftSettings: settings
    ),
  ]
)

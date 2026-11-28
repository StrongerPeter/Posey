// swift-tools-version: 6.2
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "PoseyCore",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "PoseyCore", targets: ["PoseyCore"]),
        .library(name: "PoseyLearn", targets: ["PoseyLearn"]),
        .library(name: "PoseyScore", targets: ["PoseyScore"]),
        .library(name: "PoseyDesign", targets: ["PoseyDesign"]),
        .library(name: "PoseyCamera", targets: ["PoseyCamera"]),
        .library(name: "PoseyScreens", targets: ["PoseyScreens"]),
    ],
    targets: [
        .target(name: "PoseyCore", swiftSettings: v5),
        .target(name: "PoseyLearn", dependencies: ["PoseyCore"], swiftSettings: v5),
        .target(name: "PoseyScore", dependencies: ["PoseyCore"], swiftSettings: v5),
        .target(name: "PoseyDesign", swiftSettings: v5),
        .target(name: "PoseyCamera", dependencies: ["PoseyCore"], swiftSettings: v5),
        .target(name: "PoseyScreens", dependencies: ["PoseyCore", "PoseyDesign"], swiftSettings: v5),
        .testTarget(name: "PoseyScoreTests", dependencies: ["PoseyScore"], swiftSettings: v5),
        .testTarget(name: "PoseyLearnTests", dependencies: ["PoseyLearn"], swiftSettings: v5),
    ]
)

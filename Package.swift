// swift-tools-version: 6.4
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility")
]

let package = Package(
    name: "al",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "AlLex", targets: ["AlLex"]),
        .library(name: "AlParse", targets: ["AlParse"]),
        .library(name: "AlCheck", targets: ["AlCheck"]),
        .library(name: "AlVerify", targets: ["AlVerify"]),
        .library(name: "AlEmitC", targets: ["AlEmitC"]),
        .library(name: "AlEmitArm64", targets: ["AlEmitArm64"]),
        .library(name: "AlEmitX86_64", targets: ["AlEmitX86_64"]),
        .library(name: "AlEmitObject", targets: ["AlEmitObject"]),
        .library(name: "AlEmitWasm", targets: ["AlEmitWasm"]),
        .executable(name: "al", targets: ["al"])
    ],
    dependencies: [
        .package(path: "../family/AemiFormal")
    ],
    targets: [
        .target(
            name: "AlLex",
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlParse",
            dependencies: ["AlLex"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlCheck",
            dependencies: ["AlLex", "AlParse"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlVerify",
            dependencies: [
                "AlParse",
                "AlCheck",
                .product(name: "FormalSAT", package: "AemiFormal"),
                .product(name: "FormalSupport", package: "AemiFormal")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitC",
            dependencies: ["AlParse", "AlCheck"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitArm64",
            dependencies: ["AlParse", "AlCheck"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitX86_64",
            dependencies: ["AlParse", "AlCheck"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitObject",
            dependencies: ["AlEmitArm64", "AlEmitX86_64"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitWasm",
            dependencies: ["AlParse", "AlCheck"],
            swiftSettings: strictSettings
        ),
        .executableTarget(
            name: "al",
            dependencies: [
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlVerify",
                "AlEmitC",
                "AlEmitArm64",
                "AlEmitX86_64",
                "AlEmitObject",
                "AlEmitWasm"
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlCompilerTests",
            dependencies: [
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlVerify",
                "AlEmitC",
                "AlEmitArm64",
                "AlEmitX86_64",
                "AlEmitObject",
                "AlEmitWasm"
            ],
            swiftSettings: strictSettings
        )
    ]
)

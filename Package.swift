// swift-tools-version: 6.4
import Foundation
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility")
]

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let localFamilyFormal = packageRoot.appendingPathComponent("../family/AemiFormal").standardizedFileURL.path
let localFamilyLSP = packageRoot.appendingPathComponent("../family/AemiLSP").standardizedFileURL.path
let useLocalFamily =
    ProcessInfo.processInfo.environment["AL_USE_REMOTE_DEPS"] != "1"
    && FileManager.default.fileExists(atPath: localFamilyFormal)
    && FileManager.default.fileExists(atPath: localFamilyLSP)

let packageDependencies: [Package.Dependency] =
    if useLocalFamily {
        [
            .package(path: "../family/AemiFormal"),
            .package(path: "../family/AemiLSP")
        ]
    } else {
        [
            .package(url: "https://github.com/g-cqd/AemiFormal.git", branch: "main"),
            .package(url: "https://github.com/g-cqd/AemiLSP.git", branch: "main")
        ]
    }

let package = Package(
    name: "al",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "AlLex", targets: ["AlLex"]),
        .library(name: "AlParse", targets: ["AlParse"]),
        .library(name: "AlCheck", targets: ["AlCheck"]),
        .library(name: "AlLint", targets: ["AlLint"]),
        .library(name: "AlVerify", targets: ["AlVerify"]),
        .library(name: "AlEmitC", targets: ["AlEmitC"]),
        .library(name: "AlEmitArm64", targets: ["AlEmitArm64"]),
        .library(name: "AlEmitX86_64", targets: ["AlEmitX86_64"]),
        .library(name: "AlEmitLLVM", targets: ["AlEmitLLVM"]),
        .library(name: "AlEmitMetal", targets: ["AlEmitMetal"]),
        .library(name: "AlEmitObject", targets: ["AlEmitObject"]),
        .library(name: "AlEmitWasm", targets: ["AlEmitWasm"]),
        .library(name: "AlLink", targets: ["AlLink"]),
        .library(name: "AlBindgenSwift", targets: ["AlBindgenSwift"]),
        .library(name: "AlMutate", targets: ["AlMutate"]),
        .library(name: "AlPackage", targets: ["AlPackage"]),
        .library(name: "AlDoc", targets: ["AlDoc"]),
        .library(name: "AlLSP", targets: ["AlLSP"]),
        .executable(name: "al", targets: ["al"])
    ],
    dependencies: packageDependencies,
    targets: [
        .target(
            name: "CAlBootstrap",
            publicHeadersPath: "include"
        ),
        .target(
            name: "AlLex",
            dependencies: ["CAlBootstrap"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlParse",
            dependencies: ["AlLex"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlCheck",
            dependencies: [
                "AlLex",
                "AlParse",
                "CAlBootstrap",
                .product(name: "FormalSupport", package: "AemiFormal"),
                .product(name: "TLC", package: "AemiFormal")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlLint",
            dependencies: ["AlLex", "AlParse", "CAlBootstrap"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlVerify",
            dependencies: [
                "AlParse",
                "AlCheck",
                .product(name: "FormalSAT", package: "AemiFormal"),
                .product(name: "FormalSupport", package: "AemiFormal"),
                .product(name: "Symbolic", package: "AemiFormal"),
                .product(name: "TLACore", package: "AemiFormal")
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
            name: "AlEmitLLVM",
            dependencies: ["AlParse", "AlCheck"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitMetal",
            dependencies: ["AlParse", "AlCheck"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitObject",
            dependencies: ["AlEmitArm64", "AlEmitX86_64", "CAlBootstrap"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitWasm",
            dependencies: ["AlParse", "AlCheck", "CAlBootstrap"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlLink",
            dependencies: ["AlCheck", "AlEmitArm64", "AlEmitLLVM", "AlEmitObject", "AlParse"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlBindgenSwift",
            dependencies: ["AlParse", "AlCheck", "AlVerify", "AlEmitC", "AlEmitLLVM"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlMutate",
            dependencies: [
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlVerify",
                "AlEmitLLVM",
                "AlLink"
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlPackage",
            dependencies: [
                "AlParse",
                "AlCheck",
                "AlVerify",
                "AlEmitArm64",
                "AlEmitX86_64",
                "AlEmitLLVM",
                "AlEmitMetal",
                "AlEmitObject",
                "AlEmitWasm",
                "AlLink",
                .product(name: "FormalSAT", package: "AemiFormal"),
                .product(name: "FormalSupport", package: "AemiFormal")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlDoc",
            dependencies: ["AlLex", "AlParse", "AlCheck", "AlVerify"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlLSP",
            dependencies: [
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlLint",
                "AlVerify",
                "AlDoc",
                .product(name: "AemiLSP", package: "AemiLSP")
            ],
            swiftSettings: strictSettings
        ),
        .executableTarget(
            name: "al",
            dependencies: [
                "CAlBootstrap",
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlLint",
                "AlVerify",
                "AlEmitC",
                "AlEmitArm64",
                "AlEmitX86_64",
                "AlEmitLLVM",
                "AlEmitMetal",
                "AlEmitObject",
                "AlEmitWasm",
                "AlLink",
                "AlBindgenSwift",
                "AlMutate",
                "AlPackage",
                "AlDoc",
                "AlLSP"
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlCompilerTests",
            dependencies: [
                "CAlBootstrap",
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlLint",
                "AlVerify",
                "AlEmitC",
                "AlEmitArm64",
                "AlEmitX86_64",
                "AlEmitLLVM",
                "AlEmitMetal",
                "AlEmitObject",
                "AlEmitWasm",
                "AlLink",
                "AlBindgenSwift",
                "AlMutate",
                "AlPackage",
                "AlDoc",
                "AlLSP",
                .product(name: "AemiLSP", package: "AemiLSP")
            ],
            swiftSettings: strictSettings
        )
    ]
)

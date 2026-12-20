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
let localFamilyContracts = packageRoot.appendingPathComponent("../family/Contracts").standardizedFileURL.path
let useLocalFamily =
    ProcessInfo.processInfo.environment["AL_USE_REMOTE_DEPS"] != "1"
    && FileManager.default.fileExists(atPath: localFamilyFormal)
    && FileManager.default.fileExists(atPath: localFamilyLSP)
    && FileManager.default.fileExists(atPath: localFamilyContracts)

let packageDependencies: [Package.Dependency] =
    (useLocalFamily
        ? [
            .package(path: "../family/AemiFormal"),
            .package(path: "../family/AemiLSP"),
            .package(path: "../family/Contracts")
        ]
        : [
            .package(url: "https://github.com/g-cqd/AemiFormal.git", from: "1.1.20"),
            .package(url: "https://github.com/g-cqd/AemiLSP.git", from: "0.1.3"),
            .package(url: "https://github.com/g-cqd/Contracts.git", from: "0.2.8")
        ])
    + [
        .package(url: "https://github.com/g-cqd/Aemi.git", from: "0.1.13"),
        .package(url: "https://github.com/g-cqd/AemiJSON.git", from: "0.2.10"),
        .package(url: "https://github.com/g-cqd/AemiHMMML.git", from: "0.1.4"),
        .package(url: "https://github.com/swiftlang/swift-subprocess.git", .upToNextMinor(from: "1.0.2")),
        .package(url: "https://github.com/apple/swift-system.git", from: "1.8.1")
    ]

let package = Package(
    name: "al",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "AlProcess", targets: ["AlProcess"]),
        .library(name: "AlLex", targets: ["AlLex"]),
        .library(name: "AlParse", targets: ["AlParse"]),
        .library(name: "AlCheck", targets: ["AlCheck"]),
        .library(name: "AlLint", targets: ["AlLint"]),
        .library(name: "AlVerify", targets: ["AlVerify"]),
        .library(name: "AlEmitC", targets: ["AlEmitC"]),
        .library(name: "AlEmitWasm", targets: ["AlEmitWasm"]),
        .library(name: "AlEmitLLVM", targets: ["AlEmitLLVM"]),
        .library(name: "AlIR", targets: ["AlIR"]),
        .library(name: "AlEmitMetal", targets: ["AlEmitMetal"]),
        .library(name: "AlLink", targets: ["AlLink"]),
        .library(name: "AlBindgenSwift", targets: ["AlBindgenSwift"]),
        .library(name: "AlMutate", targets: ["AlMutate"]),
        .library(name: "AlDiagnostics", targets: ["AlDiagnostics"]),
        .library(name: "AlPackage", targets: ["AlPackage"]),
        .library(name: "AlDoc", targets: ["AlDoc"]),
        .library(name: "AlLSP", targets: ["AlLSP"]),
        .library(name: "AlAuditKernel", targets: ["AlAuditKernel"]),
        .library(name: "AlHarness", targets: ["AlHarness"]),
        .executable(name: "al", targets: ["al"]),
        .executable(name: "al-audit", targets: ["al-audit"]),
        .executable(name: "al-harness", targets: ["al-harness"])
    ],
    dependencies: packageDependencies,
    targets: [
        .target(
            name: "AlProcess",
            dependencies: [
                .product(name: "Contracts", package: "Contracts"),
                .product(name: "AemiProcess", package: "Aemi"),
                .product(name: "Subprocess", package: "swift-subprocess"),
                .product(name: "SystemPackage", package: "swift-system")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "CAlBootstrap",
            publicHeadersPath: "include"
        ),
        .target(
            name: "AlLex",
            dependencies: [
                "CAlBootstrap",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlParse",
            dependencies: [
                "AlLex",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlCheck",
            dependencies: [
                "AlLex",
                "AlParse",
                "CAlBootstrap",
                .product(name: "Contracts", package: "Contracts"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "FormalSupport", package: "AemiFormal"),
                .product(name: "TLC", package: "AemiFormal")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlLint",
            dependencies: [
                "AlLex",
                "AlParse",
                "CAlBootstrap",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlVerify",
            dependencies: [
                "AlParse",
                "AlCheck",
                "AlProcess",
                .product(name: "Contracts", package: "Contracts"),
                .product(name: "AemiDigest", package: "Aemi"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "FormalSAT", package: "AemiFormal"),
                .product(name: "FormalSupport", package: "AemiFormal"),
                .product(name: "Symbolic", package: "AemiFormal"),
                .product(name: "TLACore", package: "AemiFormal")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitC",
            dependencies: [
                "AlParse",
                "AlCheck",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitWasm",
            dependencies: [
                "AlParse",
                "AlCheck"
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlIR",
            dependencies: [
                "AlParse",
                "AlCheck",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitLLVM",
            dependencies: [
                "AlParse",
                "AlCheck",
                "AlIR",
                "AlProcess",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlEmitMetal",
            dependencies: [
                "AlParse",
                "AlCheck",
                "AlIR",
                "AlProcess",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlLink",
            dependencies: [
                "AlCheck",
                "AlEmitLLVM",
                "AlParse",
                "AlProcess",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlBindgenSwift",
            dependencies: [
                "AlParse",
                "AlCheck",
                "AlVerify",
                "AlEmitC",
                "AlEmitWasm",
                "AlEmitLLVM",
                "AlProcess",
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlDiagnostics",
            dependencies: [
                "AlCheck",
                "AlParse",
                "AlProcess",
                "CAlBootstrap",
                .product(name: "Contracts", package: "Contracts"),
                .product(name: "AemiJSON", package: "AemiJSON")
            ],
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
                "AlLink",
                "AlProcess",
                .product(name: "Contracts", package: "Contracts"),
                .product(name: "AemiJSON", package: "AemiJSON")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlPackage",
            dependencies: [
                "AlParse",
                "AlCheck",
                "AlVerify",
                "AlEmitLLVM",
                "AlIR",
                "AlEmitMetal",
                "AlLink",
                .product(name: "Contracts", package: "Contracts"),
                .product(name: "AemiDigest", package: "Aemi"),
                .product(name: "AemiFileSystem", package: "Aemi"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "AemiTOML", package: "AemiHMMML"),
                .product(name: "FormalSAT", package: "AemiFormal"),
                .product(name: "FormalSupport", package: "AemiFormal")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlDoc",
            dependencies: [
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlVerify",
                .product(name: "Contracts", package: "Contracts"),
                .product(name: "AemiJSON", package: "AemiJSON")
            ],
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
                .product(name: "Contracts", package: "Contracts"),
                .product(name: "AemiLSP", package: "AemiLSP")
            ],
            swiftSettings: strictSettings
        ),
        .executableTarget(
            name: "al",
            dependencies: [
                "CAlBootstrap",
                "AlProcess",
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlLint",
                "AlVerify",
                "AlEmitC",
                "AlEmitWasm",
                "AlEmitLLVM",
                "AlIR",
                "AlEmitMetal",
                "AlLink",
                "AlBindgenSwift",
                "AlMutate",
                "AlDiagnostics",
                "AlPackage",
                "AlDoc",
                "AlLSP",
                .product(name: "AemiFileSystem", package: "Aemi"),
                .product(name: "AemiIO", package: "Aemi"),
                .product(name: "AemiJSON", package: "AemiJSON")
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlAuditKernel",
            dependencies: [
                .product(name: "FormalSAT", package: "AemiFormal"),
                .product(name: "FormalSupport", package: "AemiFormal"),
                .product(name: "AemiDigest", package: "Aemi"),
                .product(name: "AemiJSON", package: "AemiJSON")
            ],
            swiftSettings: strictSettings
        ),
        .executableTarget(
            name: "al-audit",
            dependencies: [
                "AlAuditKernel"
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlHarness",
            dependencies: [
                "AlAuditKernel",
                "AlProcess",
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlLint",
                "AlVerify",
                "AlEmitC",
                "AlEmitWasm",
                "AlEmitLLVM",
                "AlLink",
                "AlPackage",
                .product(name: "AemiDigest", package: "Aemi"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "AemiTOML", package: "AemiHMMML"),
                .product(name: "FormalSAT", package: "AemiFormal"),
                .product(name: "FormalSupport", package: "AemiFormal")
            ],
            swiftSettings: strictSettings
        ),
        .executableTarget(
            name: "al-harness",
            dependencies: [
                "AlHarness"
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlCompilerTests",
            dependencies: [
                "AlAuditKernel",
                "AlHarness",
                "CAlBootstrap",
                "AlProcess",
                "AlLex",
                "AlParse",
                "AlCheck",
                "AlLint",
                "AlVerify",
                "AlEmitC",
                "AlEmitWasm",
                "AlEmitLLVM",
                "AlIR",
                "AlEmitMetal",
                "AlLink",
                "AlBindgenSwift",
                "AlMutate",
                "AlDiagnostics",
                "AlPackage",
                "AlDoc",
                "AlLSP",
                .product(name: "AemiLSP", package: "AemiLSP")
            ],
            exclude: ["ABISnapshots"],
            swiftSettings: strictSettings
        )
    ]
)

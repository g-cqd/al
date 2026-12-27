// swift-tools-version: 6.4
import Foundation
import PackageDescription

func esperluetteDependency() -> Package.Dependency {
    if let local = Context.environment["ESPERLUETTE_LOCAL_PATH"], !local.isEmpty {
        return .package(name: "Esperluette", path: local)
    }
    return .package(url: "https://github.com/g-cqd/Esperluette.git", from: "0.11.5")
}

func extraDependencies() -> [Package.Dependency] {
    if let localAemi = Context.environment["AEMI_LOCAL_PATH"], !localAemi.isEmpty {
        return [.package(name: "Aemi", path: localAemi)]
    }
    return []
}

let package = Package(
    name: "AlDocsSite",
    platforms: [.macOS("15.6")],
    dependencies: [
        esperluetteDependency()
    ] + extraDependencies(),
    targets: [
        .executableTarget(
            name: "Site",
            dependencies: [
                .product(name: "Esperluette", package: "Esperluette"),
                .product(name: "Ampersand", package: "Esperluette")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("InternalImportsByDefault"),
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        )
    ]
)

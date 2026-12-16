// swift-tools-version: 6.4
import Foundation
import PackageDescription

func esperluetteDependency() -> Package.Dependency {
    if let local = Context.environment["ESPERLUETTE_LOCAL_PATH"], !local.isEmpty {
        return .package(name: "Esperluette", path: local)
    }
    return .package(url: "https://github.com/g-cqd/Esperluette.git", from: "0.11.3")
}

let package = Package(
    name: "AlDocsSite",
    platforms: [.macOS("15.6")],
    dependencies: [
        esperluetteDependency()
    ],
    targets: [
        .executableTarget(
            name: "Site",
            dependencies: [
                .product(name: "Esperluette", package: "Esperluette")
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

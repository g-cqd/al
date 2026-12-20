// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "hpackdiff",
    platforms: [.macOS("15.6")],
    dependencies: [.package(path: "../../../family/AemiHTTP")],
    targets: [
        .executableTarget(
            name: "hpackdiff",
            dependencies: [
                .product(name: "HTTPCore", package: "AemiHTTP"), .product(name: "HPACK", package: "AemiHTTP")
            ]
        )
    ]
)

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "h1diff",
    platforms: [.macOS("15.6")],
    dependencies: [.package(path: "../../../family/AemiHTTP")],
    targets: [
        .executableTarget(
            name: "chunkdiff",
            dependencies: [
                .product(name: "HTTPCore", package: "AemiHTTP"), .product(name: "HTTP1", package: "AemiHTTP")
            ]
        ),
        .executableTarget(
            name: "h1diff",
            dependencies: [
                .product(name: "HTTPCore", package: "AemiHTTP"), .product(name: "HTTP1", package: "AemiHTTP")
            ]
        )
    ]
)

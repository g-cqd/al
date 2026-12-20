// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "jsonverdict",
    platforms: [.macOS("15.6")],
    dependencies: [.package(path: "../../../family/AemiJSON")],
    targets: [
        .executableTarget(
            name: "jsonquery",
            dependencies: [
                .product(name: "AemiJSON", package: "AemiJSON"), .product(name: "AemiJSONCore", package: "AemiJSON")
            ]
        ), .executableTarget(name: "jsondump", dependencies: [.product(name: "AemiJSON", package: "AemiJSON")]),
        .executableTarget(name: "jsonverdict", dependencies: [.product(name: "AemiJSON", package: "AemiJSON")])
    ]
)

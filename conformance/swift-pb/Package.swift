// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "pbdump",
    platforms: [.macOS("15.6")],
    dependencies: [.package(path: "../../../family/AemiProtobuf")],
    targets: [
        .executableTarget(name: "pbdump", dependencies: [.product(name: "AemiProtobufCore", package: "AemiProtobuf")])
    ]
)

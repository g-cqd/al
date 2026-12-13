internal import Foundation

/// Generates a deterministic CycloneDX 1.5 JSON Software Bill of Materials (SBOM)
/// from an `al.toml` package or workspace graph, recording declared safety policy,
/// allowed capabilities, source digests, and dependency edges for institutional compliance.
public enum SbomGenerator {
    public struct CycloneDXComponent: Sendable, Equatable, Codable {
        public let type: String
        public let name: String
        public let bomRef: String
        public let properties: [CycloneDXProperty]

        private enum CodingKeys: String, CodingKey {
            case type
            case name
            case bomRef = "bom-ref"
            case properties
        }
    }

    public struct CycloneDXProperty: Sendable, Equatable, Codable {
        public let name: String
        public let value: String
    }

    public struct CycloneDXDependency: Sendable, Equatable, Codable {
        public let ref: String
        public let dependsOn: [String]
    }

    public struct CycloneDXBom: Sendable, Equatable, Codable {
        public let bomFormat: String
        public let specVersion: String
        public let serialNumber: String
        public let components: [CycloneDXComponent]
        public let dependencies: [CycloneDXDependency]
    }

    public static func generateJSON(packageDir: String) throws(PackageError) -> String {
        let nodes = try DependencyGraph.resolve(packageDir: packageDir)
        var components: [CycloneDXComponent] = []
        var deps: [CycloneDXDependency] = []

        for node in nodes {
            let ref = "pkg:al/\(node.name)"
            let caps = Set(node.auditSpecs.flatMap(\.allowedEffects)).sorted().joined(separator: ",")
            let entryPath = node.directory.appendingPathComponent("src/lib.al").path
            let entrySrc = (try? String(contentsOfFile: entryPath, encoding: .utf8)) ?? ""
            let digest = fnv1aHex(entrySrc)

            components.append(
                CycloneDXComponent(
                    type: "library",
                    name: node.name,
                    bomRef: ref,
                    properties: [
                        CycloneDXProperty(name: "al:policy", value: "\(node.manifest.policy)"),
                        CycloneDXProperty(name: "al:capabilities", value: caps.isEmpty ? "total" : caps),
                        CycloneDXProperty(name: "al:fnv1a64", value: digest)
                    ]
                )
            )
            deps.append(
                CycloneDXDependency(
                    ref: ref,
                    dependsOn: node.directDependencyNames.sorted().map { "pkg:al/\($0)" }
                )
            )
        }

        let rootName = nodes.last?.name ?? "root"
        let bom = CycloneDXBom(
            bomFormat: "CycloneDX",
            specVersion: "1.5",
            serialNumber: "urn:al-sbom:\(rootName):\(fnv1aHex(nodes.map(\.name).joined(separator: "|")))",
            components: components,
            dependencies: deps
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            return String(decoding: try encoder.encode(bom), as: UTF8.self)
        } catch {
            throw PackageError("failed to encode CycloneDX SBOM: \(error)")
        }
    }

    private static func fnv1aHex(_ text: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }
}

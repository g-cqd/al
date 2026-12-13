internal import AlCheck
public import AlParse
internal import AlVerify
internal import Foundation

extension DependencyGraph {
    /// Scaffolds a fresh `al` package (`al.toml` + `src/lib.al`) for `al pkg init`.
    public static func initPackage(at dirPath: String, name: String? = nil, policy: SafetyPolicy = .proven)
        throws(PackageError)
    {
        let rootURL = URL(fileURLWithPath: dirPath)
        let pkgName = name ?? rootURL.lastPathComponent
        let srcDir = rootURL.appendingPathComponent("src")
        do {
            try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
            let toml = """
                [package]
                name = "\(pkgName)"
                policy = "\(policy)"

                [dependencies]
                """
            let typeName = pkgName.prefix(1).uppercased() + pkgName.dropFirst()
            let lib = """
                \(policy) mod \(pkgName)

                pub struct \(typeName) {
                    pub fun add(_ a: u32, _ b: u32) -> u32
                    spec {
                        requires a <= 1_000_000 && b <= 1_000_000
                        ensures  result == a + b
                    } {
                        a + b
                    }
                }

                test "\(pkgName) smoke test" {
                    \(typeName).add(2, 3) == 5
                }
                """
            try toml.write(to: rootURL.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
            try lib.write(to: srcDir.appendingPathComponent("lib.al"), atomically: true, encoding: .utf8)
        } catch {
            throw PackageError("failed initializing package at '\(dirPath)': \(error)")
        }
    }

    static func verifyLockfile(lockURL: URL, nodes: [ResolvedPackageNode]) -> [String] {
        guard let text = try? String(contentsOf: lockURL, encoding: .utf8) else {
            return ["cannot read lockfile '\(lockURL.path)'"]
        }
        var target = "macho"
        var lockedHashes: [String: String] = [:]
        var curName = ""
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("target = ") {
                target = line.replacingOccurrences(of: "target = ", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            } else if line.hasPrefix("name = ") {
                curName = line.replacingOccurrences(of: "name = ", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            } else if line.hasPrefix("content_hash = "), !curName.isEmpty {
                lockedHashes[curName] = line.replacingOccurrences(of: "content_hash = ", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        var violations: [String] = []
        var computedIfaceByName: [String: String] = [:]
        let allSrcRoots = nodes.map { $0.directory.appendingPathComponent("src").path }
        for node in nodes {
            let srcURL = node.directory.appendingPathComponent("src/lib.al")
            guard let source = try? String(contentsOf: srcURL, encoding: .utf8) else { continue }
            let depHashes = node.directDependencyNames.compactMap { dep in
                computedIfaceByName[dep].map { "\(dep)=\($0)" }
            }
            let hash = BuildCache.contentKey(
                source: source,
                target: target,
                policy: "\(node.manifest.policy)",
                dependencyHashes: depHashes,
                extraSources: PackageBuilder.collectPackageInputs(in: node.directory),
                schemaVersion: "al-build-v2|\(ProofCache.schemaVersion)"
            )
            if let parsed = try? Parser.parse(source) {
                let (resolved, _) = ModuleLoader.resolveWithDiagnostics(
                    parsed,
                    filePath: srcURL.path,
                    searchRoots: allSrcRoots
                )
                let checked = Checker.check(resolved)
                let ver = Verifier.verify(checked)
                computedIfaceByName[node.name] = AlModInterface.build(checked: checked, verification: ver).interfaceHash
            } else {
                computedIfaceByName[node.name] = hash
            }
            if let expected = lockedHashes[node.name], expected != hash {
                violations.append(
                    "lockfile drift for '\(node.name)': al.lock has \(expected.prefix(12)), computed \(hash.prefix(12))"
                )
            }
        }
        return violations
    }
}

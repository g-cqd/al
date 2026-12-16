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
        guard PackageManifest.isValidIdentifier(pkgName) else {
            throw PackageError(
                "invalid package name '\(pkgName)': must be a valid identifier (alphanumeric/underscore, starting with a letter or underscore)"
            )
        }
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
                    pub static fun add(_ a: u32, _ b: u32) -> u32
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
        var resolvedNames: Set<String> = []
        let allSrcRoots = nodes.map { $0.directory.appendingPathComponent("src").path }
        for node in nodes {
            resolvedNames.insert(node.name)
            let srcURL = node.directory.appendingPathComponent("src/lib.al")
            guard let source = try? String(contentsOf: srcURL, encoding: .utf8) else {
                violations.append("lockfile check failed: cannot read '\(srcURL.path)' for package '\(node.name)'")
                continue
            }
            let depHashes = node.directDependencyNames.compactMap { dep in
                computedIfaceByName[dep].map { "\(dep)=\($0)" }
            }
            let buildTarget = PackageBuilder.resolvePackageTarget(for: target, manifest: node.manifest)
            let hash = PackageBuilder.packageContentKey(
                dir: node.directory,
                source: source,
                target: "\(target)|\(buildTarget.cacheKey)",
                policy: node.manifest.policy,
                auditSpecs: node.auditSpecs,
                depHashes: depHashes
            )
            if let parsed = try? Parser.parse(source) {
                let (resolved, _) = ModuleLoader.resolveWithDiagnostics(
                    parsed,
                    filePath: srcURL.path,
                    searchRoots: allSrcRoots
                )
                let checked = Checker.check(resolved, target: buildTarget)
                let ver = Verifier.verify(checked)
                computedIfaceByName[node.name] = AlModInterface.build(checked: checked, verification: ver).interfaceHash
            } else {
                computedIfaceByName[node.name] = hash
            }
            guard let expected = lockedHashes[node.name], !expected.isEmpty else {
                violations.append("lockfile missing entry for resolved package '\(node.name)'")
                continue
            }
            if expected != hash {
                violations.append(
                    "lockfile drift for '\(node.name)': al.lock has \(expected.prefix(12)), computed \(hash.prefix(12))"
                )
            }
        }
        // Require an exact bijection: stale/extra entries in `al.lock` that are no longer in the dependency graph fail check.
        for lockedName in lockedHashes.keys.sorted() where !resolvedNames.contains(lockedName) {
            violations.append("lockfile contains extra/stale package entry '\(lockedName)' not in dependency graph")
        }
        return violations
    }
}

extension PackageBuilder {
    static func containedArtifactURL(
        name: String,
        ext: String,
        in outDir: URL
    ) throws(PackageError) -> URL {
        guard PackageManifest.isValidIdentifier(name) else {
            throw PackageError("refusing to emit artifact for invalid package name '\(name)'")
        }
        let base = outDir.resolvingSymlinksInPath().standardizedFileURL
        let rawCandidate = base.appendingPathComponent("\(name).\(ext)")
        if let attrs = try? FileManager.default.attributesOfItem(atPath: rawCandidate.path),
            (attrs[.type] as? FileAttributeType) == .typeSymbolicLink
        {
            throw PackageError("refusing to overwrite symlinked artifact path '\(rawCandidate.path)'")
        }
        let candidate = rawCandidate.resolvingSymlinksInPath().standardizedFileURL
        let prefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        guard candidate.path.hasPrefix(prefix) else {
            throw PackageError("artifact path '\(candidate.path)' escapes output directory '\(base.path)'")
        }
        return candidate
    }

    static func packageContentKey(
        dir: URL,
        source: String,
        target: String,
        policy: SafetyPolicy,
        auditSpecs: [DependencySpec],
        depHashes: [String]
    ) -> String {
        let auditSig =
            auditSpecs
            .map { "\($0.name):\($0.minPolicy):\($0.allowedEffects.sorted().joined(separator: ","))" }
            .sorted()
            .joined(separator: ";")
        return BuildCache.contentKey(
            source: source,
            target: target,
            policy: "\(policy)|audit:\(auditSig)",
            dependencyHashes: depHashes,
            extraSources: collectPackageInputs(in: dir),
            schemaVersion: "al-build-v3|\(ProofCache.schemaVersion)"
        )
    }
}

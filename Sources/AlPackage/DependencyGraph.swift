internal import AlCheck
public import AlParse
public import Foundation

/// Resolved node in an `al` package dependency graph (in reverse topological build order).
public struct ResolvedPackageNode: Sendable, Equatable {
    public let name: String
    public let directory: URL
    public let manifest: PackageManifest
    public let auditSpecs: [DependencySpec]
    public let directDependencyNames: [String]
}

/// Result of running the built-in dependency checker (`al pkg check`).
public struct DependencyCheckReport: Sendable, Equatable {
    public let rootPackage: String
    public let topologicalOrder: [ResolvedPackageNode]
    public let violations: [String]

    public var isClean: Bool { violations.isEmpty }

    /// Emits a deterministic SARIF report (aligned with `AnalyzerKit`'s SARIF format).
    public func toSARIFJSON() -> String {
        let escapedResults =
            violations.map { msg -> String in
                let safe =
                    msg
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                    .replacingOccurrences(of: "\n", with: "\\n")
                return """
                        {"ruleId":"al.dep.check","level":"error","message":{"text":"\(safe)"}}
                    """
            }
            .joined(separator: ",\n")
        return """
            {
              "version": "2.1.0",
              "runs": [{
                "tool": { "driver": { "name": "al-pkg-check", "informationUri": "https://g-cqd.github.io/al/" } },
                "results": [
            \(escapedResults)
                ]
              }]
            }
            """
    }
}

/// Transitive package dependency resolver built on `AemiFormal`'s iterative `TLC.TarjanSCC`,
/// `arcleak`-style deterministic shortest-cycle BFS, `FormalSAT.CDCLSolver` capability/policy
/// solving with minimal conflict explanations, lockfile integrity verification, and scaffolding.
public enum DependencyGraph {
    /// Resolves the full transitive package graph rooted at `packageDir` in reverse topological order
    /// (dependencies before dependents), rejecting every cyclic SCC with canonical shortest-cycle traces.
    public static func resolve(packageDir: String) throws(PackageError) -> [ResolvedPackageNode] {
        let rootURL = URL(fileURLWithPath: packageDir).standardizedFileURL
        var manifests: [String: PackageManifest] = [:]
        var urls: [String: URL] = [:]
        var nameByPath: [String: String] = [:]
        var pathByName: [String: String] = [:]
        var edgesByName: [String: [String]] = [:]
        var auditSpecsByPath: [String: [DependencySpec]] = [:]

        // 1. Iteratively discover all reachable manifests (zero recursion).
        var queue: [(url: URL, spec: DependencySpec?)] = [(rootURL, nil)]
        var head = 0
        var discovered: Set<String> = []

        while head < queue.count {
            let item = queue[head]
            head += 1
            let stdURL = item.url.standardizedFileURL
            let pathKey = stdURL.path
            if let spec = item.spec {
                auditSpecsByPath[pathKey, default: []].append(spec)
            }
            if !discovered.insert(pathKey).inserted { continue }

            let manifest = try loadManifest(in: stdURL)
            manifests[pathKey] = manifest
            urls[pathKey] = stdURL
            nameByPath[pathKey] = manifest.name
            pathByName[manifest.name] = pathKey

            for dep in manifest.dependencies {
                let depURL = stdURL.appendingPathComponent(dep.path).standardizedFileURL
                let effectiveSpec = tightenSpec(child: dep, parentSpecs: auditSpecsByPath[pathKey] ?? [])
                queue.append((depURL, effectiveSpec))
            }
            for memberRel in manifest.workspaceMembers {
                let memberURL = stdURL.appendingPathComponent(memberRel).standardizedFileURL
                if memberURL.path != pathKey {
                    queue.append((memberURL, nil))
                }
            }
        }

        // 2. Build canonical name-keyed adjacency lists.
        for (pathKey, manifest) in manifests {
            guard let dir = urls[pathKey] else { continue }
            var deps: [String] = []
            for dep in manifest.dependencies {
                let depPath = dir.appendingPathComponent(dep.path).standardizedFileURL.path
                if let depName = nameByPath[depPath] {
                    deps.append(depName)
                }
            }
            edgesByName[manifest.name] = deps
        }

        // 3. Run iterative TarjanSCC + canonical shortest-cycle BFS.
        let analysis = DirectedGraphAnalyzer.analyze(nodes: Array(pathByName.keys), edges: edgesByName)
        if !analysis.isAcyclic {
            let traces = analysis.shortestCycles.map { $0.joined(separator: " -> ") }.joined(separator: "; ")
            throw PackageError("package dependency cycle detected: \(traces)")
        }

        // Ensure root package appears last in topological order (even when workspace members exist).
        let rootName = nameByPath[rootURL.path] ?? ""
        var orderedNames = analysis.topologicalOrder.filter { $0 != rootName }
        if !rootName.isEmpty { orderedNames.append(rootName) }

        return orderedNames.compactMap { name in
            guard let pathKey = pathByName[name],
                let manifest = manifests[pathKey],
                let dir = urls[pathKey]
            else { return nil }
            return ResolvedPackageNode(
                name: manifest.name,
                directory: dir,
                manifest: manifest,
                auditSpecs: auditSpecsByPath[pathKey] ?? [],
                directDependencyNames: edgesByName[manifest.name] ?? []
            )
        }
    }

    /// Runs the built-in dependency checker: iterative `TarjanSCC` cycle detection, `FormalSAT.CDCLSolver`
    /// capability & policy solving, cross-file `use` import cycle/unresolved checks, and lockfile verification.
    public static func check(packageDir: String) throws(PackageError) -> DependencyCheckReport {
        let nodes = try resolve(packageDir: packageDir)
        let rootName = nodes.last?.name ?? ""
        var violations: [String] = []
        let allSrcRoots = nodes.map { $0.directory.appendingPathComponent("src").path }
        var parsedByName: [String: ModuleFile] = [:]

        for node in nodes {
            let srcURL = node.directory.appendingPathComponent("src/lib.al")
            guard let source = try? String(contentsOf: srcURL, encoding: .utf8) else {
                violations.append("package '\(node.name)' missing 'src/lib.al'")
                continue
            }
            let parsed: ModuleFile
            do {
                parsed = try Parser.parse(source)
            } catch {
                violations.append("parse error in '\(node.name)': \(error.message)")
                continue
            }
            parsedByName[node.name] = parsed
            let (_, importDiags) = ModuleLoader.resolveWithDiagnostics(
                parsed,
                filePath: srcURL.path,
                searchRoots: allSrcRoots
            )
            for diag in importDiags {
                violations.append("[\(node.name)] \(diag.message)")
            }
        }

        let satOutcome = CapabilitySATSolver.verify(nodes: nodes, parsedModules: parsedByName)
        if !satOutcome.isSatisfiable {
            violations.append(contentsOf: satOutcome.minimalConflicts)
        }

        let lockURL = URL(fileURLWithPath: packageDir).appendingPathComponent("al.lock")
        if FileManager.default.fileExists(atPath: lockURL.path) {
            violations.append(contentsOf: verifyLockfile(lockURL: lockURL, nodes: nodes))
        }

        return DependencyCheckReport(
            rootPackage: rootName,
            topologicalOrder: nodes,
            violations: violations
        )
    }

    /// Renders an ASCII dependency tree for `al pkg tree <dir>`.
    public static func renderTree(packageDir: String) throws(PackageError) -> String {
        let nodes = try resolve(packageDir: packageDir)
        let byName = Dictionary(uniqueKeysWithValues: nodes.map { ($0.name, $0) })
        guard let root = nodes.last else { return "" }
        var lines: [String] = []

        func emit(_ node: ResolvedPackageNode, prefix: String, isLast: Bool, isRoot: Bool) {
            let connector = isRoot ? "" : (isLast ? "└── " : "├── ")
            let effectsSummary = node.auditSpecs
                .flatMap(\.allowedEffects)
                .sorted()
                .joined(separator: ",")
            let badge =
                effectsSummary.isEmpty
                ? "[\(node.manifest.policy)]"
                : "[\(node.manifest.policy), allow: \(effectsSummary)]"
            lines.append("\(prefix)\(connector)\(node.name) \(badge)")
            let childPrefix = isRoot ? "" : (prefix + (isLast ? "    " : "│   "))
            for (idx, depName) in node.directDependencyNames.enumerated() {
                if let child = byName[depName] {
                    emit(
                        child,
                        prefix: childPrefix,
                        isLast: idx == node.directDependencyNames.count - 1,
                        isRoot: false
                    )
                }
            }
        }

        emit(root, prefix: "", isLast: true, isRoot: true)
        return lines.joined(separator: "\n")
    }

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

    private static func tightenSpec(child: DependencySpec, parentSpecs: [DependencySpec]) -> DependencySpec {
        guard !parentSpecs.isEmpty else { return child }
        let maxMinPolicy = parentSpecs.map(\.minPolicy).reduce(child.minPolicy, max)
        var allowed = child.allowedEffects
        for parent in parentSpecs {
            allowed = allowed.intersection(parent.allowedEffects)
        }
        allowed.insert("total")
        return DependencySpec(name: child.name, path: child.path, minPolicy: maxMinPolicy, allowedEffects: allowed)
    }

    private static func verifyLockfile(lockURL: URL, nodes: [ResolvedPackageNode]) -> [String] {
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
        var computedByName: [String: String] = [:]
        for node in nodes {
            let srcURL = node.directory.appendingPathComponent("src/lib.al")
            guard let source = try? String(contentsOf: srcURL, encoding: .utf8) else { continue }
            let depHashes = node.directDependencyNames.compactMap { dep in
                computedByName[dep].map { "\(dep)=\($0)" }
            }
            let hash = BuildCache.contentKey(
                source: source,
                target: target,
                policy: "\(node.manifest.policy)",
                dependencyHashes: depHashes
            )
            computedByName[node.name] = hash
            if let expected = lockedHashes[node.name], expected != hash {
                violations.append(
                    "lockfile drift for '\(node.name)': al.lock has \(expected.prefix(12)), computed \(hash.prefix(12))"
                )
            }
        }
        return violations
    }

    private static func loadManifest(in dir: URL) throws(PackageError) -> PackageManifest {
        let path = dir.appendingPathComponent("al.toml")
        guard let text = try? String(contentsOf: path, encoding: .utf8) else {
            throw PackageError("cannot read '\(path.path)'")
        }
        return try PackageManifest.parse(text)
    }
}

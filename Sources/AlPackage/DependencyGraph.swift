internal import AlCheck
public import AlParse
public import Foundation

/// Resolved node in an `al` package dependency graph (in topological build order).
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
}

/// Transitive package dependency resolver, 3-color DFS cycle detector, capability & policy auditor,
/// lockfile integrity checker, and package scaffolding driver.
public enum DependencyGraph {
    /// Resolves the full transitive package graph rooted at `packageDir` in topological order
    /// (dependencies before dependents), rejecting cycles with exact cycle traces.
    public static func resolve(packageDir: String) throws(PackageError) -> [ResolvedPackageNode] {
        let rootURL = URL(fileURLWithPath: packageDir).standardizedFileURL
        var stack: [(name: String, path: String)] = []
        var completed: Set<String> = []
        var orderedPaths: [String] = []
        var manifests: [String: PackageManifest] = [:]
        var urls: [String: URL] = [:]
        var auditSpecsByPath: [String: [DependencySpec]] = [:]
        var directDepsByPath: [String: [String]] = [:]

        func visit(dir: URL, requestedSpec: DependencySpec?) throws(PackageError) {
            let stdURL = dir.standardizedFileURL
            let pathKey = stdURL.path
            let manifest = try loadManifest(in: stdURL)

            if let cycleIdx = stack.firstIndex(where: { $0.path == pathKey }) {
                let trace = stack[cycleIdx...].map(\.name) + [manifest.name]
                throw PackageError("package dependency cycle detected: \(trace.joined(separator: " -> "))")
            }

            if let requestedSpec {
                auditSpecsByPath[pathKey, default: []].append(requestedSpec)
            }
            if completed.contains(pathKey) { return }

            stack.append((manifest.name, pathKey))
            var depNames: [String] = []
            for dep in manifest.dependencies {
                let depURL = stdURL.appendingPathComponent(dep.path).standardizedFileURL
                let effectiveSpec = tightenSpec(child: dep, parentSpecs: auditSpecsByPath[pathKey] ?? [])
                try visit(dir: depURL, requestedSpec: effectiveSpec)
                if let depManifest = manifests[depURL.path] {
                    depNames.append(depManifest.name)
                }
            }
            for memberRel in manifest.workspaceMembers {
                let memberURL = stdURL.appendingPathComponent(memberRel).standardizedFileURL
                if memberURL.path != pathKey {
                    try visit(dir: memberURL, requestedSpec: nil)
                }
            }
            stack.removeLast()

            manifests[pathKey] = manifest
            urls[pathKey] = stdURL
            directDepsByPath[pathKey] = depNames
            completed.insert(pathKey)
            orderedPaths.append(pathKey)
        }

        try visit(dir: rootURL, requestedSpec: nil)
        return orderedPaths.compactMap { key in
            guard let manifest = manifests[key], let dir = urls[key] else { return nil }
            return ResolvedPackageNode(
                name: manifest.name,
                directory: dir,
                manifest: manifest,
                auditSpecs: auditSpecsByPath[key] ?? [],
                directDependencyNames: directDepsByPath[key] ?? []
            )
        }
    }

    /// Runs the built-in dependency checker: transitive cycle detection, capability & policy audit,
    /// cross-file `use` import cycle/unresolved checks, and lockfile consistency checks.
    public static func check(packageDir: String) throws(PackageError) -> DependencyCheckReport {
        let nodes = try resolve(packageDir: packageDir)
        let rootName = nodes.last?.name ?? ""
        var violations: [String] = []
        let allSrcRoots = nodes.map { $0.directory.appendingPathComponent("src").path }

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
            for spec in node.auditSpecs {
                violations.append(contentsOf: CapabilityAudit.audit(module: parsed, against: spec))
            }
            let (_, importDiags) = ModuleLoader.resolveWithDiagnostics(
                parsed,
                filePath: srcURL.path,
                searchRoots: allSrcRoots
            )
            for diag in importDiags {
                violations.append("[\(node.name)] \(diag.message)")
            }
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
            let lib = """
                \(policy) mod \(pkgName)

                pub struct \(pkgName.prefix(1).uppercased() + pkgName.dropFirst()) {
                    pub fun add(_ a: u32, _ b: u32) -> u32
                    spec {
                        requires a <= 1_000_000 && b <= 1_000_000
                        ensures  result == a + b
                    } {
                        a + b
                    }
                }

                test "\(pkgName) smoke test" {
                    \(pkgName.prefix(1).uppercased() + pkgName.dropFirst()).add(2, 3) == 5
                }
                """
            try toml.write(to: rootURL.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
            try lib.write(to: srcDir.appendingPathComponent("lib.al"), atomically: true, encoding: .utf8)
        } catch {
            throw PackageError("failed initializing package at '\(dirPath)': \(error)")
        }
    }

    /// Ensures transitive dependencies cannot escalate capabilities or downgrade policy past parent constraints.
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

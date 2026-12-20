public import AlParse
internal import Foundation

/// Diagnostic produced while resolving `use` module dependencies.
public struct ModuleLoadDiagnostic: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case cycle([String])
        case unresolvedImport(module: String, importPath: String)
    }

    public let kind: Kind
    public let message: String

    public init(kind: Kind, message: String) {
        self.kind = kind
        self.message = message
    }
}

/// Resolves cross-file `use a.b.c` module imports using `AemiFormal`'s iterative `TLC.TarjanSCC`
/// + canonical BFS shortest-cycle witnesses, enforcing Swift-style `private` visibility isolation.
public enum ModuleLoader {
    /// An imported module paired with its provenance (`isTrustedStdlib` is `true` ONLY when loaded
    /// from the compiler's own `std/` directory — NEVER trusted based on the file's `mod` name!).
    public struct ImportedModule: Sendable, Equatable {
        public let module: ModuleFile
        public let isTrustedStdlib: Bool

        public init(module: ModuleFile, isTrustedStdlib: Bool) {
            self.module = module
            self.isTrustedStdlib = isTrustedStdlib
        }
    }

    /// Resolves all transitive `use` imports in reverse topological order and returns the merged module,
    /// the individual imported modules with verified stdlib provenance, and diagnostics.
    public static func resolveDetailed(
        _ module: ModuleFile,
        filePath: String? = nil,
        searchRoots: [String] = []
    ) -> (module: ModuleFile, importedModules: [ImportedModule], diagnostics: [ModuleLoadDiagnostic]) {
        let rootIsStdlib =
            module.name.count >= 2 && module.name[0] == "al" && module.name[1] == "std"
            && filePath.map { isPathInTrustedStdlib(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) } ?? false
        if module.imports.isEmpty {
            let tagged =
                rootIsStdlib == module.isTrustedStdlib
                ? module
                : ModuleFile(
                    policy: module.policy,
                    isSeam: module.isSeam,
                    name: module.name,
                    imports: module.imports,
                    declarations: module.declarations,
                    syntax: module.syntax,
                    localDeclStartIndex: module.localDeclStartIndex,
                    isTrustedStdlib: rootIsStdlib
                )
            return (tagged, [], [])
        }
        let roots = discoverSearchRoots(filePath: filePath, extra: searchRoots)
        let rootName = module.name.joined(separator: ".")

        // 1. Iteratively discover reachable module files & build canonical import adjacency graph.
        var parsedByName: [String: ModuleFile] = [rootName: module]
        var isStdlibByName: [String: Bool] = [:]
        var edges: [String: [String]] = [:]
        var diagnostics: [ModuleLoadDiagnostic] = []
        var worklist: [String] = [rootName]
        var workHead = 0

        while workHead < worklist.count {
            let curName = worklist[workHead]
            workHead += 1
            guard let curMod = parsedByName[curName] else { continue }
            var outgoing: [String] = []
            for imp in curMod.imports {
                let target = imp.qualifiedName
                outgoing.append(target)
                // Compiler intrinsic declaration modules (`al.std.intrinsics.*`) are always built into
                // the compiler (`AlCheck`/`AlEmitLLVM`) and exist on disk for `al doc` & `AlLSP`.
                // Importing them is a clean no-op so they never shadow built-in `Span`/`Simd*`/`ObjC` types.
                if imp.path.starts(with: ["al", "std", "intrinsics"]) { continue }
                if parsedByName[target] != nil { continue }
                guard let path = locateModuleFile(pathSegments: imp.path, roots: roots),
                    let src = try? String(contentsOfFile: path, encoding: .utf8),
                    let parsed = try? Parser.parse(src)
                else {
                    diagnostics.append(
                        ModuleLoadDiagnostic(
                            kind: .unresolvedImport(module: curName, importPath: target),
                            message: "unresolved module import '\(target)' in '\(curName)'"
                        )
                    )
                    continue
                }
                let canonicalPath = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
                let fromStdlibRoot =
                    imp.path.count >= 2 && imp.path[0] == "al" && imp.path[1] == "std"
                    && isPathInTrustedStdlib(canonicalPath)
                parsedByName[target] = parsed
                isStdlibByName[target] = fromStdlibRoot
                worklist.append(target)
            }
            edges[curName] = outgoing
        }

        // 2. Run iterative TarjanSCC + canonical shortest-cycle BFS across the entire import graph.
        let analysis = DirectedGraphAnalyzer.analyze(nodes: Array(parsedByName.keys), edges: edges)
        for cycle in analysis.shortestCycles {
            diagnostics.append(
                ModuleLoadDiagnostic(
                    kind: .cycle(cycle),
                    message: "module import cycle detected: \(cycle.joined(separator: " -> "))"
                )
            )
        }

        // 3. Merge imported non-test, non-private declarations in reverse topological order.
        let (merged, importedModules) = mergeResolvedModules(
            root: module,
            rootName: rootName,
            order: analysis.topologicalOrder,
            parsedByName: parsedByName,
            isStdlibByName: isStdlibByName,
            rootIsStdlib: rootIsStdlib
        )
        return (merged, importedModules, diagnostics)
    }

    private static func mergeResolvedModules(
        root: ModuleFile,
        rootName: String,
        order: [String],
        parsedByName: [String: ModuleFile],
        isStdlibByName: [String: Bool],
        rootIsStdlib: Bool
    ) -> (ModuleFile, [ImportedModule]) {
        var importedDecls: [Decl] = []
        var importedModules: [ImportedModule] = []
        var nativeKeys = Set(root.declarations.compactMap(nativeKey))
        for modName in order where modName != rootName {
            guard let parsed = parsedByName[modName] else { continue }
            importedModules.append(
                ImportedModule(module: parsed, isTrustedStdlib: isStdlibByName[modName] ?? false)
            )
            for decl in scopingPrivateDeclarations(parsed.declarations, moduleName: modName) {
                switch decl {
                    case .testDecl, .suiteDecl:
                        continue
                    default:
                        if let key = nativeKey(decl), !nativeKeys.insert(key).inserted { continue }
                        // The standard library is its own package: outside it, its non-`pub` fields are private.
                        let crossesPackage = (isStdlibByName[modName] ?? false) && !rootIsStdlib
                        importedDecls.append(crossesPackage ? hidingNonPublicFields(decl) : decl)
                }
            }
        }
        let merged = ModuleFile(
            policy: root.policy,
            isSeam: root.isSeam,
            name: root.name,
            imports: root.imports,
            declarations: importedDecls.isEmpty ? root.declarations : importedDecls + root.declarations,
            syntax: root.syntax,
            localDeclStartIndex: importedDecls.count,
            isTrustedStdlib: rootIsStdlib
        )
        return (merged, importedModules)
    }

    /// Resolves all transitive `use` imports in reverse topological order and reports every minimal
    /// cycle and unresolved import deterministically.
    public static func resolveWithDiagnostics(
        _ module: ModuleFile,
        filePath: String? = nil,
        searchRoots: [String] = []
    ) -> (module: ModuleFile, diagnostics: [ModuleLoadDiagnostic]) {
        let res = resolveDetailed(module, filePath: filePath, searchRoots: searchRoots)
        return (res.module, res.diagnostics)
    }

    /// The declaration with every non-`pub` field of a struct or actor made `private`.
    private static func hidingNonPublicFields(_ decl: Decl) -> Decl {
        let hide = { (fields: [FieldDecl]) in
            fields.map {
                $0.isPublic
                    ? $0
                    : FieldDecl(
                        visibility: .private,
                        isMutable: $0.isMutable,
                        name: $0.name,
                        type: $0.type,
                        defaultValue: $0.defaultValue
                    )
            }
        }
        switch decl {
            case .structDecl(let s): return .structDecl(s.withMembers(fields: hide(s.fields), methods: s.methods))
            case .actorDecl(let a): return .actorDecl(a.withMembers(fields: hide(a.fields), methods: a.methods))
            default: return decl
        }
    }

    /// `name(param types) -> return type` of a `native fun`; `nil` for anything else.
    private static func nativeKey(_ decl: Decl) -> String? {
        guard case .function(let fn) = decl, fn.isNative else { return nil }
        let params = fn.params.map { "\($0.type)" }.joined(separator: ",")
        return "\(fn.name)(\(params))->\(fn.returnType.map { "\($0)" } ?? "void")"
    }

    /// Returns the transitively resolved `(moduleName, filePath, source)` entries for every `use` import
    /// (used by `AlLSP` for cross-file go-to-definition and imported `///` doc comment extraction).
    public static func loadImportedSources(
        _ module: ModuleFile,
        filePath: String? = nil,
        searchRoots: [String] = []
    ) -> [(moduleName: String, filePath: String, source: String)] {
        guard !module.imports.isEmpty else { return [] }
        let roots = discoverSearchRoots(filePath: filePath, extra: searchRoots)
        var visited: Set<String> = [module.name.joined(separator: ".")]
        var results: [(moduleName: String, filePath: String, source: String)] = []
        var worklist: [ModuleFile] = [module]
        var head = 0
        while head < worklist.count {
            let cur = worklist[head]
            head += 1
            for imp in cur.imports {
                let key = imp.qualifiedName
                guard visited.insert(key).inserted else { continue }
                guard let path = locateModuleFile(pathSegments: imp.path, roots: roots),
                    let src = try? String(contentsOfFile: path, encoding: .utf8),
                    let parsed = try? Parser.parse(src)
                else { continue }
                results.append((key, path, src))
                worklist.append(parsed)
            }
        }
        return results
    }

    /// Convenience wrapper returning the merged `ModuleFile` when diagnostics are checked separately.
    public static func resolve(_ module: ModuleFile, filePath: String? = nil, searchRoots: [String] = []) -> ModuleFile
    {
        resolveWithDiagnostics(module, filePath: filePath, searchRoots: searchRoots).module
    }

    private static func discoverSearchRoots(filePath: String?, extra: [String]) -> [String] {
        var roots: [String] = extra
        let fm = FileManager.default
        if let filePath {
            var dir = URL(fileURLWithPath: filePath).deletingLastPathComponent()
            for _ in 0 ..< 6 {
                let stdCandidate = dir.appendingPathComponent("std").path
                if fm.fileExists(atPath: stdCandidate) {
                    roots.append(stdCandidate)
                    roots.append(dir.path)
                    break
                }
                let parent = dir.deletingLastPathComponent()
                if parent.path == dir.path { break }
                dir = parent
            }
            roots.append(URL(fileURLWithPath: filePath).deletingLastPathComponent().path)
        }
        let cwd = fm.currentDirectoryPath
        let cwdStd = (cwd as NSString).appendingPathComponent("std")
        if fm.fileExists(atPath: cwdStd) { roots.append(cwdStd) }
        roots.append(cwd)

        let homeStd = (NSHomeDirectory() as NSString).appendingPathComponent("Developer/al/std")
        if fm.fileExists(atPath: homeStd) { roots.append(homeStd) }
        return roots
    }

    /// Canonical compiler-owned `std/` roots (NEVER derived from untrusted dependency directories!).
    public static func trustedStdlibRoots() -> [String] {
        let fm = FileManager.default
        var roots: [String] = []
        let compilerRepoStdlib = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // AlCheck
            .deletingLastPathComponent()  // Sources
            .deletingLastPathComponent()  // repo root
            .appendingPathComponent("std")
            .resolvingSymlinksInPath()
            .path
        if fm.fileExists(atPath: compilerRepoStdlib) { roots.append(compilerRepoStdlib) }

        if let exeArg = ProcessInfo.processInfo.arguments.first {
            var dir = URL(fileURLWithPath: exeArg).resolvingSymlinksInPath().deletingLastPathComponent()
            for _ in 0 ..< 5 {
                let candidate = dir.appendingPathComponent("std").resolvingSymlinksInPath().path
                if fm.fileExists(atPath: candidate), !roots.contains(candidate) {
                    roots.append(candidate)
                    break
                }
                let parent = dir.deletingLastPathComponent()
                if parent.path == dir.path { break }
                dir = parent
            }
        }
        return roots
    }

    private static func isPathInTrustedStdlib(_ canonicalPath: String) -> Bool {
        for root in trustedStdlibRoots() {
            let prefix = root.hasSuffix("/") ? root : root + "/"
            if canonicalPath.hasPrefix(prefix) { return true }
        }
        return false
    }

    private static func locateModuleFile(pathSegments: [String], roots: [String]) -> String? {
        let fm = FileManager.default
        let isStdlib = pathSegments.count >= 3 && pathSegments[0] == "al" && pathSegments[1] == "std"
        var relCandidates: [String] = []
        if isStdlib {
            // Security (RT-11 C-1): `al.std.*` MUST resolve ONLY inside compiler-owned `trustedStdlibRoots()`
            // (never inside an untrusted dependency's `dep/std/` directory!).
            // Supports both leaf files (`std/time/date.al`) and semantic umbrella modules (`std/time/mod.al`).
            let joined = pathSegments.dropFirst(2).joined(separator: "/")
            for rel in ["\(joined).al", "\(joined)/mod.al"] {
                for root in trustedStdlibRoots() {
                    let candidate = (root as NSString).appendingPathComponent(rel)
                    if fm.fileExists(atPath: candidate) { return candidate }
                }
            }
            return nil
        }
        let joined = pathSegments.joined(separator: "/")
        relCandidates.append("\(joined).al")
        relCandidates.append("\(joined)/mod.al")
        if let last = pathSegments.last {
            relCandidates.append("\(last).al")
        }
        for root in roots {
            for rel in relCandidates {
                let full = (root as NSString).appendingPathComponent(rel)
                if fm.fileExists(atPath: full) { return full }
            }
            if let last = pathSegments.last {
                let rootURL = URL(fileURLWithPath: root)
                if rootURL.lastPathComponent == "src",
                    rootURL.deletingLastPathComponent().lastPathComponent == last
                {
                    let pkgLib = rootURL.appendingPathComponent("lib.al").path
                    if fm.fileExists(atPath: pkgLib) { return pkgLib }
                }
                let depLib = rootURL.appendingPathComponent("deps/\(last)/src/lib.al").path
                if fm.fileExists(atPath: depLib) { return depLib }
            }
        }
        return nil
    }
}

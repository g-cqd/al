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

/// Resolves cross-file `use a.b.c` module imports (including `al.std.*` stdlib modules)
/// with explicit 3-color DFS cycle detection and Swift-style `private` visibility isolation.
public enum ModuleLoader {
    /// Resolves all transitive `use` imports and reports cycle / unresolved import diagnostics.
    public static func resolveWithDiagnostics(
        _ module: ModuleFile,
        filePath: String? = nil,
        searchRoots: [String] = []
    ) -> (module: ModuleFile, diagnostics: [ModuleLoadDiagnostic]) {
        guard !module.imports.isEmpty else { return (module, []) }
        let roots = discoverSearchRoots(filePath: filePath, extra: searchRoots)
        let rootName = module.name.joined(separator: ".")
        var stack: [String] = [rootName]
        var completed: Set<String> = []
        var importedDecls: [Decl] = []
        var diagnostics: [ModuleLoadDiagnostic] = []

        func loadImports(of mod: ModuleFile) {
            let modName = mod.name.joined(separator: ".")
            for imp in mod.imports {
                let key = imp.qualifiedName
                if let cycleStart = stack.firstIndex(of: key) {
                    let cyclePath = Array(stack[cycleStart...]) + [key]
                    diagnostics.append(
                        ModuleLoadDiagnostic(
                            kind: .cycle(cyclePath),
                            message: "module import cycle detected: \(cyclePath.joined(separator: " -> "))"
                        )
                    )
                    continue
                }
                if completed.contains(key) { continue }
                guard let path = locateModuleFile(pathSegments: imp.path, roots: roots),
                    let src = try? String(contentsOfFile: path, encoding: .utf8),
                    let parsed = try? Parser.parse(src)
                else {
                    diagnostics.append(
                        ModuleLoadDiagnostic(
                            kind: .unresolvedImport(module: modName, importPath: key),
                            message: "unresolved module import '\(key)' in '\(modName)'"
                        )
                    )
                    continue
                }
                stack.append(key)
                loadImports(of: parsed)
                stack.removeLast()
                completed.insert(key)
                for decl in parsed.declarations {
                    switch decl {
                        case .testDecl, .suiteDecl:
                            continue
                        case .function(let fn) where fn.visibility == .private:
                            continue
                        default:
                            importedDecls.append(decl)
                    }
                }
            }
        }

        loadImports(of: module)
        let merged =
            importedDecls.isEmpty
            ? module
            : ModuleFile(
                policy: module.policy,
                isSeam: module.isSeam,
                name: module.name,
                imports: module.imports,
                declarations: importedDecls + module.declarations
            )
        return (merged, diagnostics)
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
                let stdCandidate = dir.appendingPathComponent("stdlib").path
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
        let cwdStd = (cwd as NSString).appendingPathComponent("stdlib")
        if fm.fileExists(atPath: cwdStd) { roots.append(cwdStd) }
        roots.append(cwd)

        let homeStd = (NSHomeDirectory() as NSString).appendingPathComponent("Developer/al/stdlib")
        if fm.fileExists(atPath: homeStd) { roots.append(homeStd) }
        return roots
    }

    private static func locateModuleFile(pathSegments: [String], roots: [String]) -> String? {
        let fm = FileManager.default
        var relCandidates: [String] = []
        if pathSegments.count >= 3, pathSegments[0] == "al", pathSegments[1] == "std" {
            relCandidates.append(pathSegments.dropFirst(2).joined(separator: "/") + ".al")
        }
        relCandidates.append(pathSegments.joined(separator: "/") + ".al")
        if let last = pathSegments.last {
            relCandidates.append("\(last).al")
        }
        for root in roots {
            for rel in relCandidates {
                let full = (root as NSString).appendingPathComponent(rel)
                if fm.fileExists(atPath: full) { return full }
            }
        }
        return nil
    }
}

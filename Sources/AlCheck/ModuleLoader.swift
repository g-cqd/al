public import AlParse
internal import Foundation

/// Resolves cross-file `use a.b.c` module imports (including `al.std.*` stdlib modules)
/// and merges exported declarations while enforcing Swift-style visibility (`private` stays file-private).
public enum ModuleLoader {
    /// Resolves all transitive `use` imports of `module`, returning a single merged `ModuleFile`
    /// containing imported non-test declarations followed by `module`'s own declarations & tests.
    public static func resolve(_ module: ModuleFile, filePath: String? = nil, searchRoots: [String] = []) -> ModuleFile
    {
        guard !module.imports.isEmpty else { return module }
        let roots = discoverSearchRoots(filePath: filePath, extra: searchRoots)
        var visited: Set<String> = [module.name.joined(separator: ".")]
        var importedDecls: [Decl] = []

        func loadImports(of mod: ModuleFile) {
            for imp in mod.imports {
                let key = imp.qualifiedName
                guard visited.insert(key).inserted else { continue }
                guard let path = locateModuleFile(pathSegments: imp.path, roots: roots),
                    let src = try? String(contentsOfFile: path, encoding: .utf8),
                    let parsed = try? Parser.parse(src)
                else { continue }
                loadImports(of: parsed)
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
        guard !importedDecls.isEmpty else { return module }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: importedDecls + module.declarations
        )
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

        // Fallback to standard `~/Developer/al/stdlib` when invoking `~/.local/bin/al` from another directory.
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

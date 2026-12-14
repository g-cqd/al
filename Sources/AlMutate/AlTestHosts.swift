public import AlCheck
internal import AlParse
internal import Foundation

/// A module whose tests run against a target's mutants: the target itself, or a module of the same package that
/// imports the target (`use al.std.http.h1.headScan` in `parser.al` exercises `head_scan.al`).
public struct AlTestHost: Sendable {
    public let path: String
    public let checked: CheckedModule
    public let sourceHash: String
}

public enum AlTestHosts {
    /// Files of the target's package that import `moduleName` directly and declare tests. The package is the
    /// enclosing `stdlib/` directory, else the nearest directory holding `al.toml`, else the target's directory.
    public static func dependents(ofModule moduleName: String, targetPath: String) -> [String] {
        let target = URL(fileURLWithPath: targetPath).standardizedFileURL.path
        let root = packageRoot(of: target)
        guard let walker = FileManager.default.enumerator(atPath: root) else { return [] }
        var out: [String] = []
        while let rel = walker.nextObject() as? String {
            if rel.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
            guard rel.hasSuffix(".al") else { continue }
            let path = URL(fileURLWithPath: root).appendingPathComponent(rel).standardizedFileURL.path
            guard path != target, let source = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            if imports(source, moduleName), declaresTests(source) { out.append(path) }
        }
        return out.sorted()
    }

    /// Loads the dependents that read, resolve and type-check; one that does not is skipped (its own breakage
    /// does not make the target unanalyzable) and reported in `skipped`.
    public static func load(_ paths: [String]) -> (hosts: [AlTestHost], skipped: [AlUnanalyzedFile]) {
        var hosts: [AlTestHost] = []
        var skipped: [AlUnanalyzedFile] = []
        for path in paths {
            do {
                let module = try AlMutationEngine.loadModule(path: path)
                hosts.append(
                    AlTestHost(
                        path: path,
                        checked: module.checked,
                        sourceHash: AlMutationSite.fnv1a64Hex(module.source)
                    )
                )
            } catch {
                skipped.append(error)
            }
        }
        return (hosts, skipped)
    }

    static func packageRoot(of path: String) -> String {
        let fm = FileManager.default
        var dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        let start = dir.path
        while dir.path != "/" {
            if dir.lastPathComponent == "stdlib" { return dir.path }
            if fm.fileExists(atPath: dir.appendingPathComponent("al.toml").path) { return dir.path }
            dir = dir.deletingLastPathComponent()
        }
        return start
    }

    /// A `use <moduleName>` line (not a longer module that shares the prefix).
    static func imports(_ source: String, _ moduleName: String) -> Bool {
        for line in source.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            guard trimmed.hasPrefix("use ") else { continue }
            let rest = trimmed.dropFirst(4).drop { $0 == " " }
            guard rest.hasPrefix(moduleName) else { continue }
            let after = rest.dropFirst(moduleName.count).first
            if after == nil || after == " " || after == "\t" || after == "\r" || after == "/" { return true }
        }
        return false
    }

    static func declaresTests(_ source: String) -> Bool {
        source.contains("test \"") || source.contains("suite \"")
    }
}

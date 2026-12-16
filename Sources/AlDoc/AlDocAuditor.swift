internal import AlParse
internal import Foundation

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

/// Missing public documentation diagnostic produced by `AlDocAuditor` for enforced directories.
public struct AlDocAuditViolation: Sendable, Equatable {
    public let filePath: String
    public let line: Int
    public let qualifiedName: String
    public let message: String
}

extension AlDocExampleExtractor {
    static func blockContainsTry(_ block: BlockExpr) -> Bool {
        for stmt in block.statements where stmtContainsTry(stmt) { return true }
        return block.trailingExpr.map(exprContainsTry) ?? false
    }

    private static func stmtContainsTry(_ stmt: Stmt) -> Bool {
        switch stmt {
            case .letBind(_, _, let value), .asyncLetBind(_, _, let value),
                .ghostBind(_, _, let value), .varBind(_, _, let value),
                .assign(_, _, let value), .memberAssign(_, _, _, let value):
                return exprContainsTry(value)
            case .indexAssign(_, let idx, let value):
                return exprContainsTry(idx) || exprContainsTry(value)
            case .expr(let e), .throwStmt(let e): return exprContainsTry(e)
            case .returnStmt(let e): return e.map(exprContainsTry) ?? false
            case .deferStmt(_, let b): return blockContainsTry(b)
            case .forRange(let f):
                return exprContainsTry(f.start) || exprContainsTry(f.end) || blockContainsTry(f.body)
            case .forIn(let f): return exprContainsTry(f.collection) || blockContainsTry(f.body)
            case .forCond(let f): return exprContainsTry(f.cond) || blockContainsTry(f.body)
            case .breakStmt, .continueStmt: return false
        }
    }

    private static func exprContainsTry(_ expr: Expr) -> Bool {
        switch expr {
            case .tryExpr, .tryPropagate: return true
            case .unary(_, let e), .cast(let e, _), .awaitExpr(let e), .member(let e, _),
                .spread(let e), .moveExpr(let e), .mutExpr(let e):
                return exprContainsTry(e)
            case .binary(_, let l, let r), .index(let l, let r), .range(let l, let r, _):
                return exprContainsTry(l) || exprContainsTry(r)
            case .call(let callee, _, let args):
                return exprContainsTry(callee) || args.contains { exprContainsTry($0.value) }
            case .contextualInit(let args):
                return args.contains { exprContainsTry($0.value) }
            case .contextualMember(_, let args):
                return args?.contains { exprContainsTry($0.value) } ?? false
            case .slice(let b, let lo, let hi, _):
                return exprContainsTry(b) || (lo.map(exprContainsTry) ?? false) || (hi.map(exprContainsTry) ?? false)
            case .arrayLit(let elems): return elems.contains(where: exprContainsTry)
            case .dictLit(let entries):
                return entries.contains { exprContainsTry($0.key) || exprContainsTry($0.value) }
            case .ifExpr(let c, let t, let e):
                return exprContainsTry(c) || blockContainsTry(t) || (e.map(blockContainsTry) ?? false)
            case .switchExpr(let s, let arms):
                return exprContainsTry(s)
                    || arms.contains { ($0.guardExpr.map(exprContainsTry) ?? false) || blockContainsTry($0.body) }
            case .doCatch(let b, _, let c): return blockContainsTry(b) || blockContainsTry(c)
            case .block(let b), .closure(_, let b): return blockContainsTry(b)
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .keyPath, .genericType:
                return false
        }
    }
}

/// Audits an `AlDocGraph` against per-directory `.al-style.toml` `require_public_docs` settings.
public enum AlDocAuditor {
    /// Returns every public non-native symbol lacking a `///` summary inside a directory whose effective
    /// `.al-style.toml` sets `require_public_docs = true`.
    public static func findMissingDocs(in graph: AlDocGraph, rootPath: String) -> [AlDocAuditViolation] {
        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL
        var violations: [AlDocAuditViolation] = []
        for mod in graph.modules {
            let fullFileURL: URL
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue {
                fullFileURL = rootURL.appendingPathComponent(mod.relativeFile).standardizedFileURL
            } else {
                fullFileURL = rootURL
            }
            guard isDocEnforced(for: fullFileURL, stopAt: rootURL.deletingLastPathComponent()) else { continue }
            for sym in mod.symbols where sym.visibility == "public" && !sym.isNative {
                if sym.doc.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    violations.append(
                        AlDocAuditViolation(
                            filePath: mod.relativeFile,
                            line: sym.line,
                            qualifiedName: sym.qualifiedName,
                            message: "public \(sym.kind) '\(sym.qualifiedName)' is missing a /// doc summary"
                        )
                    )
                }
            }
        }
        return violations
    }

    private static func isDocEnforced(for fileURL: URL, stopAt boundaryURL: URL) -> Bool {
        var dirs: [URL] = []
        var cur = fileURL.deletingLastPathComponent().standardizedFileURL
        let stopPath = boundaryURL.standardizedFileURL.path
        for _ in 0 ..< 4 {
            let p = cur.path
            if p == "/" || p == "/tmp" || p == "/private/tmp" { break }
            dirs.append(cur)
            if p == stopPath { break }
            let parent = cur.deletingLastPathComponent().standardizedFileURL
            if parent.path == p { break }
            cur = parent
        }
        var enforced = false
        for dir in dirs.reversed() {
            let cfgURL = dir.appendingPathComponent(".al-style.toml")
            guard isRegularNoSymlink(cfgURL.path),
                let content = try? String(contentsOf: cfgURL, encoding: .utf8)
            else { continue }
            if let setting = parseRequirePublicDocs(content) {
                enforced = setting
            }
        }
        return enforced
    }

    private static func isRegularNoSymlink(_ path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFREG
    }

    private static func parseRequirePublicDocs(_ toml: String) -> Bool? {
        var result: Bool?
        for rawLine in toml.split(separator: "\n") {
            let noComment = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let parts = noComment.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            guard key == "require_public_docs" else { continue }
            let val = parts[1].trimmingCharacters(in: .whitespaces).lowercased()
            if val == "true" || val == "1" {
                result = true
            } else if val == "false" || val == "0" {
                result = false
            }
        }
        return result
    }
}

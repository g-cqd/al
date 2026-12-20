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
    static func containsForbiddenUnsafeInBlock(_ block: BlockExpr) -> Bool {
        if block.isUnsafe { return true }
        for stmt in block.statements where stmtContainsUnsafe(stmt) { return true }
        return block.trailingExpr.map(exprContainsUnsafe) ?? false
    }

    static func moduleContainsUnsafe(_ mod: ModuleFile) -> Bool {
        for decl in mod.declarations {
            switch decl {
                case .function(let fn):
                    if fn.spec?.effects.contains(.unsafe) == true { return true }
                    if containsForbiddenUnsafeInBlock(fn.body) { return true }
                case .testDecl(let t):
                    if containsForbiddenUnsafeInBlock(t.body) { return true }
                case .suiteDecl(let s):
                    if s.tests.contains(where: { containsForbiddenUnsafeInBlock($0.body) }) { return true }
                default:
                    break
            }
        }
        return false
    }

    private static func stmtContainsUnsafe(_ stmt: Stmt) -> Bool {
        switch stmt {
            case .letBind(_, _, let v), .asyncLetBind(_, _, let v),
                .ghostBind(_, _, let v), .varBind(_, _, let v),
                .assign(_, _, let v), .memberAssign(_, _, _, let v):
                return exprContainsUnsafe(v)
            case .indexAssign(_, let idx, let v): return exprContainsUnsafe(idx) || exprContainsUnsafe(v)
            case .expr(let e), .throwStmt(let e): return exprContainsUnsafe(e)
            case .returnStmt(let e): return e.map(exprContainsUnsafe) ?? false
            case .deferStmt(_, _, let b): return containsForbiddenUnsafeInBlock(b)
            case .forRange(let f):
                return exprContainsUnsafe(f.start) || exprContainsUnsafe(f.end)
                    || containsForbiddenUnsafeInBlock(f.body)
            case .forIn(let f): return exprContainsUnsafe(f.collection) || containsForbiddenUnsafeInBlock(f.body)
            case .forCond(let f): return exprContainsUnsafe(f.cond) || containsForbiddenUnsafeInBlock(f.body)
            case .breakStmt, .continueStmt: return false
        }
    }

    private static func exprContainsUnsafe(_ expr: Expr) -> Bool {
        switch expr {
            case .ident("UnsafeRawBuffer"), .ident("ObjC"), .ident("HeapBuf"): return true
            case .member(.ident("UnsafeRawBuffer"), _), .member(.ident("ObjC"), _), .member(.ident("HeapBuf"), _):
                return true
            case .unary(_, let e), .cast(let e, _), .awaitExpr(let e), .member(let e, _),
                .spread(let e), .moveExpr(let e), .mutExpr(let e), .tryExpr(let e), .tryPropagate(let e):
                return exprContainsUnsafe(e)
            case .binary(_, let l, let r), .index(let l, let r), .range(let l, let r, _):
                return exprContainsUnsafe(l) || exprContainsUnsafe(r)
            case .call(let callee, _, let args):
                return exprContainsUnsafe(callee) || args.contains { exprContainsUnsafe($0.value) }
            case .contextualInit(let args): return args.contains { exprContainsUnsafe($0.value) }
            case .contextualMember(_, let args): return args?.contains { exprContainsUnsafe($0.value) } ?? false
            case .slice(let b, let lo, let hi, _):
                return exprContainsUnsafe(b) || (lo.map(exprContainsUnsafe) ?? false)
                    || (hi.map(exprContainsUnsafe) ?? false)
            case .arrayLit(let elems): return elems.contains(where: exprContainsUnsafe)
            case .dictLit(let entries):
                return entries.contains { exprContainsUnsafe($0.key) || exprContainsUnsafe($0.value) }
            case .tupleLit(let elems):
                return elems.contains { exprContainsUnsafe($0.value) }
            case .ifExpr(let c, let t, let e):
                return exprContainsUnsafe(c) || containsForbiddenUnsafeInBlock(t)
                    || (e.map(containsForbiddenUnsafeInBlock) ?? false)
            case .switchExpr(let s, let arms):
                return exprContainsUnsafe(s)
                    || arms.contains {
                        ($0.guardExpr.map(exprContainsUnsafe) ?? false) || containsForbiddenUnsafeInBlock($0.body)
                    }
            case .doCatch(let b, _, let c):
                return containsForbiddenUnsafeInBlock(b) || containsForbiddenUnsafeInBlock(c)
            case .block(let b), .closure(_, let b): return containsForbiddenUnsafeInBlock(b)
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .keyPath, .genericType:
                return false
        }
    }

    static func blockContainsReturn(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .returnStmt: return true
                case .forRange(let f): if blockContainsReturn(f.body) { return true }
                case .forIn(let f): if blockContainsReturn(f.body) { return true }
                case .forCond(let f): if blockContainsReturn(f.body) { return true }
                case .deferStmt(_, _, let b): if blockContainsReturn(b) { return true }
                case .expr(.ifExpr(_, let t, let e)):
                    if blockContainsReturn(t) || (e.map(blockContainsReturn) ?? false) { return true }
                case .expr(.switchExpr(_, let arms)):
                    if arms.contains(where: { blockContainsReturn($0.body) }) { return true }
                case .expr(.doCatch(let b, _, let c)):
                    if blockContainsReturn(b) || blockContainsReturn(c) { return true }
                case .expr(.block(let b)): if blockContainsReturn(b) { return true }
                default: break
            }
        }
        return false
    }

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
            case .deferStmt(_, _, let b): return blockContainsTry(b)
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
            case .tupleLit(let elems):
                return elems.contains { exprContainsTry($0.value) }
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

    /// Returns every broken `[[Symbol]]` wiki-link or `@see` target in public symbol docs across `graph`.
    /// Ignores `[[...]]` inside fenced code blocks and inline backtick code spans.
    public static func findBrokenLinks(in graph: AlDocGraph) -> [AlDocAuditViolation] {
        var violations: [AlDocAuditViolation] = []
        for mod in graph.modules {
            for target in extractWikiLinkTargets(from: mod.summary) where graph.symbolLookup[target] == nil {
                violations.append(
                    AlDocAuditViolation(
                        filePath: mod.relativeFile,
                        line: 1,
                        qualifiedName: mod.name,
                        message: "broken wiki-link '[[\(target)]]' in module summary of '\(mod.name)'"
                    )
                )
            }
            for sym in mod.symbols where sym.visibility == "public" {
                for target in sym.doc.seeAlso where graph.symbolLookup[target] == nil {
                    violations.append(
                        AlDocAuditViolation(
                            filePath: mod.relativeFile,
                            line: sym.line,
                            qualifiedName: sym.qualifiedName,
                            message: "broken @see target '\(target)' on '\(sym.qualifiedName)'"
                        )
                    )
                }
                var texts: [String] = [sym.doc.summary, sym.doc.discussion]
                texts.append(contentsOf: sym.doc.params.map(\.description))
                if let ret = sym.doc.returns { texts.append(ret) }
                texts.append(contentsOf: sym.doc.throwsList.map(\.description))
                texts.append(contentsOf: sym.doc.notes)
                texts.append(contentsOf: sym.doc.warnings)
                texts.append(contentsOf: sym.members.compactMap(\.summary))
                for text in texts {
                    for target in extractWikiLinkTargets(from: text) where graph.symbolLookup[target] == nil {
                        violations.append(
                            AlDocAuditViolation(
                                filePath: mod.relativeFile,
                                line: sym.line,
                                qualifiedName: sym.qualifiedName,
                                message: "broken wiki-link '[[\(target)]]' on '\(sym.qualifiedName)'"
                            )
                        )
                    }
                }
            }
        }
        return violations
    }

    /// Extracts all `[[Symbol]]` targets from Markdown prose, skipping fenced code blocks and inline code spans.
    public static func extractWikiLinkTargets(from markdown: String) -> [String] {
        guard markdown.contains("[[") else { return [] }
        var targets: [String] = []
        var inFence = false
        for rawLine in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.drop(while: { $0 == " " || $0 == "\t" })
            if trimmed.hasPrefix("```") {
                inFence.toggle()
                continue
            }
            if inFence { continue }
            extractInlineWikiLinks(in: String(rawLine), into: &targets)
        }
        return targets
    }

    private static func extractInlineWikiLinks(in line: String, into targets: inout [String]) {
        var inInlineCode = false
        var i = line.startIndex
        while i < line.endIndex {
            let ch = line[i]
            if ch == "`" {
                inInlineCode.toggle()
                i = line.index(after: i)
                continue
            }
            if !inInlineCode, ch == "[",
                let next = line.index(i, offsetBy: 1, limitedBy: line.endIndex),
                next < line.endIndex, line[next] == "["
            {
                let startName = line.index(after: next)
                if let close = line[startName...].range(of: "]]") {
                    let symName = String(line[startName ..< close.lowerBound])
                    if !symName.isEmpty && !symName.contains("`") {
                        targets.append(symName)
                    }
                    i = close.upperBound
                    continue
                }
            }
            i = line.index(after: i)
        }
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

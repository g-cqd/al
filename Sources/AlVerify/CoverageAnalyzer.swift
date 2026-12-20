internal import AemiJSON
internal import AlCheck
internal import AlParse
internal import Dispatch
internal import Foundation
internal import Synchronization

/// Honest classification of a function or session's verification state (zero greenwashing).
public enum ProofCategory: String, Sendable, Equatable, Codable {
    /// Discharged >= 1 real `FormalSAT` or `AemiFormal.Symbolic` IC3 obligation.
    case formallyProven
    /// Checked by `FormalSAT` with 0 arithmetic/bounds/ensures obligations (e.g. constant getter).
    case checkedNoObligations
    /// Deferred because parameters/return use non-bitvector types not yet modeled in `QF_BV`.
    case deferredNonBV
    /// Relies on runtime bounds checks in `safe` mode without explicit `spec`.
    case safeRuntimeBounds
    /// Direct OS/C ABI `native fun` declaration.
    case nativeABI
    /// Skipped in `draft` mode.
    case draftSkipped
    /// Counterexample found or solver error.
    case failed
}

/// Per-file proof coverage and test coverage metrics.
public struct FileCoverageReport: Sendable, Equatable, Codable {
    public let filePath: String
    public let moduleName: String
    public let totalPublicFunctions: Int
    public let publicWithSpec: Int
    public let formallyProvenFunctions: Int
    public let deferredFunctions: Int
    public let totalObligations: Int
    public let testedPublicFunctions: Int
    public let testCaseCount: Int
    public let unprovenPublicSymbols: [String]
    public let untestedPublicSymbols: [String]
}

/// Aggregate proof coverage + test coverage summary across one or more `.al` files.
public struct WorkspaceCoverageReport: Sendable, Equatable, Codable {
    public let files: [FileCoverageReport]
    public let totalPublicFunctions: Int
    public let publicWithSpec: Int
    public let formallyProvenFunctions: Int
    public let deferredFunctions: Int
    public let totalObligations: Int
    public let testedPublicFunctions: Int
    public let totalTestCases: Int

    public var specCoveragePercent: Double {
        totalPublicFunctions == 0 ? 100.0 : (Double(publicWithSpec) * 100.0 / Double(totalPublicFunctions))
    }

    public var proofCoveragePercent: Double {
        totalPublicFunctions == 0 ? 100.0 : (Double(formallyProvenFunctions) * 100.0 / Double(totalPublicFunctions))
    }

    public var testCoveragePercent: Double {
        totalPublicFunctions == 0 ? 100.0 : (Double(testedPublicFunctions) * 100.0 / Double(totalPublicFunctions))
    }

    public func formatText() -> String {
        var lines: [String] = []
        lines.append("=== al Proof & Test Coverage Report (\(files.count) files) ===")
        for f in files {
            let pPct =
                f.totalPublicFunctions == 0
                ? 100 : Int((Double(f.formallyProvenFunctions) * 100.0 / Double(f.totalPublicFunctions)).rounded())
            let tPct =
                f.totalPublicFunctions == 0
                ? 100 : Int((Double(f.testedPublicFunctions) * 100.0 / Double(f.totalPublicFunctions)).rounded())
            let paddedPath = f.filePath.padding(toLength: 34, withPad: " ", startingAt: 0)
            let stats = String(
                format: "  proof: %2d/%-2d (%3d%%, %3d ob)  spec: %2d/%-2d  test: %2d/%-2d (%3d%%, %d tests)",
                f.formallyProvenFunctions,
                f.totalPublicFunctions,
                pPct,
                f.totalObligations,
                f.publicWithSpec,
                f.totalPublicFunctions,
                f.testedPublicFunctions,
                f.totalPublicFunctions,
                tPct,
                f.testCaseCount
            )
            lines.append("  \(paddedPath)\(stats)")
        }
        lines.append(
            String(
                format:
                    "TOTAL: pub_funs=%d | spec=%d (%.1f%%) | formally_proven=%d (%.1f%%, %d obligations) | deferred=%d | tested=%d (%.1f%%, %d test cases)",
                totalPublicFunctions,
                publicWithSpec,
                specCoveragePercent,
                formallyProvenFunctions,
                proofCoveragePercent,
                totalObligations,
                deferredFunctions,
                testedPublicFunctions,
                testCoveragePercent,
                totalTestCases
            )
        )
        return lines.joined(separator: "\n")
    }

    public func encodeJSON() throws(VerificationIOError) -> String {
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        do {
            return String(decoding: try encoder.encode(self), as: UTF8.self)
        } catch {
            throw VerificationIOError("failed encoding coverage report JSON: \(error)")
        }
    }
}

/// Computes honest Proof Coverage (`FormalSAT` + IC3) and Test Coverage across `.al` files.
public enum CoverageAnalyzer {
    public static func classify(_ receipt: FunctionProofReceipt) -> ProofCategory {
        switch receipt.status {
            case .counterexampleFound, .solverError: return .failed
            case .proven, .deferred: break
        }
        switch receipt.smtHash {
            case "native-abi": return .nativeABI
            case "draft-skipped": return .draftSkipped
            case "safe-runtime-bounds", "io-entrypoint", "unsafe-runtime-checked": return .safeRuntimeBounds
            case "non-bv-deferred": return .deferredNonBV
            default:
                return receipt.obligationsChecked > 0 || receipt.functionName.hasPrefix("session.")
                    ? .formallyProven : .checkedNoObligations
        }
    }

    public static func analyze(paths: [String], baseDir: String? = nil) -> WorkspaceCoverageReport {
        // First pass: collect all test-invoked identifiers across ALL files (so cross-file tests count!).
        var globalCalledNames: Set<String> = []
        var parsedEntries: [(path: String, rel: String, parsed: ModuleFile)] = []
        for path in paths.sorted() {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let rel: String
            if let baseDir, path.hasPrefix(baseDir) {
                rel = String(path.dropFirst(baseDir.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            } else {
                rel = (path as NSString).lastPathComponent
            }
            collectTestInvocations(in: parsed, into: &globalCalledNames)
            parsedEntries.append((path, rel, parsed))
        }

        let entries = parsedEntries
        let calledNames = globalCalledNames
        let reports: [FileCoverageReport]
        if entries.count <= 1 {
            reports = entries.map { analyzeSingle(entry: $0, globalCalledNames: calledNames) }
        } else {
            let slots = Mutex<[FileCoverageReport?]>(Array(repeating: nil, count: entries.count))
            DispatchQueue.concurrentPerform(iterations: entries.count) { idx in
                let report = analyzeSingle(entry: entries[idx], globalCalledNames: calledNames)
                slots.withLock { $0[idx] = report }
            }
            reports = slots.withLock { $0.compactMap(\.self) }
        }

        return WorkspaceCoverageReport(
            files: reports,
            totalPublicFunctions: reports.reduce(0) { $0 + $1.totalPublicFunctions },
            publicWithSpec: reports.reduce(0) { $0 + $1.publicWithSpec },
            formallyProvenFunctions: reports.reduce(0) { $0 + $1.formallyProvenFunctions },
            deferredFunctions: reports.reduce(0) { $0 + $1.deferredFunctions },
            totalObligations: reports.reduce(0) { $0 + $1.totalObligations },
            testedPublicFunctions: reports.reduce(0) { $0 + $1.testedPublicFunctions },
            totalTestCases: reports.reduce(0) { $0 + $1.testCaseCount }
        )
    }

    private static func analyzeSingle(
        entry: (path: String, rel: String, parsed: ModuleFile),
        globalCalledNames: Set<String>
    ) -> FileCoverageReport {
        let resolved = ModuleLoader.resolve(entry.parsed, filePath: entry.path)
        let checked = Checker.check(resolved)
        let verifyReport = Verifier.verify(checked)
        var receiptsByName: [String: FunctionProofReceipt] = [:]
        for rec in verifyReport.receipts {
            receiptsByName[rec.functionName] = rec
            if let dot = rec.functionName.firstIndex(of: "."),
                let mangled = rec.functionName[..<dot].range(of: "__")
            {
                let baseType = String(rec.functionName[..<mangled.lowerBound])
                let method = String(rec.functionName[rec.functionName.index(after: dot)...])
                let genericKey = "\(baseType).\(method)"
                if (receiptsByName[genericKey]?.obligationsChecked ?? -1) < rec.obligationsChecked {
                    receiptsByName[genericKey] = rec
                }
            }
        }

        let pubFuns = collectPublicFunctions(in: entry.parsed)
        let testCount = countTests(in: entry.parsed)
        var withSpec = 0
        var proven = 0
        var deferred = 0
        var totalObs = 0
        var tested = 0
        var unprovenList: [String] = []
        var untestedList: [String] = []

        for item in pubFuns {
            if item.fn.spec != nil { withSpec += 1 }
            if let rec = receiptsByName[item.qualified] {
                let cat = classify(rec)
                totalObs += rec.obligationsChecked
                if cat == .formallyProven {
                    proven += 1
                } else if cat == .deferredNonBV || cat == .safeRuntimeBounds {
                    deferred += 1
                    unprovenList.append(item.qualified)
                } else {
                    unprovenList.append(item.qualified)
                }
            } else {
                deferred += 1
                unprovenList.append(item.qualified)
            }

            if globalCalledNames.contains(item.qualified) || globalCalledNames.contains(item.fn.name) {
                tested += 1
            } else {
                untestedList.append(item.qualified)
            }
        }

        // Also count IC3-proven sessions
        for rec in verifyReport.receipts where rec.functionName.hasPrefix("session.") && rec.status == .proven {
            totalObs += max(1, rec.obligationsChecked)
        }

        return FileCoverageReport(
            filePath: entry.rel,
            moduleName: entry.parsed.name.joined(separator: "."),
            totalPublicFunctions: pubFuns.count,
            publicWithSpec: withSpec,
            formallyProvenFunctions: proven,
            deferredFunctions: deferred,
            totalObligations: totalObs,
            testedPublicFunctions: tested,
            testCaseCount: testCount,
            unprovenPublicSymbols: unprovenList,
            untestedPublicSymbols: untestedList
        )
    }

    private static func collectPublicFunctions(in module: ModuleFile) -> [(qualified: String, fn: FunctionDecl)] {
        var out: [(String, FunctionDecl)] = []
        for decl in module.declarations {
            switch decl {
                case .function(let fn) where fn.visibility == .public && !fn.isNative:
                    out.append((fn.name, fn))
                case .structDecl(let s):
                    for m in s.methods where m.visibility == .public { out.append(("\(s.name).\(m.name)", m)) }
                case .enumDecl(let e):
                    for m in e.methods where m.visibility == .public { out.append(("\(e.name).\(m.name)", m)) }
                case .actorDecl(let a):
                    for m in a.methods where m.visibility == .public { out.append(("\(a.name).\(m.name)", m)) }
                case .extendDecl(let ext):
                    for m in ext.methods where m.visibility == .public {
                        out.append(("\(ext.targetTypeName).\(m.name)", m))
                    }
                default:
                    break
            }
        }
        return out
    }

    private static func countTests(in module: ModuleFile) -> Int {
        var count = 0
        for decl in module.declarations {
            switch decl {
                case .testDecl(let t): count += max(1, t.paramCases.count)
                case .suiteDecl(let s):
                    for t in s.tests { count += max(1, t.paramCases.count) }
                default: break
            }
        }
        return count
    }

    private static func scanExpr(_ expr: Expr, into out: inout Set<String>) {
        switch expr {
            case .call(let callee, _, let args):
                switch callee {
                    case .ident(let n): out.insert(n)
                    case .member(.ident(let base), let m):
                        out.insert("\(base).\(m)")
                        out.insert(m)
                    case .member(.genericType(let base, _), let m):
                        out.insert("\(base).\(m)")
                        out.insert(m)
                    case .member(_, let m):
                        out.insert(m)
                    default: break
                }
                scanExpr(callee, into: &out)
                for a in args { scanExpr(a.value, into: &out) }
            case .member(let b, let m):
                out.insert(m)
                scanExpr(b, into: &out)
            case .index(let b, let i):
                scanExpr(b, into: &out)
                scanExpr(i, into: &out)
            case .slice(let b, let s, let e, _):
                scanExpr(b, into: &out)
                if let s { scanExpr(s, into: &out) }
                if let e { scanExpr(e, into: &out) }
            case .arrayLit(let elems):
                for e in elems { scanExpr(e, into: &out) }
            case .dictLit(let entries):
                for entry in entries {
                    scanExpr(entry.key, into: &out)
                    scanExpr(entry.value, into: &out)
                }
            case .tupleLit(let elems):
                for el in elems { scanExpr(el.value, into: &out) }
            case .range(let lo, let hi, _):
                scanExpr(lo, into: &out)
                scanExpr(hi, into: &out)
            case .spread(let inner):
                scanExpr(inner, into: &out)
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i),
                .tryExpr(let i), .tryPropagate(let i):
                scanExpr(i, into: &out)
            case .binary(_, let l, let r):
                scanExpr(l, into: &out)
                scanExpr(r, into: &out)
            case .ifExpr(let c, let t, let e):
                scanExpr(c, into: &out)
                scanBlock(t, into: &out)
                if let e { scanBlock(e, into: &out) }
            case .switchExpr(let s, let arms):
                scanExpr(s, into: &out)
                for a in arms { scanBlock(a.body, into: &out) }
            case .block(let b), .closure(_, let b): scanBlock(b, into: &out)
            case .doCatch(let b, _, let c):
                scanBlock(b, into: &out)
                scanBlock(c, into: &out)
            default: break
        }
    }

    private static func scanBlock(_ b: BlockExpr, into out: inout Set<String>) {
        for stmt in b.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                    .ghostBind(_, _, let v),
                    .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v), .throwStmt(let v):
                    scanExpr(v, into: &out)
                case .indexAssign(_, let idx, let v):
                    scanExpr(idx, into: &out)
                    scanExpr(v, into: &out)
                case .returnStmt(let v): if let v { scanExpr(v, into: &out) }
                case .forRange(let l):
                    scanExpr(l.start, into: &out)
                    scanExpr(l.end, into: &out)
                    scanBlock(l.body, into: &out)
                case .forIn(let l):
                    scanExpr(l.collection, into: &out)
                    scanBlock(l.body, into: &out)
                case .forCond(let l):
                    scanExpr(l.cond, into: &out)
                    scanBlock(l.body, into: &out)
                case .deferStmt(_, _, let db): scanBlock(db, into: &out)
                case .breakStmt, .continueStmt: break
            }
        }
        if let t = b.trailingExpr { scanExpr(t, into: &out) }
    }

    private static func collectTestInvocations(in module: ModuleFile, into called: inout Set<String>) {
        var directCallsByFn: [String: Set<String>] = [:]
        var testRoots: Set<String> = []

        for decl in module.declarations {
            switch decl {
                case .testDecl(let t): scanBlock(t.body, into: &testRoots)
                case .suiteDecl(let s): for t in s.tests { scanBlock(t.body, into: &testRoots) }
                case .function(let f):
                    var edges: Set<String> = []
                    scanBlock(f.body, into: &edges)
                    directCallsByFn[f.name] = edges
                case .structDecl(let s):
                    for m in s.methods {
                        var edges: Set<String> = []
                        scanBlock(m.body, into: &edges)
                        directCallsByFn["\(s.name).\(m.name)"] = edges
                        directCallsByFn[m.name, default: []].formUnion(edges)
                    }
                case .enumDecl(let e):
                    for m in e.methods {
                        var edges: Set<String> = []
                        scanBlock(m.body, into: &edges)
                        directCallsByFn["\(e.name).\(m.name)"] = edges
                        directCallsByFn[m.name, default: []].formUnion(edges)
                    }
                default: break
            }
        }

        // Transitive BFS reachability strictly from test roots!
        var queue = Array(testRoots)
        var head = 0
        while head < queue.count {
            let cur = queue[head]
            head += 1
            guard called.insert(cur).inserted else { continue }
            if let nexts = directCallsByFn[cur] {
                for nxt in nexts where !called.contains(nxt) { queue.append(nxt) }
            }
        }
    }
}

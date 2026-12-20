internal import AemiDigest
internal import AemiJSON
internal import AlCheck
internal import AlParse
internal import AlProcess
internal import Foundation

/// Per-file institutional trust-boundary & assurance provenance report.
public struct FileTrustBoundary: Sendable, Equatable, Codable {
    public let filePath: String
    public let moduleName: String
    public let sourceHash: String
    public let nativeImports: [String]
    public let rawMemorySites: [String]
    public let unsafeSendableTypes: [String]
    public let constantTimeFunctions: [String]
    public let noAllocFunctions: [String]
    public let noRecursionFunctions: [String]
    public let provenFunctions: Int
    public let totalFunctions: Int
    public let exportedVCCount: Int
    public let vcBundleHash: String
}

/// Workspace-wide institutional trust-boundary & provenance manifest.
public struct TrustBoundaryReport: Sendable, Equatable, Codable {
    public let files: [FileTrustBoundary]
    public let totalNativeImports: Int
    public let totalRawMemorySites: Int
    public let totalUnsafeSendableTypes: Int
    public let totalConstantTimeFunctions: Int
    public let totalProvenFunctions: Int
    public let totalFunctions: Int
    public let totalExportedVCs: Int
    public let manifestHash: String

    public var trustedSurfacePercent: Double {
        let total = max(1, totalFunctions + totalNativeImports)
        let untrusted = totalNativeImports + totalRawMemorySites
        return min(100.0, Double(untrusted) * 100.0 / Double(total))
    }

    public func formatText() -> String {
        var lines: [String] = []
        lines.append("=== al Institutional Trust-Boundary & Provenance Audit (\(files.count) files) ===")
        for f in files
        where !f.nativeImports.isEmpty || !f.rawMemorySites.isEmpty || !f.unsafeSendableTypes.isEmpty
            || !f.constantTimeFunctions.isEmpty
        {
            let path = f.filePath.padding(toLength: 32, withPad: " ", startingAt: 0)
            lines.append(
                "  \(path)  native:\(f.nativeImports.count)  raw_mem:\(f.rawMemorySites.count)  unsafe_sendable:\(f.unsafeSendableTypes.count)  ct:\(f.constantTimeFunctions.count)  vcs:\(f.exportedVCCount)  hash:\(f.sourceHash)"
            )
        }
        lines.append(
            String(
                format:
                    "TOTAL: funs=%d (proven=%d) | native_ffi=%d | raw_mem_sites=%d | unsafe_sendable=%d | ct_funs=%d | smt2_vcs=%d | manifest_hash=%@",
                totalFunctions,
                totalProvenFunctions,
                totalNativeImports,
                totalRawMemorySites,
                totalUnsafeSendableTypes,
                totalConstantTimeFunctions,
                totalExportedVCs,
                manifestHash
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
            throw VerificationIOError("failed encoding trust boundary report JSON: \(error)")
        }
    }
}

/// Audits `.al` modules for FFI trust surface, raw memory primitives, real-time/CT effects,
/// and optionally exports standalone SMT-LIB2 verification condition files for external solvers.
public enum TrustBoundaryAuditor {
    public static func audit(
        paths: [String],
        baseDir: String? = nil,
        exportSMTDir: String? = nil
    ) -> TrustBoundaryReport {
        if let dir = exportSMTDir {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }

        var entries: [FileTrustBoundary] = []
        var combinedManifest = ""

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

            let resolved = ModuleLoader.resolve(parsed, filePath: path)
            let checked = Checker.check(resolved)
            let verifyReport = Verifier.verify(checked)
            let vcs = Verifier.exportSMTObligations(checked)

            var acc = SurfaceAccumulator()
            scanModuleSurface(parsed, into: &acc)

            if let dir = exportSMTDir {
                let prefix = rel.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ".al", with: "")
                for (idx, vc) in vcs.enumerated() {
                    let safeFn = vc.functionName.replacingOccurrences(of: ".", with: "_")
                    let outFile = (dir as NSString)
                        .appendingPathComponent("\(prefix)__\(safeFn)__\(idx)_\(vc.obligationName).smt2")
                    try? vc.smtLib2.write(toFile: outFile, atomically: true, encoding: .utf8)
                }
            }

            let provenCount = verifyReport.receipts.filter { CoverageAnalyzer.classify($0) == .formallyProven }.count
            let srcHash = digestHex(src)
            let vcHash = digestHex(vcs.map(\.smtHash).joined(separator: ":"))
            combinedManifest += "\(rel)|\(srcHash)|\(vcHash)\n"

            entries.append(
                FileTrustBoundary(
                    filePath: rel,
                    moduleName: parsed.name.joined(separator: "."),
                    sourceHash: srcHash,
                    nativeImports: acc.nativeImports.sorted(),
                    rawMemorySites: acc.rawSites.sorted(),
                    unsafeSendableTypes: acc.unsafeSendableTypes.sorted(),
                    constantTimeFunctions: acc.ctFns.sorted(),
                    noAllocFunctions: acc.noAllocFns.sorted(),
                    noRecursionFunctions: acc.noRecFns.sorted(),
                    provenFunctions: provenCount,
                    totalFunctions: acc.totalFns,
                    exportedVCCount: vcs.count,
                    vcBundleHash: vcHash
                )
            )
        }

        return TrustBoundaryReport(
            files: entries,
            totalNativeImports: entries.reduce(0) { $0 + $1.nativeImports.count },
            totalRawMemorySites: entries.reduce(0) { $0 + $1.rawMemorySites.count },
            totalUnsafeSendableTypes: entries.reduce(0) { $0 + $1.unsafeSendableTypes.count },
            totalConstantTimeFunctions: entries.reduce(0) { $0 + $1.constantTimeFunctions.count },
            totalProvenFunctions: entries.reduce(0) { $0 + $1.provenFunctions },
            totalFunctions: entries.reduce(0) { $0 + $1.totalFunctions },
            totalExportedVCs: entries.reduce(0) { $0 + $1.exportedVCCount },
            manifestHash: digestHex(combinedManifest)
        )
    }

    private struct SurfaceAccumulator {
        var nativeImports: [String] = []
        var rawSites: [String] = []
        var unsafeSendableTypes: [String] = []
        var ctFns: [String] = []
        var noAllocFns: [String] = []
        var noRecFns: [String] = []
        var totalFns: Int = 0
    }

    private static func scanModuleSurface(_ module: ModuleFile, into acc: inout SurfaceAccumulator) {
        func inspectFn(_ fn: FunctionDecl, qualified: String) {
            if fn.isNative {
                acc.nativeImports.append(qualified)
                return
            }
            acc.totalFns += 1
            let effects = Set(fn.spec?.effects ?? [])
            if effects.contains(.constantTime) { acc.ctFns.append(qualified) }
            if effects.contains(.noAlloc) { acc.noAllocFns.append(qualified) }
            if effects.contains(.noRecursion) { acc.noRecFns.append(qualified) }
            scanBlockRawSites(fn.body, owner: qualified, into: &acc.rawSites)
        }

        let unsafeSendableAssertion = TypeExpr.named(name: "unsafe Sendable", args: [])
        for decl in module.declarations {
            switch decl {
                case .function(let fn): inspectFn(fn, qualified: fn.name)
                case .structDecl(let s):
                    if s.conformances.contains(unsafeSendableAssertion) { acc.unsafeSendableTypes.append(s.name) }
                    for m in s.methods { inspectFn(m, qualified: "\(s.name).\(m.name)") }
                case .enumDecl(let e):
                    for m in e.methods { inspectFn(m, qualified: "\(e.name).\(m.name)") }
                case .actorDecl(let a): for m in a.methods { inspectFn(m, qualified: "\(a.name).\(m.name)") }
                case .extendDecl(let ext):
                    if ext.conformances.contains(unsafeSendableAssertion) {
                        acc.unsafeSendableTypes.append(ext.targetTypeName)
                    }
                    for m in ext.methods { inspectFn(m, qualified: "\(ext.targetTypeName).\(m.name)") }
                default: break
            }
        }
    }

    private static func scanBlockRawSites(_ b: BlockExpr, owner: String, into out: inout [String]) {
        for stmt in b.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                    .ghostBind(_, _, let v),
                    .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v), .throwStmt(let v):
                    scanExprRawSites(v, owner: owner, into: &out)
                case .indexAssign(_, let idx, let v):
                    scanExprRawSites(idx, owner: owner, into: &out)
                    scanExprRawSites(v, owner: owner, into: &out)
                case .returnStmt(let v): if let v { scanExprRawSites(v, owner: owner, into: &out) }
                case .forRange(let l):
                    scanExprRawSites(l.start, owner: owner, into: &out)
                    scanExprRawSites(l.end, owner: owner, into: &out)
                    scanBlockRawSites(l.body, owner: owner, into: &out)
                case .forIn(let l):
                    scanExprRawSites(l.collection, owner: owner, into: &out)
                    scanBlockRawSites(l.body, owner: owner, into: &out)
                case .forCond(let l):
                    scanExprRawSites(l.cond, owner: owner, into: &out)
                    scanBlockRawSites(l.body, owner: owner, into: &out)
                case .deferStmt(_, _, let db): scanBlockRawSites(db, owner: owner, into: &out)
                case .breakStmt, .continueStmt: break
            }
        }
        if let t = b.trailingExpr { scanExprRawSites(t, owner: owner, into: &out) }
    }

    private static func scanExprRawSites(_ expr: Expr, owner: String, into out: inout [String]) {
        switch expr {
            case .call(let callee, _, let args):
                if case .member(.ident(let base), let m) = callee,
                    base == "UnsafeRawBuffer" || base == "ObjC" || base == "HeapBuf"
                {
                    out.append("\(owner) -> \(base).\(m)")
                }
                scanExprRawSites(callee, owner: owner, into: &out)
                for a in args { scanExprRawSites(a.value, owner: owner, into: &out) }
            case .member(let b, _): scanExprRawSites(b, owner: owner, into: &out)
            case .index(let b, let i):
                scanExprRawSites(b, owner: owner, into: &out)
                scanExprRawSites(i, owner: owner, into: &out)
            case .slice(let b, let s, let e, _):
                scanExprRawSites(b, owner: owner, into: &out)
                if let s { scanExprRawSites(s, owner: owner, into: &out) }
                if let e { scanExprRawSites(e, owner: owner, into: &out) }
            case .arrayLit(let elems):
                for e in elems { scanExprRawSites(e, owner: owner, into: &out) }
            case .dictLit(let entries):
                for entry in entries {
                    scanExprRawSites(entry.key, owner: owner, into: &out)
                    scanExprRawSites(entry.value, owner: owner, into: &out)
                }
            case .tupleLit(let elems):
                for el in elems { scanExprRawSites(el.value, owner: owner, into: &out) }
            case .range(let lo, let hi, _):
                scanExprRawSites(lo, owner: owner, into: &out)
                scanExprRawSites(hi, owner: owner, into: &out)
            case .spread(let inner):
                scanExprRawSites(inner, owner: owner, into: &out)
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i),
                .tryExpr(let i), .tryPropagate(let i):
                scanExprRawSites(i, owner: owner, into: &out)
            case .binary(_, let l, let r):
                scanExprRawSites(l, owner: owner, into: &out)
                scanExprRawSites(r, owner: owner, into: &out)
            case .ifExpr(let c, let t, let e):
                scanExprRawSites(c, owner: owner, into: &out)
                scanBlockRawSites(t, owner: owner, into: &out)
                if let e { scanBlockRawSites(e, owner: owner, into: &out) }
            case .switchExpr(let s, let arms):
                scanExprRawSites(s, owner: owner, into: &out)
                for a in arms { scanBlockRawSites(a.body, owner: owner, into: &out) }
            case .block(let b), .closure(_, let b): scanBlockRawSites(b, owner: owner, into: &out)
            case .doCatch(let b, _, let c):
                scanBlockRawSites(b, owner: owner, into: &out)
                scanBlockRawSites(c, owner: owner, into: &out)
            default: break
        }
    }

    /// Allow-listed external SMT solvers accepted by `verifyExternalSMT` (blocks arbitrary command/flag injection).
    public static let allowedExternalSolvers: Set<String> = ["z3", "bitwuzla", "cvc5"]

    private static func resolveAllowedSolverExecutable(_ solverCommand: String) -> String? {
        let trimmed = solverCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
            !trimmed.hasPrefix("-"),
            !trimmed.contains("\0"),
            !trimmed.contains(" "),
            !trimmed.contains("\t"),
            !trimmed.contains("\n")
        else { return nil }
        let fm = FileManager.default
        if trimmed.contains("/") {
            guard trimmed.hasPrefix("/") else { return nil }
            let resolvedURL = URL(fileURLWithPath: trimmed).resolvingSymlinksInPath().standardizedFileURL
            let baseName = resolvedURL.lastPathComponent
            guard allowedExternalSolvers.contains(baseName),
                fm.isExecutableFile(atPath: resolvedURL.path)
            else { return nil }
            return resolvedURL.path
        }
        guard allowedExternalSolvers.contains(trimmed) else { return nil }
        let searchPaths = (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/opt/homebrew/bin:/usr/bin")
            .split(separator: ":")
            .map(String.init)
        for dir in searchPaths where !dir.isEmpty {
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent(trimmed).path
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private static func countCheckSatCommands(in smtSource: String) -> Int {
        var count = 0
        for rawLine in smtSource.split(separator: "\n", omittingEmptySubsequences: false) {
            let stripped: Substring =
                if let commentIdx = rawLine.firstIndex(of: ";") {
                    rawLine[..<commentIdx]
                } else {
                    rawLine
                }
            var searchRange = stripped.startIndex ..< stripped.endIndex
            while let found = stripped.range(of: "(check-sat)", range: searchRange) {
                count += 1
                searchRange = found.upperBound ..< stripped.endIndex
            }
        }
        return count
    }

    /// Independently verifies exported `.smt2` verification conditions with an allow-listed external SMT solver
    /// (`z3`, `bitwuzla`, `cvc5`). Requires exit status 0, zero stderr errors, and every output line to be `"unsat"`
    /// matching the file's `(check-sat)` count. Returns `(checked, failedFiles)`.
    public static func verifyExternalSMT(
        directory: String,
        solverCommand: String
    ) -> (checked: Int, failed: [String]) {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return (0, []) }
        let smtFiles = files.filter { $0.hasSuffix(".smt2") }.sorted()
        guard let solverPath = resolveAllowedSolverExecutable(solverCommand) else {
            let err =
                "external solver '\(solverCommand)' is not an allowed executable (allowed: \(allowedExternalSolvers.sorted().joined(separator: ", ")))"
            return (smtFiles.count, [err])
        }
        var failed: [String] = []
        for f in smtFiles {
            let full = (directory as NSString).appendingPathComponent(f)
            guard let source = try? String(contentsOfFile: full, encoding: .utf8) else {
                failed.append("\(f): unreadable smt2 file")
                continue
            }
            let expectedChecks = countCheckSatCommands(in: source)
            guard expectedChecks > 0 else {
                failed.append("\(f): contains no (check-sat) command")
                continue
            }
            let res = AlProcess.run(
                solverPath,
                args: [full],
                captureStdout: true,
                captureStderr: true
            )
            let stdoutLines = res.stdout
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let stderrText = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let allUnsat =
                res.status == 0
                && stderrText.isEmpty
                && stdoutLines.count == expectedChecks
                && stdoutLines.allSatisfy { $0 == "unsat" }
            if !allUnsat {
                let summary = res.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                failed.append("\(f): expected \(expectedChecks)x unsat, got: \(summary)")
            }
        }
        return (smtFiles.count, failed)
    }

    private static func digestHex(_ text: String) -> String {
        ContentDigest.sha256Hex(Array(text.utf8))
    }
}

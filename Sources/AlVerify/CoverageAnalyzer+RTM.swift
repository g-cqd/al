internal import AemiJSON
internal import AlCheck
internal import AlParse
internal import Foundation

/// Single traced requirement entry in a DO-178C / ISO 26262 Requirements Traceability Matrix (RTM).
public struct RequirementTraceEntry: Sendable, Equatable, Codable {
    public let requirementID: String
    public let filePath: String
    public let symbol: String
    public let hasSpec: Bool
    public let formallyProven: Bool
    public let tested: Bool
}

/// MC/DC structural complexity + Requirements Traceability Matrix summary across `.al` files.
public struct RTMAndMCDCReport: Sendable, Equatable, Codable {
    public let totalDecisions: Int
    public let totalAtomicConditions: Int
    public let requirements: [RequirementTraceEntry]

    public var satisfiedRequirementsCount: Int {
        requirements.filter { $0.formallyProven && $0.tested }.count
    }

    public func formatText() -> String {
        var lines: [String] = []
        lines.append(
            "=== al MC/DC Structural & Requirements Traceability Matrix (RTM) ==="
        )
        lines.append(
            "  MC/DC points: \(totalDecisions) decisions, \(totalAtomicConditions) atomic conditions (min independent test pairs: \(totalAtomicConditions + 1))"
        )
        if requirements.isEmpty {
            lines.append("  Requirements (@req(...)): 0 tagged symbols found")
        } else {
            for r in requirements {
                let proofMark = r.formallyProven ? "PROVEN" : "UNPROVEN"
                let testMark = r.tested ? "TESTED" : "UNTESTED"
                lines.append("  [\(r.requirementID)] \(r.filePath) :: \(r.symbol)  [\(proofMark) | \(testMark)]")
            }
            lines.append(
                "  RTM Summary: \(satisfiedRequirementsCount)/\(requirements.count) requirements both formally proven AND tested"
            )
        }
        return lines.joined(separator: "\n")
    }

    public func encodeJSON() throws(VerificationIOError) -> String {
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        do {
            return String(decoding: try encoder.encode(self), as: UTF8.self)
        } catch {
            throw VerificationIOError("failed encoding RTM report JSON: \(error)")
        }
    }
}

extension CoverageAnalyzer {
    /// Extracts `@req(ID)` requirement links and computes structural MC/DC decision/condition points.
    public static func analyzeRTMAndMCDC(paths: [String], baseDir: String? = nil) -> RTMAndMCDCReport {
        let baseReport = analyze(paths: paths, baseDir: baseDir)
        var provenSymbolsByFile: [String: Set<String>] = [:]
        var testedSymbolsByFile: [String: Set<String>] = [:]
        for f in baseReport.files {
            provenSymbolsByFile[f.filePath] = Set(f.unprovenPublicSymbols)
            testedSymbolsByFile[f.filePath] = Set(f.untestedPublicSymbols)
        }

        var totalDecisions = 0
        var totalConditions = 0
        var traces: [RequirementTraceEntry] = []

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

            let counts = countMCDC(in: parsed)
            totalDecisions += counts.decisions
            totalConditions += counts.conditions

            let unproven = provenSymbolsByFile[rel] ?? []
            let untested = testedSymbolsByFile[rel] ?? []
            let reqTags = extractReqTags(from: src)
            for tag in reqTags {
                traces.append(
                    RequirementTraceEntry(
                        requirementID: tag.reqID,
                        filePath: rel,
                        symbol: tag.symbol,
                        hasSpec: tag.hasSpec,
                        formallyProven: !unproven.contains(tag.symbol),
                        tested: !untested.contains(tag.symbol)
                    )
                )
            }
        }

        return RTMAndMCDCReport(
            totalDecisions: totalDecisions,
            totalAtomicConditions: totalConditions,
            requirements: traces.sorted { ($0.requirementID, $0.symbol) < ($1.requirementID, $1.symbol) }
        )
    }

    private static func extractReqTags(from src: String) -> [(reqID: String, symbol: String, hasSpec: Bool)] {
        let lines = src.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var pendingReqs: [String] = []
        var currentType: String?
        var out: [(String, String, Bool)] = []

        for (idx, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("pub struct ") || line.hasPrefix("pub linear struct ") || line.hasPrefix("pub enum ") {
                let words = line.split(separator: " ")
                if let typeIdx = words.firstIndex(where: { $0 == "struct" || $0 == "enum" }),
                    typeIdx + 1 < words.count
                {
                    let name = String(words[typeIdx + 1]).trimmingCharacters(in: CharacterSet(charactersIn: "{:<"))
                    currentType = name
                }
            } else if line == "}" {
                currentType = nil
            }
            if line.hasPrefix("///") {
                if let range = line.range(of: "@req(") {
                    let after = line[range.upperBound...]
                    if let close = after.firstIndex(of: ")") {
                        let reqID = String(after[..<close]).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                        if !reqID.isEmpty { pendingReqs.append(reqID) }
                    }
                }
            } else if !pendingReqs.isEmpty, line.contains("fun ") {
                if let funRange = line.range(of: "fun ") {
                    let afterFun = line[funRange.upperBound...]
                    let fnName = String(afterFun.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
                    let qualified = currentType.map { "\($0).\(fnName)" } ?? fnName
                    let lookahead = lines[idx ..< min(lines.count, idx + 4)].joined(separator: " ")
                    let hasSpec = lookahead.contains("spec {")
                    for req in pendingReqs {
                        out.append((req, qualified, hasSpec))
                    }
                    pendingReqs.removeAll()
                }
            } else if !line.isEmpty && !line.hasPrefix("target(") && !line.hasPrefix("@") {
                pendingReqs.removeAll()
            }
        }
        return out
    }

    private static func countMCDC(in module: ModuleFile) -> (decisions: Int, conditions: Int) {
        var d = 0
        var c = 0
        for decl in module.declarations {
            switch decl {
                case .function(let fn) where !fn.isNative: countBlockMCDC(fn.body, d: &d, c: &c)
                case .structDecl(let s): for m in s.methods where !m.isNative { countBlockMCDC(m.body, d: &d, c: &c) }
                case .enumDecl(let e): for m in e.methods where !m.isNative { countBlockMCDC(m.body, d: &d, c: &c) }
                case .actorDecl(let a): for m in a.methods where !m.isNative { countBlockMCDC(m.body, d: &d, c: &c) }
                default: break
            }
        }
        return (d, c)
    }

    private static func countAtomicConditions(_ expr: Expr) -> Int {
        switch expr {
            case .binary(.and, let l, let r), .binary(.or, let l, let r):
                return countAtomicConditions(l) + countAtomicConditions(r)
            case .unary(.not, let inner):
                return countAtomicConditions(inner)
            default:
                return 1
        }
    }

    private static func countBlockMCDC(_ b: BlockExpr, d: inout Int, c: inout Int) {
        for stmt in b.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                    .ghostBind(_, _, let v),
                    .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v), .throwStmt(let v):
                    countExprMCDC(v, d: &d, c: &c)
                case .indexAssign(_, let i, let v):
                    countExprMCDC(i, d: &d, c: &c)
                    countExprMCDC(v, d: &d, c: &c)
                case .returnStmt(let v): if let v { countExprMCDC(v, d: &d, c: &c) }
                case .forRange(let l): countBlockMCDC(l.body, d: &d, c: &c)
                case .forIn(let l): countBlockMCDC(l.body, d: &d, c: &c)
                case .forCond(let l):
                    d += 1
                    c += countAtomicConditions(l.cond)
                    countBlockMCDC(l.body, d: &d, c: &c)
                case .deferStmt(_, _, let db): countBlockMCDC(db, d: &d, c: &c)
                case .breakStmt, .continueStmt: break
            }
        }
        if let t = b.trailingExpr { countExprMCDC(t, d: &d, c: &c) }
    }

    private static func countExprMCDC(_ expr: Expr, d: inout Int, c: inout Int) {
        switch expr {
            case .ifExpr(let cond, let t, let e):
                d += 1
                c += countAtomicConditions(cond)
                countBlockMCDC(t, d: &d, c: &c)
                if let e { countBlockMCDC(e, d: &d, c: &c) }
            case .switchExpr(_, let arms):
                d += max(1, arms.count)
                c += max(1, arms.count)
                for a in arms { countBlockMCDC(a.body, d: &d, c: &c) }
            case .block(let b), .closure(_, let b): countBlockMCDC(b, d: &d, c: &c)
            case .doCatch(let b, _, let catchB):
                countBlockMCDC(b, d: &d, c: &c)
                countBlockMCDC(catchB, d: &d, c: &c)
            default: break
        }
    }
}

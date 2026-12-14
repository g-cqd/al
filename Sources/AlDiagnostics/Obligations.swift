public import AlCheck
internal import AlParse

/// `arcleak` `ObligationCore` rules applied to `al`, backed by pure-`al` `al_cfg_held_exits`.
public enum Obligations {
    public static let ruleNativeHandleLeak = "native-handle-leak"
    public static let ruleUtf8CutDecode = "utf8-cut-then-decode"
    public static let ruleDeadStore = "dead-store"

    private static let rawHandleAcquirers: Set<String> = [
        "socket", "accept", "open", "kqueue", "epoll_create1", "dup", "dup2"
    ]
    private static let rawHandleReleasers: Set<String> = [
        "close", "close_fd"
    ]

    /// Runs obligation & CFG dataflow rules (`native-handle-leak`, `utf8-cut-then-decode`, `dead-store`).
    public static func analyze(
        _ checked: CheckedModule,
        file: String,
        includeDeadStores: Bool = true
    ) -> [Finding] {
        var findings: [Finding] = []
        for (fn, name) in localFunctions(in: checked.module) {
            let cfg = FunctionCFG.build(for: fn)
            findings += checkNativeHandleLeaks(cfg: cfg, name: name, checked: checked, file: file)
            findings += checkUtf8CutThenDecode(fn, name: name, checked: checked, file: file)
            if includeDeadStores {
                findings += checkDeadStores(cfg: cfg, name: name, checked: checked, file: file)
            }
        }
        return findings
    }

    /// Runs ONLY `dead-store` analysis (used by `al deadcode --dead-stores`).
    public static func analyzeDeadStores(_ checked: CheckedModule, file: String) -> [Finding] {
        var findings: [Finding] = []
        for (fn, name) in localFunctions(in: checked.module) {
            let cfg = FunctionCFG.build(for: fn)
            findings += checkDeadStores(cfg: cfg, name: name, checked: checked, file: file)
        }
        return findings
    }

    static func localFunctions(in module: ModuleFile) -> [(FunctionDecl, String)] {
        let local = Array(module.declarations[min(module.localDeclStartIndex, module.declarations.count)...])
        var out: [(FunctionDecl, String)] = []
        for decl in local {
            switch decl {
                case .function(let fn) where !fn.isNative:
                    out.append((fn, fn.name))
                case .structDecl(let s):
                    for m in s.methods where !m.isNative { out.append((m, "\(s.name).\(m.name)")) }
                case .enumDecl(let e):
                    for m in e.methods where !m.isNative { out.append((m, "\(e.name).\(m.name)")) }
                case .actorDecl(let a):
                    for m in a.methods where !m.isNative { out.append((m, "\(a.name).\(m.name)")) }
                default:
                    break
            }
        }
        return out
    }

    // MARK: - Rule 1: `native-handle-leak` (pure-al `al_cfg_held_exits`)

    private static func checkNativeHandleLeaks(
        cfg: FunctionCFG,
        name: String,
        checked: CheckedModule,
        file: String
    ) -> [Finding] {
        let allHandles = collectRawHandles(in: cfg)
        guard !allHandles.isEmpty else { return [] }
        let loc = checked.location(of: CheckDiagnostic(message: "", functionName: name))
        var findings: [Finding] = []
        for windowStart in stride(from: 0, to: allHandles.count, by: 64) {
            let chunk = Array(allHandles[windowStart ..< min(allHandles.count, windowStart + 64)])
            var handleToBit: [String: Int] = [:]
            for (bit, hName) in chunk.enumerated() { handleToBit[hName] = bit }
            var (genMasks, killMasks) = buildHandleMasks(cfg: cfg, map: handleToBit)
            applyNegativeGuardKills(cfg: cfg, map: handleToBit, killMasks: &killMasks)
            let leakedMask = cfg.computeHeldExits(genMasks: genMasks, killMasks: killMasks)
            guard leakedMask != 0 else { continue }
            for (bit, handleName) in chunk.enumerated() where (leakedMask & (UInt64(1) << bit)) != 0 {
                findings.append(
                    Finding(
                        ruleID: ruleNativeHandleLeak,
                        severity: .warning,
                        message: "raw native handle '\(handleName)' in '\(name)' may leak on an exit or error path"
                            + " without being closed or wrapped in a linear struct",
                        file: file,
                        line: loc?.line,
                        column: loc?.column,
                        symbol: name
                    )
                )
            }
        }
        return findings
    }

    private static func collectRawHandles(in cfg: FunctionCFG) -> [String] {
        var seen: Set<String> = []
        return cfg.blocks.flatMap(\.stmts)
            .compactMap { stmt in
                guard let (v, rhs) = boundInit(stmt), isRawHandleAcquisition(rhs), seen.insert(v).inserted else {
                    return nil
                }
                return v
            }
    }

    private static func boundInit(_ stmt: Stmt) -> (String, Expr)? {
        switch stmt {
            case .letBind(let v, _, let rhs), .varBind(let v, _, let rhs): return (v, rhs)
            default: return nil
        }
    }

    private static func buildHandleMasks(cfg: FunctionCFG, map: [String: Int]) -> ([UInt64], [UInt64]) {
        var genMasks = [UInt64](repeating: 0, count: cfg.blocks.count)
        var killMasks = [UInt64](repeating: 0, count: cfg.blocks.count)
        for (bi, bb) in cfg.blocks.enumerated() {
            var gen: UInt64 = 0
            var kill: UInt64 = 0
            for stmt in bb.stmts {
                applyStmtHandleTransfer(stmt, map: map, gen: &gen, kill: &kill)
            }
            if let tail = bb.trailingExpr {
                kill |= transferredHandles(in: tail, map: map)
            }
            gen &= ~kill
            genMasks[bi] = gen
            killMasks[bi] = kill
        }
        return (genMasks, killMasks)
    }

    private static func applyStmtHandleTransfer(
        _ stmt: Stmt,
        map: [String: Int],
        gen: inout UInt64,
        kill: inout UInt64
    ) {
        switch stmt {
            case .letBind(let v, _, let rhs), .varBind(let v, _, let rhs):
                if let bit = map[v], isRawHandleAcquisition(rhs) {
                    gen |= (UInt64(1) << bit)
                } else {
                    kill |= transferredHandles(in: rhs, map: map)
                }
            case .returnStmt(.some(let expr)), .assign(_, _, let expr),
                .memberAssign(_, _, _, let expr), .indexAssign(_, _, let expr):
                kill |= transferredHandles(in: expr, map: map)
            case .expr(let expr):
                kill |= releasedOrTransferredHandles(in: expr, map: map)
            default:
                break
        }
    }

    private static func applyNegativeGuardKills(
        cfg: FunctionCFG,
        map: [String: Int],
        killMasks: inout [UInt64]
    ) {
        for bb in cfg.blocks {
            guard let failedVar = negativeGuardVar(in: bb),
                let bit = map[failedVar],
                let thenBB = bb.successors.first,
                isEarlyExitBlock(cfg.blocks[thenBB])
            else { continue }
            killMasks[thenBB] |= (UInt64(1) << bit)
        }
    }

    private static func isEarlyExitBlock(_ block: FunctionCFG.Block) -> Bool {
        block.stmts.contains { stmt in
            if case .returnStmt = stmt { return true }
            if case .throwStmt = stmt { return true }
            return false
        }
    }

    private static func isRawHandleAcquisition(_ expr: Expr) -> Bool {
        switch expr {
            case .call(.ident(let callee), _, _): return rawHandleAcquirers.contains(callee)
            case .tryExpr(let inner): return isRawHandleAcquisition(inner)
            default: return false
        }
    }

    private static func releasedOrTransferredHandles(in expr: Expr, map: [String: Int]) -> UInt64 {
        var mask: UInt64 = 0
        ExprWalker.visit(expr) { node in
            guard case .call(let callee, _, let args) = node else { return }
            let calleeName = simpleCalleeName(callee)
            let isRelease = rawHandleReleasers.contains(calleeName)
            let isWrapperCtor = calleeName.first?.isUppercase == true
            if isRelease || isWrapperCtor {
                for arg in args { mask |= identMask(in: arg.value, map: map) }
            }
        }
        return mask
    }

    private static func simpleCalleeName(_ callee: Expr) -> String {
        switch callee {
            case .ident(let n): return n
            case .member(_, let m): return m
            default: return ""
        }
    }

    private static func transferredHandles(in expr: Expr, map: [String: Int]) -> UInt64 {
        identMask(in: expr, map: map) | releasedOrTransferredHandles(in: expr, map: map)
    }

    private static func negativeGuardVar(in block: FunctionCFG.Block) -> String? {
        guard case .expr(let cond) = block.stmts.last,
            case .binary(let op, .ident(let name), .intLit(0)) = cond,
            op == .lt || op == .le
        else { return nil }
        return name
    }

    // MARK: - Rule 2: `utf8-cut-then-decode` (`arcleak` `DecodeCutRule`)

    private static func checkUtf8CutThenDecode(
        _ fn: FunctionDecl,
        name: String,
        checked: CheckedModule,
        file: String
    ) -> [Finding] {
        var alignedVars: Set<String> = []
        var slicedVars: Set<String> = []
        var violated = false
        for stmt in fn.body.statements {
            switch stmt {
                case .letBind(let v, _, let rhs), .varBind(let v, _, let rhs):
                    if isBoundaryAligned(rhs) {
                        alignedVars.insert(v)
                    } else if isUnalignedSlice(rhs, alignedVars: alignedVars) {
                        slicedVars.insert(v)
                    }
                    if callsUtf8DecodeOnUnaligned(rhs, slicedVars: slicedVars, alignedVars: alignedVars) {
                        violated = true
                    }
                case .expr(let e), .returnStmt(.some(let e)):
                    if callsUtf8DecodeOnUnaligned(e, slicedVars: slicedVars, alignedVars: alignedVars) {
                        violated = true
                    }
                default:
                    break
            }
        }
        if let tail = fn.body.trailingExpr,
            callsUtf8DecodeOnUnaligned(tail, slicedVars: slicedVars, alignedVars: alignedVars)
        {
            violated = true
        }
        guard violated else { return [] }
        let loc = checked.location(of: CheckDiagnostic(message: "", functionName: name))
        let msg =
            "byte slice cut at an unaligned offset is passed to UTF-8 validation/decoding in '\(name)';"
            + " align with Utf8.prefix_at_boundary first"
        return [
            Finding(
                ruleID: ruleUtf8CutDecode,
                severity: .warning,
                message: msg,
                file: file,
                line: loc?.line,
                column: loc?.column,
                symbol: name
            )
        ]
    }

    private static func isBoundaryAligned(_ expr: Expr) -> Bool {
        if case .call(.member(.ident(let base), let method), _, _) = expr,
            base == "UTF8" || base == "Utf8",
            method == "prefixAtBoundary" || method == "prefix_at_boundary"
        {
            return true
        }
        return false
    }

    private static func isUnalignedSlice(_ expr: Expr, alignedVars: Set<String>) -> Bool {
        switch expr {
            case .slice(_, _, let hi, _):
                if let hi, case .ident(let v) = hi, alignedVars.contains(v) { return false }
                return hi != nil
            case .index(_, .range(_, let hi, _)):
                if case .ident(let v) = hi, alignedVars.contains(v) { return false }
                return true
            default:
                return false
        }
    }

    private static func callsUtf8DecodeOnUnaligned(
        _ expr: Expr,
        slicedVars: Set<String>,
        alignedVars: Set<String>
    ) -> Bool {
        var bad = false
        ExprWalker.visit(expr) { node in
            guard case .call(.member(.ident(let base), let method), _, let args) = node,
                base == "UTF8" || base == "Utf8",
                method == "isValid" || method == "is_valid"
            else { return }
            for arg in args {
                if isUnalignedSlice(arg.value, alignedVars: alignedVars) { bad = true }
                if case .ident(let v) = arg.value, slicedVars.contains(v) { bad = true }
            }
        }
        return bad
    }

    static func identMask(in expr: Expr, map: [String: Int]) -> UInt64 {
        var mask: UInt64 = 0
        ExprWalker.visit(expr) { node in
            if case .ident(let n) = node, let bit = map[n] {
                mask |= (UInt64(1) << bit)
            }
        }
        return mask
    }
}

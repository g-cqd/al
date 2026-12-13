internal import AlCheck
internal import AlParse

extension Obligations {
    /// Intra-procedural `dead-store` analysis powered by pure-`al` `al_cfg_liveness`.
    static func checkDeadStores(
        cfg: FunctionCFG,
        name: String,
        checked: CheckedModule,
        file: String
    ) -> [Finding] {
        let varToBit = collectMutableScalars(in: cfg)
        guard !varToBit.isEmpty else { return [] }
        let (useMasks, defMasks) = buildLivenessMasks(cfg: cfg, map: varToBit)
        let (_, liveOut) = cfg.computeLiveness(useMasks: useMasks, defMasks: defMasks)
        var reportedVars: Set<String> = []
        var findings: [Finding] = []
        let loc = checked.location(of: CheckDiagnostic(message: "", functionName: name))

        for (bi, bb) in cfg.blocks.enumerated() {
            var live = liveOut[bi]
            if let tail = bb.trailingExpr {
                live |= identMask(in: tail, map: varToBit)
            }
            for stmt in bb.stmts.reversed() {
                if let deadVar = stepBackwardLiveness(stmt, map: varToBit, live: &live),
                    reportedVars.insert(deadVar).inserted
                {
                    findings.append(
                        Finding(
                            ruleID: ruleDeadStore,
                            severity: .warning,
                            message: "dead store to '\(deadVar)' in '\(name)': written value is never read",
                            file: file,
                            line: loc?.line,
                            column: loc?.column,
                            symbol: "\(name).\(deadVar)"
                        )
                    )
                }
            }
        }
        return findings
    }

    private static func collectMutableScalars(in cfg: FunctionCFG) -> [String: Int] {
        var varToBit: [String: Int] = [:]
        for bb in cfg.blocks {
            for stmt in bb.stmts {
                guard case .varBind(let v, let ty, _) = stmt,
                    !v.hasPrefix("_"),
                    varToBit[v] == nil,
                    varToBit.count < 64
                else { continue }
                if let ty, case .named(let tname, _) = ty, tname == "Span" { continue }
                varToBit[v] = varToBit.count
            }
        }
        return varToBit
    }

    private static func buildLivenessMasks(cfg: FunctionCFG, map: [String: Int]) -> ([UInt64], [UInt64]) {
        var useMasks = [UInt64](repeating: 0, count: cfg.blocks.count)
        var defMasks = [UInt64](repeating: 0, count: cfg.blocks.count)
        for (bi, bb) in cfg.blocks.enumerated() {
            var u: UInt64 = 0
            var d: UInt64 = 0
            for stmt in bb.stmts {
                accumulateStmtUseDef(stmt, map: map, use: &u, def: &d)
            }
            if let tail = bb.trailingExpr {
                u |= identMask(in: tail, map: map) & ~d
            }
            useMasks[bi] = u
            defMasks[bi] = d
        }
        return (useMasks, defMasks)
    }

    private static func accumulateStmtUseDef(
        _ stmt: Stmt,
        map: [String: Int],
        use: inout UInt64,
        def: inout UInt64
    ) {
        switch stmt {
            case .varBind(let v, _, let rhs):
                use |= identMask(in: rhs, map: map) & ~def
                if let bit = map[v] { def |= (UInt64(1) << bit) }
            case .assign(let v, let op, let rhs):
                if op != .set, let bit = map[v] { use |= (UInt64(1) << bit) & ~def }
                use |= identMask(in: rhs, map: map) & ~def
                if let bit = map[v] { def |= (UInt64(1) << bit) }
            case .letBind(_, _, let rhs), .asyncLetBind(_, _, let rhs),
                .expr(let rhs), .returnStmt(.some(let rhs)):
                use |= identMask(in: rhs, map: map) & ~def
            case .memberAssign(let t, _, _, let rhs):
                if let bit = map[t] { use |= (UInt64(1) << bit) & ~def }
                use |= identMask(in: rhs, map: map) & ~def
            case .indexAssign(let t, let idx, let rhs):
                if let bit = map[t] { use |= (UInt64(1) << bit) & ~def }
                use |= (identMask(in: idx, map: map) | identMask(in: rhs, map: map)) & ~def
            default:
                break
        }
    }

    private static func stepBackwardLiveness(
        _ stmt: Stmt,
        map: [String: Int],
        live: inout UInt64
    ) -> String? {
        switch stmt {
            case .assign(let v, let op, let rhs):
                var dead: String?
                if let bit = map[v] {
                    let mask = UInt64(1) << bit
                    if (live & mask) == 0 { dead = v }
                    if op == .set { live &= ~mask } else { live |= mask }
                }
                live |= identMask(in: rhs, map: map)
                return dead
            case .varBind(let v, _, let rhs):
                if let bit = map[v] { live &= ~(UInt64(1) << bit) }
                live |= identMask(in: rhs, map: map)
                return nil
            case .letBind(_, _, let rhs), .asyncLetBind(_, _, let rhs),
                .expr(let rhs), .returnStmt(.some(let rhs)):
                live |= identMask(in: rhs, map: map)
                return nil
            case .memberAssign(let t, _, _, let rhs):
                if let bit = map[t] { live |= (UInt64(1) << bit) }
                live |= identMask(in: rhs, map: map)
                return nil
            case .indexAssign(let t, let idx, let rhs):
                if let bit = map[t] { live |= (UInt64(1) << bit) }
                live |= identMask(in: idx, map: map) | identMask(in: rhs, map: map)
                return nil
            default:
                return nil
        }
    }
}

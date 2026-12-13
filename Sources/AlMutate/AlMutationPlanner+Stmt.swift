internal import AlParse

/// Statement- and block-level AST mutators for `AlMutationPlanner`.
extension AlMutationPlanner {
    struct BlockMutant {
        let rule: AlMutateRule
        let path: String
        let orig: String
        let repl: String
        let desc: String
        let body: BlockExpr
    }

    static func mutateBlock(
        _ block: BlockExpr,
        pathPrefix: String,
        options: AlPlanOptions,
        limit: Int
    ) -> ([BlockMutant], Int) {
        guard limit > 0 else { return ([], 0) }
        var out: [BlockMutant] = []
        var pruned = 0

        if let trailing = block.trailingExpr {
            let (eMuts, ePruned) = mutateExpr(trailing, path: "\(pathPrefix).trail", options: options, limit: limit)
            pruned += ePruned
            for m in eMuts {
                out.append(
                    BlockMutant(
                        rule: m.rule,
                        path: m.path,
                        orig: m.orig,
                        repl: m.repl,
                        desc: m.desc,
                        body: BlockExpr(statements: block.statements, trailingExpr: m.expr)
                    )
                )
                if out.count >= limit { return (out, pruned) }
            }
        }

        for (idx, stmt) in block.statements.enumerated() where out.count < limit {
            let (sMuts, sPruned) = mutateStmt(
                stmt,
                index: idx,
                in: block,
                pathPrefix: "\(pathPrefix).s[\(idx)]",
                options: options,
                limit: limit - out.count
            )
            pruned += sPruned
            out.append(contentsOf: sMuts)
        }
        return (out, pruned)
    }

    private static func mutateStmt(
        _ stmt: Stmt,
        index idx: Int,
        in block: BlockExpr,
        pathPrefix: String,
        options: AlPlanOptions,
        limit: Int
    ) -> ([BlockMutant], Int) {
        switch stmt {
            case .letBind(let name, let ty, let val):
                return valueMutants(val, "\(pathPrefix).val", "let \(name): ", options, limit) {
                    replacing(block, at: idx, with: .letBind(name: name, type: ty, value: $0))
                }
            case .varBind(let name, let ty, let val):
                return valueMutants(val, "\(pathPrefix).val", "var \(name): ", options, limit) {
                    replacing(block, at: idx, with: .varBind(name: name, type: ty, value: $0))
                }
            case .assign(let target, let op, let val):
                return valueMutants(val, "\(pathPrefix).rhs", "\(target) = ", options, limit) {
                    replacing(block, at: idx, with: .assign(target: target, op: op, value: $0))
                }
            case .returnStmt(let val?):
                return valueMutants(val, "\(pathPrefix).ret", "return: ", options, limit) {
                    replacing(block, at: idx, with: .returnStmt($0))
                }
            case .deferStmt where options.allows(.removeDefer):
                var stmts = block.statements
                stmts.remove(at: idx)
                let m = BlockMutant(
                    rule: .removeDefer,
                    path: pathPrefix,
                    orig: "defer",
                    repl: "(removed)",
                    desc: "remove defer statement",
                    body: BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                )
                return ([m], 0)
            case .memberAssign, .indexAssign, .asyncLetBind, .expr:
                return mutateEffectStmt(
                    stmt,
                    index: idx,
                    in: block,
                    pathPrefix: pathPrefix,
                    options: options,
                    limit: limit
                )
            case .forRange, .forCond, .forIn:
                return mutateLoopStmt(
                    stmt,
                    index: idx,
                    in: block,
                    pathPrefix: pathPrefix,
                    options: options,
                    limit: limit
                )
            default:
                return ([], 0)
        }
    }

    /// Field and element writes, `async let`, and expression statements (calls, `if` statements, …).
    private static func mutateEffectStmt(
        _ stmt: Stmt,
        index idx: Int,
        in block: BlockExpr,
        pathPrefix: String,
        options: AlPlanOptions,
        limit: Int
    ) -> ([BlockMutant], Int) {
        switch stmt {
            case .memberAssign(let target, let field, let op, let val):
                return mapExprMutants(
                    val,
                    path: "\(pathPrefix).rhs",
                    prefix: "\(target).\(field) = ",
                    options: options,
                    limit: limit
                ) {
                    replacing(block, at: idx, with: .memberAssign(target: target, field: field, op: op, value: $0))
                }
            case .indexAssign(let target, let index, let val):
                let (onIndex, ip) = mapExprMutants(
                    index,
                    path: "\(pathPrefix).idx",
                    prefix: "\(target)[…]: ",
                    options: options,
                    limit: limit
                ) {
                    replacing(block, at: idx, with: .indexAssign(target: target, index: $0, value: val))
                }
                let (onValue, vp) = mapExprMutants(
                    val,
                    path: "\(pathPrefix).rhs",
                    prefix: "\(target)[…] = ",
                    options: options,
                    limit: limit - onIndex.count
                ) {
                    replacing(block, at: idx, with: .indexAssign(target: target, index: index, value: $0))
                }
                return (onIndex + onValue, ip + vp)
            case .asyncLetBind(let name, let ty, let val):
                return mapExprMutants(
                    val,
                    path: "\(pathPrefix).val",
                    prefix: "async let \(name): ",
                    options: options,
                    limit: limit
                ) {
                    replacing(block, at: idx, with: .asyncLetBind(name: name, type: ty, value: $0))
                }
            case .expr(let e):
                return mapExprMutants(e, path: "\(pathPrefix).x", prefix: "", options: options, limit: limit) {
                    replacing(block, at: idx, with: .expr($0))
                }
            default:
                return ([], 0)
        }
    }

    private static func valueMutants(
        _ expr: Expr,
        _ path: String,
        _ prefix: String,
        _ options: AlPlanOptions,
        _ limit: Int,
        rebuild: (Expr) -> BlockExpr
    ) -> ([BlockMutant], Int) {
        mapExprMutants(expr, path: path, prefix: prefix, options: options, limit: limit, rebuild: rebuild)
    }

    static func replacing(_ block: BlockExpr, at idx: Int, with stmt: Stmt) -> BlockExpr {
        var stmts = block.statements
        stmts[idx] = stmt
        return BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
    }

    private static func mutateLoopStmt(
        _ stmt: Stmt,
        index idx: Int,
        in block: BlockExpr,
        pathPrefix p: String,
        options: AlPlanOptions,
        limit: Int
    ) -> ([BlockMutant], Int) {
        var out: [BlockMutant] = []
        var pruned = 0
        let add: (([BlockMutant], Int)) -> Void = { result in
            out += result.0
            pruned += result.1
        }
        switch stmt {
            case .forRange(let l):
                add(mutateForRange(l, index: idx, in: block, pathPrefix: p, options: options, limit: limit))
            case .forCond(let l):
                let rebuild: (Expr, BlockExpr) -> BlockExpr = { cond, body in
                    replacing(
                        block,
                        at: idx,
                        with: .forCond(ForCondStmt(cond: cond, invariant: l.invariant, limit: l.limit, body: body))
                    )
                }
                add(
                    mapExprMutants(l.cond, path: "\(p).cond", prefix: "for cond: ", options: options, limit: limit) {
                        rebuild($0, l.body)
                    }
                )
                add(
                    mapBlockMutants(l.body, prefix: "\(p).body", options: options, limit: limit - out.count) {
                        rebuild(l.cond, $0)
                    }
                )
            case .forIn(let l):
                add(
                    mapBlockMutants(l.body, prefix: "\(p).body", options: options, limit: limit) {
                        let loop = ForInStmt(
                            binding: l.binding,
                            collection: l.collection,
                            invariant: l.invariant,
                            limit: l.limit,
                            body: $0
                        )
                        return replacing(block, at: idx, with: .forIn(loop))
                    }
                )
            default:
                break
        }
        return (out, pruned)
    }

    private static func mutateForRange(
        _ l: ForRangeStmt,
        index idx: Int,
        in block: BlockExpr,
        pathPrefix p: String,
        options: AlPlanOptions,
        limit: Int
    ) -> ([BlockMutant], Int) {
        var out: [BlockMutant] = []
        var pruned = 0
        let add: (([BlockMutant], Int)) -> Void = { result in
            out += result.0
            pruned += result.1
        }
        let rebuild: (Expr, Expr, Bool, BlockExpr) -> BlockExpr = { lo, hi, inc, body in
            let loop = ForRangeStmt(
                binding: l.binding,
                start: lo,
                end: hi,
                inclusive: inc,
                invariant: l.invariant,
                limit: l.limit,
                body: body
            )
            return replacing(block, at: idx, with: .forRange(loop))
        }
        if options.allows(.replaceRange) {
            out.append(
                BlockMutant(
                    rule: .replaceRange,
                    path: "\(p).range",
                    orig: l.inclusive ? "..=" : "..",
                    repl: l.inclusive ? ".." : "..=",
                    desc: l.inclusive ? "replace '..=' with '..'" : "replace '..' with '..='",
                    body: rebuild(l.start, l.end, !l.inclusive, l.body)
                )
            )
        }
        add(
            mapExprMutants(
                l.start,
                path: "\(p).lo",
                prefix: "for start: ",
                options: options,
                limit: limit - out.count
            ) { rebuild($0, l.end, l.inclusive, l.body) }
        )
        add(
            mapExprMutants(
                l.end,
                path: "\(p).hi",
                prefix: "for end: ",
                options: options,
                limit: limit - out.count
            ) { rebuild(l.start, $0, l.inclusive, l.body) }
        )
        add(
            mapBlockMutants(l.body, prefix: "\(p).body", options: options, limit: limit - out.count) {
                rebuild(l.start, l.end, l.inclusive, $0)
            }
        )
        return (out, pruned)
    }

    /// Mutants of a nested block (a loop body), each rebuilt into the enclosing block.
    private static func mapBlockMutants(
        _ body: BlockExpr,
        prefix: String,
        options: AlPlanOptions,
        limit: Int,
        rebuild: (BlockExpr) -> BlockExpr
    ) -> ([BlockMutant], Int) {
        guard limit > 0 else { return ([], 0) }
        let (muts, pruned) = mutateBlock(body, pathPrefix: prefix, options: options, limit: limit)
        let mapped = muts.map {
            BlockMutant(
                rule: $0.rule,
                path: $0.path,
                orig: $0.orig,
                repl: $0.repl,
                desc: $0.desc,
                body: rebuild($0.body)
            )
        }
        return (mapped, pruned)
    }

    private static func mapExprMutants(
        _ expr: Expr,
        path: String,
        prefix: String,
        options: AlPlanOptions,
        limit: Int,
        rebuild: (Expr) -> BlockExpr
    ) -> ([BlockMutant], Int) {
        let (eMuts, ep) = mutateExpr(expr, path: path, options: options, limit: limit)
        let mapped = eMuts.map { m in
            BlockMutant(
                rule: m.rule,
                path: m.path,
                orig: m.orig,
                repl: m.repl,
                desc: "\(prefix)\(m.desc)",
                body: rebuild(m.expr)
            )
        }
        return (mapped, ep)
    }
}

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
                return mapExprMutants(
                    val,
                    path: "\(pathPrefix).val",
                    prefix: "let \(name): ",
                    options: options,
                    limit: limit
                ) {
                    var stmts = block.statements
                    stmts[idx] = .letBind(name: name, type: ty, value: $0)
                    return BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                }
            case .varBind(let name, let ty, let val):
                return mapExprMutants(
                    val,
                    path: "\(pathPrefix).val",
                    prefix: "var \(name): ",
                    options: options,
                    limit: limit
                ) {
                    var stmts = block.statements
                    stmts[idx] = .varBind(name: name, type: ty, value: $0)
                    return BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                }
            case .assign(let target, let op, let val):
                return mapExprMutants(
                    val,
                    path: "\(pathPrefix).rhs",
                    prefix: "\(target) = ",
                    options: options,
                    limit: limit
                ) {
                    var stmts = block.statements
                    stmts[idx] = .assign(target: target, op: op, value: $0)
                    return BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                }
            case .returnStmt(let val?):
                return mapExprMutants(
                    val,
                    path: "\(pathPrefix).ret",
                    prefix: "return: ",
                    options: options,
                    limit: limit
                ) {
                    var stmts = block.statements
                    stmts[idx] = .returnStmt($0)
                    return BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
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
            case .forRange, .forCond:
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

    private static func mutateLoopStmt(
        _ stmt: Stmt,
        index idx: Int,
        in block: BlockExpr,
        pathPrefix: String,
        options: AlPlanOptions,
        limit: Int
    ) -> ([BlockMutant], Int) {
        switch stmt {
            case .forRange(let loop) where options.allows(.replaceRange):
                var stmts = block.statements
                stmts[idx] = .forRange(
                    ForRangeStmt(
                        binding: loop.binding,
                        start: loop.start,
                        end: loop.end,
                        inclusive: !loop.inclusive,
                        invariant: loop.invariant,
                        limit: loop.limit,
                        body: loop.body
                    )
                )
                let m = BlockMutant(
                    rule: .replaceRange,
                    path: "\(pathPrefix).range",
                    orig: loop.inclusive ? "..=" : "..",
                    repl: loop.inclusive ? ".." : "..=",
                    desc: loop.inclusive ? "replace '..=' with '..'" : "replace '..' with '..='",
                    body: BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                )
                return ([m], 0)
            case .forCond(let loop):
                return mapExprMutants(
                    loop.cond,
                    path: "\(pathPrefix).cond",
                    prefix: "for cond: ",
                    options: options,
                    limit: limit
                ) {
                    var stmts = block.statements
                    stmts[idx] = .forCond(
                        ForCondStmt(cond: $0, invariant: loop.invariant, limit: loop.limit, body: loop.body)
                    )
                    return BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                }
            default:
                return ([], 0)
        }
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

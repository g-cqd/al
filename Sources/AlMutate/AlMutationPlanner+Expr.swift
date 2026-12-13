internal import AlParse

/// Expression AST mutators & Litmus static cross-operator subsumption for `AlMutationPlanner`.
extension AlMutationPlanner {
    struct ExprMutant {
        let rule: AlMutateRule
        let path: String
        let orig: String
        let repl: String
        let desc: String
        let expr: Expr
    }

    struct ExprContext {
        let options: AlPlanOptions
        let limit: Int
        var pruned: Int = 0
        var out: [ExprMutant] = []

        var remaining: Int { max(0, limit - out.count) }
    }

    private struct BinaryOpMutation {
        let rule: AlMutateRule
        let alt: BinaryOp
        let origSym: String
        let replSym: String
    }

    static func mutateExpr(
        _ expr: Expr,
        path: String,
        options: AlPlanOptions,
        limit: Int
    ) -> ([ExprMutant], Int) {
        guard limit > 0 else { return ([], 0) }
        var ctx = ExprContext(options: options, limit: limit)
        collectExprMutants(expr, path: path, into: &ctx)
        return (ctx.out, ctx.pruned)
    }

    private static func collectExprMutants(_ expr: Expr, path: String, into ctx: inout ExprContext) {
        switch expr {
            case .binary(let op, let lhs, let rhs):
                mutateBinary(op: op, lhs: lhs, rhs: rhs, path: path, into: &ctx)
            case .unary(.not, let inner):
                mutateUnaryNot(inner: inner, path: path, into: &ctx)
            case .unary(.neg, let inner) where ctx.options.allows(.removeUnaryMinus):
                ctx.out.append(
                    ExprMutant(
                        rule: .removeUnaryMinus,
                        path: path,
                        orig: "-",
                        repl: "(removed)",
                        desc: "remove unary '-'",
                        expr: inner
                    )
                )
            case .boolLit(let b) where ctx.options.allows(.flipBoolean):
                ctx.out.append(
                    ExprMutant(
                        rule: .flipBoolean,
                        path: path,
                        orig: b ? "true" : "false",
                        repl: b ? "false" : "true",
                        desc: "bool \(b) -> \(!b)",
                        expr: .boolLit(!b)
                    )
                )
            case .intLit(let n) where n < Int64.max && ctx.options.allows(.returnBoundary):
                ctx.out.append(
                    ExprMutant(
                        rule: .returnBoundary,
                        path: path,
                        orig: "\(n)",
                        repl: "\(n + 1)",
                        desc: "const \(n) -> \(n + 1)",
                        expr: .intLit(n + 1)
                    )
                )
            case .ifExpr(let cond, let thenB, let elseB):
                mutateIf(cond: cond, thenB: thenB, elseB: elseB, path: path, into: &ctx)
            case .call(.member(.ident("ConstantTime"), let m), _, let args)
            where (m == "select_u32" || m == "select_u64") && args.count >= 3
                && ctx.options.allows(.replaceConstantTimeSelect):
                let branchy = Expr.ifExpr(
                    cond: args[0].value,
                    thenBranch: BlockExpr(statements: [], trailingExpr: args[1].value),
                    elseBranch: BlockExpr(statements: [], trailingExpr: args[2].value)
                )
                ctx.out.append(
                    ExprMutant(
                        rule: .replaceConstantTimeSelect,
                        path: path,
                        orig: "ConstantTime.\(m)",
                        repl: "if/else",
                        desc: "replace ConstantTime.\(m) with branching if/else",
                        expr: branchy
                    )
                )
            default:
                break
        }
        // Binary operands and `!` operands are already visited by their node mutators.
        if case .binary = expr { return }
        if case .unary(.not, _) = expr { return }
        descendChildren(expr, path: path, into: &ctx)
    }

    private static func mutateUnaryNot(inner: Expr, path: String, into ctx: inout ExprContext) {
        if ctx.options.allows(.removeNegation) {
            ctx.out.append(
                ExprMutant(
                    rule: .removeNegation,
                    path: path,
                    orig: "!",
                    repl: "(removed)",
                    desc: "remove '!' negation",
                    expr: inner
                )
            )
            // Litmus static subsumption: `!(a < b)` removing `!` subsumes flipping `<` to `>=`.
            if ctx.options.subsumption == .minimal, case .binary(let bop, _, _) = inner, isRelationalOp(bop) {
                ctx.pruned += 1
                return
            }
        }
        if ctx.remaining > 0 {
            let (iMuts, ip) = mutateExpr(inner, path: "\(path).u", options: ctx.options, limit: ctx.remaining)
            ctx.pruned += ip
            for m in iMuts {
                ctx.out.append(
                    ExprMutant(
                        rule: m.rule,
                        path: m.path,
                        orig: m.orig,
                        repl: m.repl,
                        desc: m.desc,
                        expr: .unary(.not, m.expr)
                    )
                )
            }
        }
    }

    private static func mutateBinary(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        path: String,
        into ctx: inout ExprContext
    ) {
        if let bm = mutatedBinaryOp(op), ctx.options.allows(bm.rule) {
            ctx.out.append(
                ExprMutant(
                    rule: bm.rule,
                    path: path,
                    orig: bm.origSym,
                    repl: bm.replSym,
                    desc: "\(bm.origSym) -> \(bm.replSym)",
                    expr: .binary(bm.alt, lhs, rhs)
                )
            )
        }
        if let wm = wrappingToCheckedOp(op), ctx.options.allows(.replaceWrappingArithmetic), ctx.remaining > 0 {
            ctx.out.append(
                ExprMutant(
                    rule: .replaceWrappingArithmetic,
                    path: "\(path).wrap",
                    orig: wm.origSym,
                    repl: wm.replSym,
                    desc: "\(wm.origSym) -> \(wm.replSym)",
                    expr: .binary(wm.alt, lhs, rhs)
                )
            )
        }
        let skipBoolRhs: Bool
        if ctx.options.subsumption == .minimal, op == .eq || op == .ne, case .boolLit = rhs {
            skipBoolRhs = true
            ctx.pruned += 1
        } else {
            skipBoolRhs = false
        }
        if ctx.remaining > 0 {
            let (lMuts, lp) = mutateExpr(lhs, path: "\(path).l", options: ctx.options, limit: ctx.remaining)
            ctx.pruned += lp
            for m in lMuts {
                ctx.out.append(
                    ExprMutant(
                        rule: m.rule,
                        path: m.path,
                        orig: m.orig,
                        repl: m.repl,
                        desc: m.desc,
                        expr: .binary(op, m.expr, rhs)
                    )
                )
            }
        }
        if !skipBoolRhs, ctx.remaining > 0 {
            let (rMuts, rp) = mutateExpr(rhs, path: "\(path).r", options: ctx.options, limit: ctx.remaining)
            ctx.pruned += rp
            for m in rMuts {
                ctx.out.append(
                    ExprMutant(
                        rule: m.rule,
                        path: m.path,
                        orig: m.orig,
                        repl: m.repl,
                        desc: m.desc,
                        expr: .binary(op, lhs, m.expr)
                    )
                )
            }
        }
    }

    private static func mutateIf(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        path: String,
        into ctx: inout ExprContext
    ) {
        if let elseB, ctx.options.allows(.swapTernary) {
            ctx.out.append(
                ExprMutant(
                    rule: .swapTernary,
                    path: path,
                    orig: "if/else",
                    repl: "else/if",
                    desc: "swap if/else branches",
                    expr: .ifExpr(cond: cond, thenBranch: elseB, elseBranch: thenB)
                )
            )
            if ctx.options.subsumption == .minimal {
                ctx.pruned += 1
            } else if ctx.remaining > 0, ctx.options.allows(.negateCondition) {
                ctx.out.append(
                    ExprMutant(
                        rule: .negateCondition,
                        path: "\(path).neg",
                        orig: "if",
                        repl: "if !",
                        desc: "negate if condition",
                        expr: .ifExpr(cond: .unary(.not, cond), thenBranch: thenB, elseBranch: elseB)
                    )
                )
            }
        } else if ctx.options.allows(.negateCondition) {
            ctx.out.append(
                ExprMutant(
                    rule: .negateCondition,
                    path: "\(path).neg",
                    orig: "if",
                    repl: "if !",
                    desc: "negate if condition",
                    expr: .ifExpr(cond: .unary(.not, cond), thenBranch: thenB, elseBranch: elseB)
                )
            )
        }
        if ctx.remaining > 0 {
            let (cMuts, cp) = mutateExpr(cond, path: "\(path).c", options: ctx.options, limit: ctx.remaining)
            ctx.pruned += cp
            for m in cMuts {
                ctx.out.append(
                    ExprMutant(
                        rule: m.rule,
                        path: m.path,
                        orig: m.orig,
                        repl: m.repl,
                        desc: m.desc,
                        expr: .ifExpr(cond: m.expr, thenBranch: thenB, elseBranch: elseB)
                    )
                )
            }
        }
    }

    private static func isRelationalOp(_ op: BinaryOp) -> Bool {
        switch op {
            case .lt, .le, .gt, .ge, .eq, .ne: return true
            default: return false
        }
    }

    private static func wrappingToCheckedOp(_ op: BinaryOp) -> BinaryOpMutation? {
        switch op {
            case .addWrap:
                return BinaryOpMutation(rule: .replaceWrappingArithmetic, alt: .add, origSym: "+%", replSym: "+")
            case .subWrap:
                return BinaryOpMutation(rule: .replaceWrappingArithmetic, alt: .sub, origSym: "-%", replSym: "-")
            case .mulWrap:
                return BinaryOpMutation(rule: .replaceWrappingArithmetic, alt: .mul, origSym: "*%", replSym: "*")
            default: return nil
        }
    }

    private static func mutatedBinaryOp(_ op: BinaryOp) -> BinaryOpMutation? {
        switch op {
            case .add: return BinaryOpMutation(rule: .replaceArithmetic, alt: .sub, origSym: "+", replSym: "-")
            case .sub: return BinaryOpMutation(rule: .replaceArithmetic, alt: .add, origSym: "-", replSym: "+")
            case .addWrap:
                return BinaryOpMutation(rule: .replaceArithmetic, alt: .subWrap, origSym: "+%", replSym: "-%")
            case .subWrap:
                return BinaryOpMutation(rule: .replaceArithmetic, alt: .addWrap, origSym: "-%", replSym: "+%")
            case .mul: return BinaryOpMutation(rule: .replaceArithmetic, alt: .add, origSym: "*", replSym: "+")
            case .mulWrap:
                return BinaryOpMutation(rule: .replaceArithmetic, alt: .addWrap, origSym: "*%", replSym: "+%")
            case .and: return BinaryOpMutation(rule: .replaceLogical, alt: .or, origSym: "&&", replSym: "||")
            case .or: return BinaryOpMutation(rule: .replaceLogical, alt: .and, origSym: "||", replSym: "&&")
            case .bitXor: return BinaryOpMutation(rule: .replaceBitwise, alt: .bitAnd, origSym: "^", replSym: "&")
            case .bitOr: return BinaryOpMutation(rule: .replaceBitwise, alt: .bitAnd, origSym: "|", replSym: "&")
            case .bitAnd: return BinaryOpMutation(rule: .replaceBitwise, alt: .bitOr, origSym: "&", replSym: "|")
            case .shl: return BinaryOpMutation(rule: .replaceBitwise, alt: .shr, origSym: "<<", replSym: ">>")
            case .shr: return BinaryOpMutation(rule: .replaceBitwise, alt: .shl, origSym: ">>", replSym: "<<")
            case .lt: return BinaryOpMutation(rule: .replaceRelational, alt: .le, origSym: "<", replSym: "<=")
            case .gt: return BinaryOpMutation(rule: .replaceRelational, alt: .ge, origSym: ">", replSym: ">=")
            case .le: return BinaryOpMutation(rule: .replaceRelational, alt: .lt, origSym: "<=", replSym: "<")
            case .ge: return BinaryOpMutation(rule: .replaceRelational, alt: .gt, origSym: ">=", replSym: ">")
            case .eq: return BinaryOpMutation(rule: .replaceRelational, alt: .ne, origSym: "==", replSym: "!=")
            case .ne: return BinaryOpMutation(rule: .replaceRelational, alt: .eq, origSym: "!=", replSym: "==")
            default: return nil
        }
    }
}

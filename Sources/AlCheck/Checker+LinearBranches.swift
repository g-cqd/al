internal import AlParse

/// Linear-value consistency across `if` / `switch` branches.
///
/// Every branch starts from the same linear state. Branches that always leave (`return`, `throw`, `break`,
/// `continue`) are checked at their exit and take no part in the join. All branches that fall through, plus
/// the implicit empty branch of an `if` without `else` or a non-exhaustive integer `switch`, must consume
/// exactly the same linear values; the join continues with that common state.
extension Checker {
    struct BranchOutcome {
        let fallsThrough: Bool
        let unconsumed: Set<String>
        let consumed: Set<String>
        let type: AlType
    }

    static func checkBranches(
        _ blocks: [BlockExpr],
        hasImplicitEmptyBranch: Bool,
        construct: String,
        ctx: inout FunctionContext
    ) -> [BranchOutcome] {
        let savedUnconsumed = ctx.unconsumedLinear
        let savedConsumed = ctx.consumedLinear
        let savedCopyable = ctx.consumedCopyable
        var copyableAfter = savedCopyable
        var outcomes: [BranchOutcome] = []
        for block in blocks {
            ctx.unconsumedLinear = savedUnconsumed
            ctx.consumedLinear = savedConsumed
            ctx.consumedCopyable = savedCopyable
            let ty = checkBlock(block, ctx: &ctx)
            if !blockAlwaysExits(block) { copyableAfter.formUnion(ctx.consumedCopyable) }
            outcomes.append(
                BranchOutcome(
                    fallsThrough: !blockAlwaysExits(block),
                    unconsumed: ctx.unconsumedLinear,
                    consumed: ctx.consumedLinear,
                    type: ty
                )
            )
        }
        joinLinearBranches(
            outcomes,
            hasImplicitEmptyBranch: hasImplicitEmptyBranch,
            saved: (savedUnconsumed, savedConsumed),
            construct: construct,
            ctx: &ctx
        )
        ctx.consumedCopyable = copyableAfter
        return outcomes
    }

    static func joinLinearBranches(
        _ branches: [BranchOutcome],
        hasImplicitEmptyBranch: Bool,
        saved: (unconsumed: Set<String>, consumed: Set<String>),
        construct: String,
        ctx: inout FunctionContext
    ) {
        var outcomes = branches
        if hasImplicitEmptyBranch {
            outcomes.append(
                BranchOutcome(fallsThrough: true, unconsumed: saved.unconsumed, consumed: saved.consumed, type: .void)
            )
        }
        let joining = outcomes.filter(\.fallsThrough)
        guard let first = joining.first else {
            ctx.unconsumedLinear = saved.unconsumed
            ctx.consumedLinear = saved.consumed
            return
        }
        if joining.contains(where: { $0.unconsumed != first.unconsumed }) {
            let differing = joining.reduce(Set<String>()) { $0.union($1.unconsumed) }
                .subtracting(joining.reduce(first.unconsumed) { $0.intersection($1.unconsumed) })
            ctx.diagnostics.append(
                CheckDiagnostic(
                    message: "linear value(s) \(differing.sorted().map { "'\($0)'" }.joined(separator: ", ")) "
                        + "consumed on some '\(construct)' branches but not others",
                    functionName: ctx.fnName,
                    code: "linear-branch"
                )
            )
        }
        ctx.unconsumedLinear = first.unconsumed
        ctx.consumedLinear = first.consumed
    }

    /// `true` when every path through `block` ends in `return`, `throw`, `break` or `continue`.
    static func blockAlwaysExits(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .returnStmt, .throwStmt, .breakStmt, .continueStmt:
                    return true
                case .expr(let e) where exprAlwaysExits(e):
                    return true
                default:
                    continue
            }
        }
        return block.trailingExpr.map(exprAlwaysExits) ?? false
    }

    private static func exprAlwaysExits(_ expr: Expr) -> Bool {
        switch expr {
            case .ifExpr(_, let t, let e?):
                return blockAlwaysExits(t) && blockAlwaysExits(e)
            case .block(let b):
                return blockAlwaysExits(b)
            case .switchExpr(_, let arms):
                let hasCatchAll = arms.contains {
                    $0.guardExpr == nil
                        && ($0.isDefault
                            || $0.patterns.contains {
                                if case .wildcard = $0 { return true }
                                return false
                            })
                }
                return hasCatchAll && arms.allSatisfy { blockAlwaysExits($0.body) }
            default:
                return false
        }
    }
}

internal import AlCheck
internal import AlParse

extension Liveness {
    /// Live set before `e`, given the live set after it. Expressions only read, except the blocks nested in them.
    mutating func expr(_ e: Expr, _ live: Set<String>) -> Set<String> {
        switch e {
            case .ifExpr(let cond, let thenB, let elseB):
                let thenIn = block(thenB, live)
                let elseIn = elseB.map { block($0, live) } ?? live
                return expr(cond, thenIn.union(elseIn))
            case .switchExpr(let subject, let arms):
                var armsIn: Set<String> = []
                for arm in arms {
                    var armIn = block(arm.body, live)
                    if let g = arm.guardExpr { armIn = expr(g, armIn) }
                    for name in Self.patternBindings(arm.patterns) where !outerBound.contains(name) {
                        armIn.remove(name)
                    }
                    armsIn.formUnion(armIn)
                }
                return expr(subject, armsIn)
            case .block(let b):
                return block(b, live)
            case .doCatch(let body, let binding, let handler):
                var handlerIn = block(handler, live)
                if let binding, !outerBound.contains(binding) { handlerIn.remove(binding) }
                // The body may throw at any point: whatever the handler reads is live throughout it.
                let saved = alwaysLive
                alwaysLive.formUnion(handlerIn)
                defer { alwaysLive = saved }
                return block(body, live).union(handlerIn)
            case .closure:
                return live  // closure reads are in `alwaysLive` (see `DeadStores.analyze`)
            default:
                var next = live
                ExprWalker.visit(e) { sub in
                    if case .ident(let n) = sub { next.insert(n) }
                }
                return next
        }
    }

    static func patternBindings(_ patterns: [Pattern]) -> [String] {
        patterns.flatMap { pattern -> [String] in
            if case .enumCase(_, let bindings) = pattern { return bindings }
            return []
        }
    }

    static func names(in exprs: [Expr?]) -> Set<String> {
        var out: Set<String> = []
        for e in exprs.compactMap(\.self) {
            ExprWalker.visit(e) { sub in
                if case .ident(let n) = sub { out.insert(n) }
            }
        }
        return out
    }

    /// Literals: an initial `var x = 0` or a reset `x = 0` is a deliberate default or wipe, not a lost result.
    static func isConstant(_ e: Expr) -> Bool {
        switch e {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .contextualMember(_, nil):
                return true
            case .unary(_, let inner), .cast(let inner, _):
                return isConstant(inner)
            case .member(.ident(let owner), _):
                return owner.first?.isUppercase == true  // `Enum.case`
            default:
                return false
        }
    }

    /// `_name` opts out; `__al_*` are compiler temporaries from desugaring.
    static func isExempt(_ name: String) -> Bool { name.hasPrefix("_") }
}

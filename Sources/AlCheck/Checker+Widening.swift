internal import AlParse

/// Concrete type-compatibility rules (including lossless widening & lossy narrowing rejection)
/// and function header policy checks (split from `Checker+TypeSafety.swift` / `Checker.swift`
/// to stay well under the 500-line SwiftLint limit).
extension Checker {
    static func checkConcreteTypeCompatibility(
        expected: AlType,
        actual: AlType,
        actualExpr: Expr? = nil,
        what: String,
        ctx: inout FunctionContext
    ) {
        let lhs = expected.unwrappedSecret
        let rhs = actual.unwrappedSecret
        if lhs == rhs || lhs == .void || rhs == .void { return }
        switch (lhs, rhs) {
            case (.span(let lElem), .span(let rElem)):
                if lElem.unwrappedSecret != rElem.unwrappedSecret {
                    ctx.error(
                        "type mismatch in \(what): expected 'Span<\(lElem)>', got 'Span<\(rElem)>'"
                    )
                }
            case (.fnType(let lParams, let lRet), .fnType(let rParams, let rRet)):
                if lParams.count != rParams.count {
                    ctx.error(
                        "function arity mismatch in \(what): expected \(lParams.count) parameter(s), got \(rParams.count)"
                    )
                }
                for (pIdx, (lp, rp)) in zip(lParams, rParams).enumerated() {
                    checkConcreteTypeCompatibility(
                        expected: lp,
                        actual: rp,
                        what: "parameter \(pIdx + 1) of \(what)",
                        ctx: &ctx
                    )
                }
                checkConcreteTypeCompatibility(expected: lRet, actual: rRet, what: "return type of \(what)", ctx: &ctx)
            case (.structType(let ln), .structType(let rn)),
                (.linear(let ln), .linear(let rn)),
                (.structType(let ln), .linear(let rn)),
                (.linear(let ln), .structType(let rn)):
                if ln != rn && !ln.hasPrefix("\(rn)__") && !rn.hasPrefix("\(ln)__") {
                    ctx.error("type mismatch in \(what): expected '\(ln)', got '\(rn)'")
                }
            case (.enumType(let ln), .enumType(let rn)):
                if ln != rn {
                    ctx.error("type mismatch in \(what): expected enum '\(ln)', got '\(rn)'")
                }
            case (.structType("Str"), .span(.u8)), (.span(.u8), .structType("Str")):
                return
            case (.structType(let ln), _) where ln == "Str" || ctx.structLayouts[ln] != nil:
                if case .enumType = rhs {
                    ctx.error("type mismatch in \(what): expected '\(ln)', got '\(rhs)'")
                } else if isScalarType(rhs) {
                    ctx.error("type mismatch in \(what): expected '\(ln)', got '\(rhs)'")
                }
            case (_, .structType(let rn)) where rn == "Str" || ctx.structLayouts[rn] != nil:
                if isScalarType(lhs) {
                    ctx.error("type mismatch in \(what): expected '\(lhs)', got '\(rn)'")
                }
            default:
                if rhs.canLosslesslyWiden(to: lhs) { return }
                if let expr = actualExpr, !hasDefiniteType(expr),
                    (lhs.isInt && rhs.isInt) || (lhs == .f32 || lhs == .f64) && (rhs == .f32 || rhs == .f64)
                {
                    return
                }
                if let lhsCat = ValueCategory(lhs), let rhsCat = ValueCategory(rhs) {
                    if lhsCat != rhsCat {
                        ctx.error(
                            "type mismatch in \(what): expected \(lhsCat.description), got \(rhsCat.description)"
                        )
                    } else if lhs != rhs {
                        ctx.error(
                            "lossy conversion in \(what): cannot implicitly convert '\(rhs)' to '\(lhs)' (use explicit 'as \(lhs)')"
                        )
                    }
                }
                return
        }
    }

    static func checkFunctionHeader(_ fn: FunctionDecl, module: ModuleFile, ctx: inout FunctionContext) {
        let effects = Set(fn.spec?.effects ?? [])
        if module.policy >= .proven, fn.isPublic, fn.spec == nil {
            ctx.error("'\(module.policy)' module requires a 'spec { ... }' contract on public function '\(fn.name)'")
        }
        if module.policy == .sealed, effects.contains(.unsafe) {
            ctx.error("'sealed' module forbids 'unsafe' effect in '\(fn.name)'")
        }
        if module.isSeam, fn.isPublic, !fn.genericParams.isEmpty {
            ctx.error(
                "public function '\(fn.name)' exported across a 'seam' boundary cannot have open generic parameters"
            )
        }
        if let sig = ctx.fnSigs[ctx.fnName], case .fnType = sig.returnType.unwrappedSecret {
            ctx.error(
                "non-escaping closure type cannot be returned from '\(ctx.fnName)' (stack environment would dangle)"
            )
        }
        seedSingleSpanReturnParam(fn, ctx: &ctx)
    }
}

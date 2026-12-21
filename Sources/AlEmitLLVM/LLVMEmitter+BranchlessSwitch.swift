internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    /// Lowers pure, trap-free scalar `switch` expressions (`arms.count <= 8`, single-expression arms
    /// with a default arm) into a zero-branch, zero-`alloca` SSA `select` chain right in the current
    /// basic block — eliminating jump tables (`br_table`) and keeping hot helpers inlineable.
    static func tryEmitBranchlessSwitch(
        subVal: String,
        subStr: String,
        arms: [SwitchArm],
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String? {
        guard hint != .void, isBranchlessScalarType(hint), arms.count >= 2, arms.count <= 8 else { return nil }
        var defaultExpr: Expr?
        var cases: [(values: [String], expr: Expr)] = []
        for arm in arms {
            guard arm.guardExpr == nil, arm.body.statements.isEmpty,
                let expr = arm.body.trailingExpr,
                isPureBranchlessExpr(expr),
                !ir.emitRuntimeChecks || !mayTrapWhenChecked(expr)
            else { return nil }
            if arm.isDefault
                || arm.patterns.contains(where: {
                    if case .wildcard = $0 { return true }
                    return false
                })
            {
                defaultExpr = expr
            } else {
                var vals: [String] = []
                for pat in arm.patterns {
                    switch pat {
                        case .intLit(let v): vals.append("\(v)")
                        case .bigIntLit(let v): vals.append(v.description)
                        case .charLit(let c): vals.append("\(c)")
                        default: return nil
                    }
                }
                guard !vals.isEmpty else { return nil }
                cases.append((vals, expr))
            }
        }
        guard let defaultExpr, !cases.isEmpty else { return nil }

        let resTyStr = llvmType(hint, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        var acc = emitCoercedSwitchArmExpr(defaultExpr, hint: hint, into: &ir)
        for (vals, expr) in cases.reversed() {
            let armVal = emitCoercedSwitchArmExpr(expr, hint: hint, into: &ir)
            var cond = ""
            for v in vals {
                let eq = ir.fresh("sw_eq")
                ir.emit("\(eq) = icmp eq \(subStr) \(subVal), \(v)")
                if cond.isEmpty {
                    cond = eq
                } else {
                    let merged = ir.fresh("sw_or")
                    ir.emit("\(merged) = or i1 \(cond), \(eq)")
                    cond = merged
                }
            }
            let sel = ir.fresh("sw_sel")
            ir.emit("\(sel) = select i1 \(cond), \(resTyStr) \(armVal), \(resTyStr) \(acc)")
            acc = sel
        }
        return acc
    }

    static func emitCoercedSwitchArmExpr(_ expr: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        let raw = emitExpr(expr, hint: hint, into: &ir)
        return coerceValue(raw, from: inferExprType(expr, ir: ir, hint: hint), to: hint, into: &ir)
    }

    static func isBranchlessScalarType(_ ty: AlType) -> Bool {
        switch ty.unwrappedSecret {
            case .bool, .u8, .u16, .u32, .u64, .usize, .i32, .i64, .f32, .f64:
                true
            default:
                false
        }
    }

    /// Returns `true` iff `expr` is guaranteed side-effect-free, non-trapping, and cheap to speculate.
    /// With runtime checks on, `+`, `-`, `*`, `/`, `%`, `<<` and `>>` lower to checked operations that trap. A branchless
    /// `select` evaluates both arms, so `x == 0 ? 0 : x - 1` would trap at `x == 0` on the arm it does not take.
    static func mayTrapWhenChecked(_ expr: Expr) -> Bool {
        switch expr {
            case .binary(let op, let lhs, let rhs):
                if [.add, .sub, .mul, .div, .mod, .shl, .shr].contains(op) { return true }
                return mayTrapWhenChecked(lhs) || mayTrapWhenChecked(rhs)
            case .unary(_, let inner), .cast(let inner, _):
                return mayTrapWhenChecked(inner)
            case .ifExpr(let c, let t, let e):
                return mayTrapWhenChecked(c) || (t.trailingExpr.map(mayTrapWhenChecked) ?? false)
                    || (e?.trailingExpr.map(mayTrapWhenChecked) ?? false)
            default:
                return false
        }
    }

    static func isPureBranchlessExpr(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .ident:
                return true
            case .unary(let op, let inner):
                return op != .neg && isPureBranchlessExpr(inner)
            case .cast(let inner, _):
                return isPureBranchlessExpr(inner)
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .div, .mod, .shl, .shr, .and, .or:
                        return false
                    default:
                        return isPureBranchlessExpr(lhs) && isPureBranchlessExpr(rhs)
                }
            case .ifExpr(let cond, let thenB, let elseB):
                guard let elseB, thenB.statements.isEmpty, elseB.statements.isEmpty,
                    let tExpr = thenB.trailingExpr, let eExpr = elseB.trailingExpr
                else { return false }
                return isPureBranchlessExpr(cond) && isPureBranchlessExpr(tExpr) && isPureBranchlessExpr(eExpr)
            default:
                return false
        }
    }
}

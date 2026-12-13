internal import AlCheck
internal import AlParse

/// Loop bounds/termination, cast, branch, binary arithmetic, and overflow SMT-LIB2 lowering.
extension Verifier {
    private static func collectModifiedVars(in block: BlockExpr) -> Set<String> {
        var modified: Set<String> = []
        for stmt in block.statements {
            switch stmt {
                case .assign(let name, _, _): modified.insert(name)
                case .memberAssign(let base, let field, _, _): modified.insert("\(base).\(field)")
                case .forRange(let l): modified.formUnion(collectModifiedVars(in: l.body))
                case .forCond(let l): modified.formUnion(collectModifiedVars(in: l.body))
                case .deferStmt(_, let db): modified.formUnion(collectModifiedVars(in: db))
                case .expr(.ifExpr(_, let t, let e)):
                    modified.formUnion(collectModifiedVars(in: t))
                    if let e { modified.formUnion(collectModifiedVars(in: e)) }
                case .expr(.switchExpr(_, let arms)):
                    for a in arms { modified.formUnion(collectModifiedVars(in: a.body)) }
                default: break
            }
        }
        return modified
    }

    private static func havocVars(
        _ names: Set<String>,
        in env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        for name in names.sorted() {
            guard let existing = env[name] else { continue }
            let safeName = String(name.map { $0 == "." ? "_" : $0 })
            let freshSym = ctx.fresh("havoc_\(safeName)")
            ctx.decls.append("(declare-const \(freshSym) \(smtSort(for: existing.type)))")
            env[name] = SMTBinding(smt: freshSym, type: existing.type)
        }
    }

    private static func collectModifiedArrays(in block: BlockExpr) -> Set<String> {
        var modified: Set<String> = []
        for stmt in block.statements {
            switch stmt {
                case .indexAssign(let target, _, _): modified.insert(target)
                case .forRange(let l): modified.formUnion(collectModifiedArrays(in: l.body))
                case .forCond(let l): modified.formUnion(collectModifiedArrays(in: l.body))
                case .deferStmt(_, let db): modified.formUnion(collectModifiedArrays(in: db))
                case .expr(.ifExpr(_, let t, let e)):
                    modified.formUnion(collectModifiedArrays(in: t))
                    if let e { modified.formUnion(collectModifiedArrays(in: e)) }
                case .expr(.switchExpr(_, let arms)):
                    for a in arms { modified.formUnion(collectModifiedArrays(in: a.body)) }
                default: break
            }
        }
        return modified
    }

    private static func havocArrays(_ names: Set<String>, ctx: inout SMTContext) {
        for name in names.sorted() where ctx.spanArrays[name] != nil || ctx.spanElemTypes[name] != nil {
            let elemTy = ctx.spanElemTypes[name] ?? .u8
            let freshArr = ctx.fresh("havoc_arr_\(name)")
            ctx.decls.append("(declare-const \(freshArr) (Array (_ BitVec 64) \(smtSort(for: elemTy))))")
            ctx.spanArrays[name] = freshArr
            ctx.usesArrays = true
        }
    }

    static func emitForRangeBoundsCheck(
        _ loop: ForRangeStmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let startSMT = lowerExpr(loop.start, env: env, ctx: &ctx, hint: .usize)
        let endSMT = lowerExpr(loop.end, env: env, ctx: &ctx, hint: .usize)
        let modified = collectModifiedVars(in: loop.body)
        let modifiedArrs = collectModifiedArrays(in: loop.body)
        let sym = ctx.fresh("idx")
        ctx.decls.append("(declare-const \(sym) (_ BitVec 64))")
        var bodyEnv = env
        havocVars(modified, in: &bodyEnv, ctx: &ctx)
        havocArrays(modifiedArrs, ctx: &ctx)
        bodyEnv[loop.binding] = SMTBinding(smt: sym, type: .usize)

        let upperCmp = loop.inclusive ? "(bvule \(sym) \(endSMT))" : "(bvult \(sym) \(endSMT))"
        ctx.pathGuard.append("(and (bvuge \(sym) \(startSMT)) \(upperCmp))")
        _ = lowerBlock(loop.body, env: &bodyEnv, ctx: &ctx, targetType: .void)
        ctx.pathGuard.removeLast()

        // Boogie/Dafny sound post-loop havoc: variables & arrays mutated inside the loop have unknown post-loop values.
        havocVars(modified, in: &env, ctx: &ctx)
        havocArrays(modifiedArrs, ctx: &ctx)
    }

    static func emitLoopTerminationCheck(
        _ loop: ForCondStmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard let limitExpr = loop.limit else { return }
        let modified = collectModifiedVars(in: loop.body)
        let modifiedArrs = collectModifiedArrays(in: loop.body)

        // 1. Invariant base check on entry state (before havoc)
        if let invExpr = loop.invariant {
            let invBefore = lowerExpr(invExpr, env: env, ctx: &ctx, hint: .bool)
            ctx.addSafety(name: "loop_invariant_base", condition: invBefore)
        }

        // 2. Arbitrary loop iteration: havoc modified variables, assume invariant BEFORE lowering guard
        var iterEnv = env
        if loop.invariant != nil {
            havocVars(modified, in: &iterEnv, ctx: &ctx)
            havocArrays(modifiedArrs, ctx: &ctx)
        }
        if let invExpr = loop.invariant {
            let invAssumed = lowerExpr(invExpr, env: iterEnv, ctx: &ctx, hint: .bool)
            ctx.pathGuard.append(invAssumed)
        }
        let condSMT = lowerExpr(loop.cond, env: iterEnv, ctx: &ctx, hint: .bool)
        ctx.pathGuard.append(condSMT)

        let isConstCap: Bool
        if case .intLit(let cap) = limitExpr, cap >= 0 {
            isConstCap = true
        } else {
            isConstCap = false
        }

        let limTy = inferExprType(limitExpr, env: iterEnv, hint: .usize, functions: ctx.functions)
        let beforeLim = isConstCap ? "" : lowerExpr(limitExpr, env: iterEnv, ctx: &ctx, hint: limTy)

        var stepEnv = iterEnv
        _ = lowerBlock(loop.body, env: &stepEnv, ctx: &ctx, targetType: .void)
        if let invExpr = loop.invariant {
            let invAfter = lowerExpr(invExpr, env: stepEnv, ctx: &ctx, hint: .bool)
            ctx.addSafety(name: "loop_invariant_step", condition: invAfter)
        }
        if !isConstCap {
            let afterLim = lowerExpr(limitExpr, env: stepEnv, ctx: &ctx, hint: limTy)
            let cmp = limTy.isSignedInt ? "(bvslt \(afterLim) \(beforeLim))" : "(bvult \(afterLim) \(beforeLim))"
            ctx.addSafety(name: "loop_limit_decreases", condition: cmp)
        }
        ctx.pathGuard.removeLast()
        if loop.invariant != nil { ctx.pathGuard.removeLast() }

        // 3. Sound post-loop state: havoc modified vars & arrays, assume invariant BEFORE checking !cond
        havocVars(modified, in: &env, ctx: &ctx)
        havocArrays(modifiedArrs, ctx: &ctx)
        if let invExpr = loop.invariant {
            let postInv = lowerExpr(invExpr, env: env, ctx: &ctx, hint: .bool)
            ctx.assumptions.append("(assert \(postInv))")
            ctx.pathGuard.append(postInv)
        }
        let postCond = lowerExpr(loop.cond, env: env, ctx: &ctx, hint: .bool)
        if loop.invariant != nil { ctx.pathGuard.removeLast() }
        ctx.assumptions.append("(assert (not \(postCond)))")
    }

    static func lowerCast(
        inner: Expr,
        targetTy: TypeExpr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let dstTy = resolveScalarType(targetTy)
        let srcTy = inferExprType(inner, env: env, hint: hint, functions: ctx.functions)
        let srcW = srcTy.portableBitWidth ?? 32
        let dstW = dstTy.portableBitWidth ?? 32
        let val = lowerExpr(inner, env: env, ctx: &ctx, hint: srcTy)
        if srcW == dstW { return val }
        if srcW < dstW {
            let ext = srcTy.isSignedInt ? "sign_extend" : "zero_extend"
            return "((_ \(ext) \(dstW - srcW)) \(val))"
        }
        return "((_ extract \(dstW - 1) 0) \(val))"
    }

    static func resolveScalarType(_ ty: TypeExpr) -> AlType {
        switch ty {
            case .secret(let i), .linear(let i), .optional(let i): return resolveScalarType(i)
            case .named(let n, _):
                switch n {
                    case "bool": return .bool
                    case "u8": return .u8
                    case "u16": return .u16
                    case "u32": return .u32
                    case "u64": return .u64
                    case "usize": return .usize
                    case "i64": return .i64
                    case "f32": return .f32
                    case "f64": return .f64
                    default: return .i32
                }
            default: return .i32
        }
    }

    static func lowerIf(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let condSMT = lowerExpr(cond, env: env, ctx: &ctx, hint: .bool)
        let savedArrays = ctx.spanArrays
        var tEnv = env
        ctx.pathGuard.append(condSMT)
        let tVal = lowerBlock(thenB, env: &tEnv, ctx: &ctx, targetType: hint)
        let thenArrays = ctx.spanArrays
        ctx.pathGuard.removeLast()

        ctx.spanArrays = savedArrays
        var eEnv = env
        ctx.pathGuard.append("(not \(condSMT))")
        let eVal =
            elseB.map { lowerBlock($0, env: &eEnv, ctx: &ctx, targetType: hint) }
            ?? bvConst(0, width: hint.portableBitWidth ?? 32)
        let elseArrays = ctx.spanArrays
        ctx.pathGuard.removeLast()

        // Merge any `QF_ABV` arrays mutated in either branch via SSA `(ite cond thenArr elseArr)`.
        var merged = savedArrays
        for key in Set(thenArrays.keys).union(elseArrays.keys).sorted() {
            let tArr = thenArrays[key] ?? savedArrays[key]
            let eArr = elseArrays[key] ?? savedArrays[key]
            if let tArr, let eArr, tArr != eArr {
                merged[key] = "(ite \(condSMT) \(tArr) \(eArr))"
                ctx.usesArrays = true
            } else if let a = tArr ?? eArr {
                merged[key] = a
            }
        }
        ctx.spanArrays = merged
        return "(ite \(condSMT) \(tVal) \(eVal))"
    }

    static func lowerBinary(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let opTy: AlType
        if case .intLit = lhs {
            opTy = inferExprType(rhs, env: env, hint: hint, functions: ctx.functions)
        } else {
            opTy = inferExprType(lhs, env: env, hint: hint, functions: ctx.functions)
        }
        let width = opTy.portableBitWidth ?? (hint.portableBitWidth ?? 32)
        let signed = opTy.isSignedInt
        if let floatResult = lowerFloatBinary(op: op, lhs: lhs, rhs: rhs, env: env, ctx: &ctx, hint: hint) {
            return floatResult
        }
        let lSMT = lowerExpr(lhs, env: env, ctx: &ctx, hint: opTy)
        if op == .and {
            ctx.pathGuard.append(lSMT)
            let rSMT = lowerExpr(rhs, env: env, ctx: &ctx, hint: opTy)
            ctx.pathGuard.removeLast()
            return "(and \(lSMT) \(rSMT))"
        }
        if op == .or {
            ctx.pathGuard.append("(not \(lSMT))")
            let rSMT = lowerExpr(rhs, env: env, ctx: &ctx, hint: opTy)
            ctx.pathGuard.removeLast()
            return "(or \(lSMT) \(rSMT))"
        }
        if op == .imply {
            ctx.pathGuard.append(lSMT)
            let rSMT = lowerExpr(rhs, env: env, ctx: &ctx, hint: opTy)
            ctx.pathGuard.removeLast()
            return "(=> \(lSMT) \(rSMT))"
        }
        let rSMT = lowerExpr(rhs, env: env, ctx: &ctx, hint: opTy)

        switch op {
            case .add:
                emitAddOverflowCheck(l: lSMT, r: rSMT, width: width, signed: signed, ctx: &ctx)
                return "(bvadd \(lSMT) \(rSMT))"
            case .sub:
                emitSubOverflowCheck(l: lSMT, r: rSMT, width: width, signed: signed, ctx: &ctx)
                return "(bvsub \(lSMT) \(rSMT))"
            case .mul:
                emitMulOverflowCheck(l: lSMT, r: rSMT, width: width, signed: signed, ctx: &ctx)
                return "(bvmul \(lSMT) \(rSMT))"
            case .mulWrap, .mulSat: return "(bvmul \(lSMT) \(rSMT))"
            case .addWrap: return "(bvadd \(lSMT) \(rSMT))"
            case .subWrap: return "(bvsub \(lSMT) \(rSMT))"
            case .addSat: return lowerAddSat(l: lSMT, r: rSMT, width: width)
            case .subSat: return "(ite (bvult \(lSMT) \(rSMT)) \(bvConst(0, width: width)) (bvsub \(lSMT) \(rSMT)))"
            case .div:
                ctx.addSafety(name: "div_by_zero", condition: "(not (= \(rSMT) \(bvConst(0, width: width))))")
                return signed ? "(bvsdiv \(lSMT) \(rSMT))" : "(bvudiv \(lSMT) \(rSMT))"
            case .mod:
                ctx.addSafety(name: "mod_by_zero", condition: "(not (= \(rSMT) \(bvConst(0, width: width))))")
                return signed ? "(bvsrem \(lSMT) \(rSMT))" : "(bvurem \(lSMT) \(rSMT))"
            case .shl:
                ctx.addSafety(
                    name: "shift_in_bounds",
                    condition: "(bvult \(rSMT) \(bvConst(Int64(width), width: width)))"
                )
                return "(bvshl \(lSMT) \(rSMT))"
            case .shr:
                ctx.addSafety(
                    name: "shift_in_bounds",
                    condition: "(bvult \(rSMT) \(bvConst(Int64(width), width: width)))"
                )
                return signed ? "(bvashr \(lSMT) \(rSMT))" : "(bvlshr \(lSMT) \(rSMT))"
            case .bitAnd: return "(bvand \(lSMT) \(rSMT))"
            case .bitOr: return "(bvor \(lSMT) \(rSMT))"
            case .bitXor: return "(bvxor \(lSMT) \(rSMT))"
            case .eq, .equiv: return "(= \(lSMT) \(rSMT))"
            case .ne: return "(not (= \(lSMT) \(rSMT)))"
            case .lt: return signed ? "(bvslt \(lSMT) \(rSMT))" : "(bvult \(lSMT) \(rSMT))"
            case .le: return signed ? "(bvsle \(lSMT) \(rSMT))" : "(bvule \(lSMT) \(rSMT))"
            case .gt: return signed ? "(bvsgt \(lSMT) \(rSMT))" : "(bvugt \(lSMT) \(rSMT))"
            case .ge: return signed ? "(bvsge \(lSMT) \(rSMT))" : "(bvuge \(lSMT) \(rSMT))"
            case .and: return "(and \(lSMT) \(rSMT))"
            case .or: return "(or \(lSMT) \(rSMT))"
            case .imply: return "(=> \(lSMT) \(rSMT))"
            case .coalesce: return lSMT
        }
    }

    private static func lowerAddSat(l: String, r: String, width: Int) -> String {
        let sum = "(bvadd ((_ zero_extend 1) \(l)) ((_ zero_extend 1) \(r)))"
        let maxBits: UInt64 = width == 64 ? UInt64.max : ((UInt64(1) << UInt64(width)) - 1)
        let maxVal = bvConst(Int64(bitPattern: maxBits), width: width)
        let ovf = "(= ((_ extract \(width) \(width)) \(sum)) (_ bv1 1))"
        return "(ite \(ovf) \(maxVal) (bvadd \(l) \(r)))"
    }

    private static func emitAddOverflowCheck(l: String, r: String, width: Int, signed: Bool, ctx: inout SMTContext) {
        if signed {
            let sum = "(bvadd ((_ sign_extend 1) \(l)) ((_ sign_extend 1) \(r)))"
            let topBit = "((_ extract \(width) \(width)) \(sum))"
            let signBit = "((_ extract \(width - 1) \(width - 1)) \(sum))"
            ctx.addSafety(name: "signed_add_no_overflow", condition: "(= \(topBit) \(signBit))")
        } else {
            let sum = "(bvadd ((_ zero_extend 1) \(l)) ((_ zero_extend 1) \(r)))"
            ctx.addSafety(
                name: "unsigned_add_no_overflow",
                condition: "(= ((_ extract \(width) \(width)) \(sum)) (_ bv0 1))"
            )
        }
    }

    private static func emitSubOverflowCheck(l: String, r: String, width: Int, signed: Bool, ctx: inout SMTContext) {
        if signed {
            let diff = "(bvsub ((_ sign_extend 1) \(l)) ((_ sign_extend 1) \(r)))"
            let topBit = "((_ extract \(width) \(width)) \(diff))"
            let signBit = "((_ extract \(width - 1) \(width - 1)) \(diff))"
            ctx.addSafety(name: "signed_sub_no_overflow", condition: "(= \(topBit) \(signBit))")
        } else {
            ctx.addSafety(name: "unsigned_sub_no_underflow", condition: "(bvuge \(l) \(r))")
        }
    }

    private static func emitMulOverflowCheck(l: String, r: String, width: Int, signed: Bool, ctx: inout SMTContext) {
        if signed {
            let prod = "(bvmul ((_ sign_extend \(width)) \(l)) ((_ sign_extend \(width)) \(r)))"
            let trunc = "((_ sign_extend \(width)) ((_ extract \(width - 1) 0) \(prod)))"
            ctx.addSafety(name: "signed_mul_no_overflow", condition: "(= \(prod) \(trunc))")
        } else {
            let prod = "(bvmul ((_ zero_extend \(width)) \(l)) ((_ zero_extend \(width)) \(r)))"
            let hi = "((_ extract \(2 * width - 1) \(width)) \(prod))"
            ctx.addSafety(name: "unsigned_mul_no_overflow", condition: "(= \(hi) \(bvConst(0, width: width)))")
        }
    }
}

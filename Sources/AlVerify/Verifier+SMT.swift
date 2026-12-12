internal import AlCheck
internal import AlParse

extension Verifier {
    static func collectProtocolLaws(_ module: ModuleFile) -> [String: [(proto: String, ensures: [Expr])]] {
        var protocols: [String: ProtocolDecl] = [:]
        var conformances: [String: [String]] = [:]
        for decl in module.declarations {
            switch decl {
                case .protocolDecl(let p): protocols[p.name] = p
                case .structDecl(let s):
                    for c in s.conformances {
                        if case .named(let pn, _) = c { conformances[s.name, default: []].append(pn) }
                    }
                case .actorDecl(let a):
                    for c in a.conformances {
                        if case .named(let pn, _) = c { conformances[a.name, default: []].append(pn) }
                    }
                case .extendDecl(let ext):
                    for c in ext.conformances {
                        if case .named(let pn, _) = c { conformances[ext.targetTypeName, default: []].append(pn) }
                    }
                default: break
            }
        }
        var out: [String: [(proto: String, ensures: [Expr])]] = [:]
        func collectReqs(_ protoName: String, visited: inout Set<String>) -> [(String, FunctionDecl)] {
            guard visited.insert(protoName).inserted, let proto = protocols[protoName] else { return [] }
            var reqs = proto.requirements.map { (protoName, $0) }
            for parent in proto.inheritedProtocols {
                if case .named(let parentName, _) = parent {
                    reqs.append(contentsOf: collectReqs(parentName, visited: &visited))
                }
            }
            return reqs
        }
        for (typeName, protoNames) in conformances {
            for protoName in protoNames {
                var visited: Set<String> = []
                for (originProto, req) in collectReqs(protoName, visited: &visited) {
                    guard let ensures = req.spec?.ensures, !ensures.isEmpty else { continue }
                    out["\(typeName).\(req.name)", default: []].append((originProto, ensures))
                }
            }
        }
        return out
    }

    static func gatherObligations(
        fn: FunctionDecl,
        protocolLaws: [(proto: String, ensures: [Expr])],
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> [SMTObligation] {
        var obligations = ctx.safetyObligations
        if let ensures = fn.spec?.ensures {
            for (idx, ens) in ensures.enumerated() {
                obligations.append(SMTObligation(name: "ensures[\(idx)]", formula: lowerExpr(ens, env: env, ctx: &ctx)))
            }
        }
        for law in protocolLaws {
            for (idx, ens) in law.ensures.enumerated() {
                obligations.append(
                    SMTObligation(
                        name: "protocol(\(law.proto)).ensures[\(idx)]",
                        formula: lowerExpr(ens, env: env, ctx: &ctx)
                    )
                )
            }
        }
        return obligations
    }

    static func smtSort(for type: AlType) -> String {
        if let width = type.portableBitWidth { return "(_ BitVec \(width))" }
        return "Bool"
    }

    static func bvConst(_ value: Int64, width: Int) -> String {
        let mask: UInt64 = width == 64 ? UInt64.max : ((UInt64(1) << UInt64(width)) - 1)
        let bits = UInt64(bitPattern: value) & mask
        return "(_ bv\(bits) \(width))"
    }

    static func lowerBlock(
        _ block: BlockExpr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) -> String {
        for stmt in block.statements {
            if let returned = lowerStmt(stmt, env: &env, ctx: &ctx, targetType: targetType) {
                return returned
            }
        }
        if let trailing = block.trailingExpr {
            return lowerExpr(trailing, env: env, ctx: &ctx, hint: targetType)
        }
        return bvConst(0, width: targetType.portableBitWidth ?? 32)
    }

    private static func lowerStmt(
        _ stmt: Stmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) -> String? {
        switch stmt {
            case .letBind(let name, let tyExpr, let val), .asyncLetBind(let name, let tyExpr, let val),
                .varBind(let name, let tyExpr, let val):
                let ty = tyExpr.map(resolveScalarType) ?? inferExprType(val, env: env, hint: targetType)
                let lowered = lowerExpr(val, env: env, ctx: &ctx, hint: ty)
                let sym = ctx.fresh(name)
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: ty)))")
                ctx.assumptions.append("(assert (= \(sym) \(lowered)))")
                env[name] = SMTBinding(smt: sym, type: ty)
                return nil
            case .assign(let target, let op, let val):
                guard let prev = env[target] else { return nil }
                let rhs = lowerExpr(val, env: env, ctx: &ctx, hint: prev.type)
                let combined = lowerAssignOp(op, lhs: prev.smt, rhs: rhs)
                let sym = ctx.fresh(target)
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: prev.type)))")
                ctx.assumptions.append("(assert (= \(sym) \(combined)))")
                env[target] = SMTBinding(smt: sym, type: prev.type)
                return nil
            case .returnStmt(let expr):
                return expr.map { lowerExpr($0, env: env, ctx: &ctx, hint: targetType) }
            case .expr(let expr):
                _ = lowerExpr(expr, env: env, ctx: &ctx, hint: targetType)
                return nil
            case .forCond(let loop):
                emitLoopTerminationCheck(loop, env: env, ctx: &ctx)
                return nil
            case .forRange(let loop):
                emitForRangeBoundsCheck(loop, env: env, ctx: &ctx)
                return nil
            case .indexAssign(let target, let idx, let val):
                let idxSMT = lowerExpr(idx, env: env, ctx: &ctx, hint: .usize)
                if let lenSym = ctx.spanLengths[target] {
                    ctx.addSafety(name: "span_index_in_bounds", condition: "(bvult \(idxSMT) \(lenSym))")
                }
                let elemTy = ctx.spanElemTypes[target] ?? .u8
                _ = lowerExpr(val, env: env, ctx: &ctx, hint: elemTy)
                return nil
            case .deferStmt, .memberAssign, .breakStmt, .continueStmt:
                return nil
        }
    }

    private static func lowerAssignOp(_ op: AssignOp, lhs: String, rhs: String) -> String {
        switch op {
            case .set: return rhs
            case .add: return "(bvadd \(lhs) \(rhs))"
            case .sub: return "(bvsub \(lhs) \(rhs))"
            case .mul: return "(bvmul \(lhs) \(rhs))"
            case .bitOr: return "(bvor \(lhs) \(rhs))"
            case .bitAnd: return "(bvand \(lhs) \(rhs))"
            case .bitXor: return "(bvxor \(lhs) \(rhs))"
        }
    }

    private static func inferExprType(_ expr: Expr, env: [String: SMTBinding], hint: AlType) -> AlType {
        switch expr {
            case .ident(let name): return env[name]?.type ?? hint
            case .member(.ident(let base), "len"): return env[base] != nil ? .usize : hint
            case .index(.ident(let base), _):
                if case .span(let elem) = env[base]?.type.unwrappedSecret { return elem }
                return .u8
            case .boolLit: return .bool
            case .charLit: return .u8
            case .intLit: return hint.isInt ? hint : .i32
            case .cast(_, let ty): return resolveScalarType(ty)
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv: return .bool
                    default:
                        if case .intLit = lhs { return inferExprType(rhs, env: env, hint: hint) }
                        return inferExprType(lhs, env: env, hint: hint)
                }
            case .ifExpr(_, let thenB, _):
                return thenB.trailingExpr.map { inferExprType($0, env: env, hint: hint) } ?? hint
            default:
                return hint
        }
    }

    static func lowerExpr(
        _ expr: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType = .i32
    ) -> String {
        let width = hint.portableBitWidth ?? 32
        switch expr {
            case .intLit(let val): return bvConst(val, width: width)
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return bvConst(Int64(c), width: 8)
            case .ident(let name): return env[name]?.smt ?? name
            case .member(.ident(let base), "len"):
                return ctx.spanLengths[base] ?? bvConst(0, width: width)
            case .index(.ident(let base), let idx):
                let idxSMT = lowerExpr(idx, env: env, ctx: &ctx, hint: .usize)
                if let lenSym = ctx.spanLengths[base] {
                    ctx.addSafety(name: "span_index_in_bounds", condition: "(bvult \(idxSMT) \(lenSym))")
                }
                let elemTy = ctx.spanElemTypes[base] ?? hint
                let sym = ctx.fresh("elem")
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: elemTy)))")
                return sym
            case .unary(let op, let inner):
                let lowered = lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
                switch op {
                    case .neg: return "(bvneg \(lowered))"
                    case .not: return "(not \(lowered))"
                    case .bitNot: return "(bvnot \(lowered))"
                }
            case .cast(let inner, let targetTy):
                return lowerCast(inner: inner, targetTy: targetTy, env: env, ctx: &ctx, hint: hint)
            case .binary(let op, let lhs, let rhs):
                return lowerBinary(op: op, lhs: lhs, rhs: rhs, env: env, ctx: &ctx, hint: hint)
            case .ifExpr(let cond, let thenB, let elseB):
                return lowerIf(cond: cond, thenB: thenB, elseB: elseB, env: env, ctx: &ctx, hint: hint)
            case .call(let callee, _, let args):
                return lowerCall(callee: callee, args: args, env: env, ctx: &ctx, hint: hint)
            case .awaitExpr(let inner), .moveExpr(let inner), .mutExpr(let inner), .tryPropagate(let inner):
                return lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
            default:
                return bvConst(0, width: width)
        }
    }

    private static func lowerCall(
        callee: Expr,
        args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        if case .member(.ident("reflect"), "declassify") = callee, let first = args.first {
            return lowerExpr(first.value, env: env, ctx: &ctx, hint: hint)
        }
        let key: String?
        if case .ident(let fnName) = callee {
            if let enc = ctx.enclosingType, ctx.functions["\(enc).\(fnName)"] != nil {
                key = "\(enc).\(fnName)"
            } else {
                key = fnName
            }
        } else if case .member(.ident(let typeName), let methodName) = callee {
            key = "\(typeName).\(methodName)"
        } else if case .member(.genericType(let typeName, let gArgs), let methodName) = callee {
            let parts = gArgs.compactMap { arg -> String? in
                switch arg {
                    case .intConstant(let v): return "\(v)"
                    case .named(let n, let inner) where inner.isEmpty: return n
                    default: return nil
                }
            }
            let spec =
                parts.count == gArgs.count && !parts.isEmpty
                ? "\(typeName)__\(parts.joined(separator: "__"))" : typeName
            key = ctx.functions["\(spec).\(methodName)"] != nil ? "\(spec).\(methodName)" : "\(typeName).\(methodName)"
        } else {
            key = nil
        }
        if let key, let entry = ctx.functions[key], !entry.decl.isNative, ctx.inlineDepth < 4 {
            var subEnv: [String: SMTBinding] = [:]
            for (param, (arg, pTy)) in zip(entry.decl.params, zip(args, entry.sig.params)) {
                let lowered = lowerExpr(arg.value, env: env, ctx: &ctx, hint: pTy)
                subEnv[param.name] = SMTBinding(smt: lowered, type: pTy)
            }
            let prevEnc = ctx.enclosingType
            if key.contains(".") { ctx.enclosingType = String(key.split(separator: ".").first ?? "") }
            ctx.inlineDepth += 1
            let res = lowerBlock(entry.decl.body, env: &subEnv, ctx: &ctx, targetType: entry.sig.returnType)
            ctx.inlineDepth -= 1
            ctx.enclosingType = prevEnc
            return res
        }
        return bvConst(0, width: hint.portableBitWidth ?? 32)
    }

    /// Symbolic range-loop verification: assumes `start <= i < end` (or `<=` for inclusive)
    /// and verifies every `Span<T>` index and arithmetic operation inside the loop body!
    private static func emitForRangeBoundsCheck(
        _ loop: ForRangeStmt,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let startSMT = lowerExpr(loop.start, env: env, ctx: &ctx, hint: .usize)
        let endSMT = lowerExpr(loop.end, env: env, ctx: &ctx, hint: .usize)
        let sym = ctx.fresh("idx")
        ctx.decls.append("(declare-const \(sym) (_ BitVec 32))")
        var bodyEnv = env
        bodyEnv[loop.binding] = SMTBinding(smt: sym, type: .usize)

        let upperCmp = loop.inclusive ? "(bvule \(sym) \(endSMT))" : "(bvult \(sym) \(endSMT))"
        ctx.pathGuard.append("(and (bvuge \(sym) \(startSMT)) \(upperCmp))")
        _ = lowerBlock(loop.body, env: &bodyEnv, ctx: &ctx, targetType: .void)
        ctx.pathGuard.removeLast()
    }

    /// Inductive loop invariant & strict `limit` termination verification (`I && cond ==> L' < L`).
    private static func emitLoopTerminationCheck(
        _ loop: ForCondStmt,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard let limitExpr = loop.limit else { return }
        let condSMT = lowerExpr(loop.cond, env: env, ctx: &ctx, hint: .bool)
        let limTy = inferExprType(limitExpr, env: env, hint: .usize)
        let beforeLim = lowerExpr(limitExpr, env: env, ctx: &ctx, hint: limTy)

        var stepEnv = env
        ctx.pathGuard.append(condSMT)
        if let invExpr = loop.invariant {
            let invBefore = lowerExpr(invExpr, env: env, ctx: &ctx, hint: .bool)
            ctx.addSafety(name: "loop_invariant_base", condition: invBefore)
        }
        _ = lowerBlock(loop.body, env: &stepEnv, ctx: &ctx, targetType: .void)
        if let invExpr = loop.invariant {
            let invAfter = lowerExpr(invExpr, env: stepEnv, ctx: &ctx, hint: .bool)
            ctx.addSafety(name: "loop_invariant_step", condition: invAfter)
        }
        let afterLim = lowerExpr(limitExpr, env: stepEnv, ctx: &ctx, hint: limTy)
        let cmp = limTy.isSignedInt ? "(bvslt \(afterLim) \(beforeLim))" : "(bvult \(afterLim) \(beforeLim))"
        ctx.addSafety(name: "loop_limit_decreases", condition: cmp)
        ctx.pathGuard.removeLast()
    }

    private static func lowerCast(
        inner: Expr,
        targetTy: TypeExpr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let dstTy = resolveScalarType(targetTy)
        let srcTy = inferExprType(inner, env: env, hint: hint)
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

    private static func resolveScalarType(_ ty: TypeExpr) -> AlType {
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
                    default: return .i32
                }
            default: return .i32
        }
    }

    private static func lowerIf(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let condSMT = lowerExpr(cond, env: env, ctx: &ctx, hint: .bool)
        var tEnv = env
        ctx.pathGuard.append(condSMT)
        let tVal = lowerBlock(thenB, env: &tEnv, ctx: &ctx, targetType: hint)
        ctx.pathGuard.removeLast()

        var eEnv = env
        ctx.pathGuard.append("(not \(condSMT))")
        let eVal =
            elseB.map { lowerBlock($0, env: &eEnv, ctx: &ctx, targetType: hint) }
            ?? bvConst(0, width: hint.portableBitWidth ?? 32)
        ctx.pathGuard.removeLast()
        return "(ite \(condSMT) \(tVal) \(eVal))"
    }

    private static func lowerBinary(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let opTy: AlType
        if case .intLit = lhs {
            opTy = inferExprType(rhs, env: env, hint: hint)
        } else {
            opTy = inferExprType(lhs, env: env, hint: hint)
        }
        let width = opTy.portableBitWidth ?? (hint.portableBitWidth ?? 32)
        let signed = opTy.isSignedInt
        let lSMT = lowerExpr(lhs, env: env, ctx: &ctx, hint: opTy)
        // Short-circuit path-sensitive guards for `&&`, `||`, and `==>`!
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

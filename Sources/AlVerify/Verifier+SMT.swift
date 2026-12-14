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

    /// Safety obligations plus `ensures` / protocol laws checked on every normal-return exit under that
    /// exit's path condition and state.
    static func gatherObligations(
        fn: FunctionDecl,
        protocolLaws: [(proto: String, ensures: [Expr])],
        exits: [ExitRecord],
        returnType: AlType,
        ctx: inout SMTContext
    ) -> [SMTObligation] {
        var obligations = ctx.safetyObligations
        var postconditions: [(name: String, expr: Expr)] = []
        for (idx, ens) in (fn.spec?.ensures ?? []).enumerated() { postconditions.append(("ensures[\(idx)]", ens)) }
        for law in protocolLaws {
            for (idx, ens) in law.ensures.enumerated() {
                postconditions.append(("protocol(\(law.proto)).ensures[\(idx)]", ens))
            }
        }
        guard !postconditions.isEmpty else { return obligations }
        let savedArrays = ctx.spanArrays
        for exit in exits where exit.kind == .returned {
            var exitEnv = exit.env
            if let value = exit.value { exitEnv["result"] = SMTBinding(smt: value, type: returnType) }
            ctx.spanArrays = exit.spanArrays
            for post in postconditions {
                let formula = lowerExpr(post.expr, env: exitEnv, ctx: &ctx)
                let guarded = exit.guardFormula == "true" ? formula : "(=> \(exit.guardFormula) \(formula))"
                obligations.append(SMTObligation(name: post.name, formula: guarded))
            }
        }
        ctx.spanArrays = savedArrays
        return obligations
    }

    static func smtSort(for type: AlType) -> String {
        if let width = type.portableBitWidth { return "(_ BitVec \(width))" }
        if case .enumType = type.unwrappedSecret { return "(_ BitVec 8)" }
        return "Bool"
    }

    static func bvConst(_ value: Int64, width: Int) -> String {
        let mask: UInt64 = width == 64 ? UInt64.max : ((UInt64(1) << UInt64(width)) - 1)
        let bits = UInt64(bitPattern: value) & mask
        return "(_ bv\(bits) \(width))"
    }

    /// Value of `block`; partial exits inside it do not restrict the continuation (sound over-approximation).
    static func lowerBlock(
        _ block: BlockExpr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) -> String {
        let base = ctx.pathGuard.count
        let outcome = lowerBlockPaths(block, env: &env, ctx: &ctx, targetType: targetType)
        _ = popGuards(to: base, ctx: &ctx)
        return outcome.value
    }

    @discardableResult
    static func bindStructConstruction(
        _ expr: Expr,
        layout: StructLayout,
        prefix: String,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> Bool {
        let args: [CallArg]
        switch expr {
            case .call(.ident(let name), _, let callArgs) where name == layout.name:
                args = callArgs
            case .contextualInit(let callArgs):
                args = callArgs
            default:
                return false
        }
        if prefix != "result" {
            env[prefix] = SMTBinding(smt: prefix, type: .structType(layout.name))
        }
        let fieldTypes = Dictionary(uniqueKeysWithValues: layout.fields.map { ($0.name, $0.type) })
        for (idx, arg) in args.enumerated() {
            let fieldName = arg.label ?? (idx < layout.fields.count ? layout.fields[idx].name : nil)
            guard let fieldName, let fTy = fieldTypes[fieldName] else { continue }
            let lowered = lowerExpr(arg.value, env: env, ctx: &ctx, hint: fTy)
            if prefix == "result" {
                env["result.\(fieldName)"] = SMTBinding(smt: lowered, type: fTy)
            } else {
                let fSym = ctx.fresh("f_\(prefix)_\(fieldName)")
                ctx.decls.append("(declare-const \(fSym) \(smtSort(for: fTy)))")
                ctx.assumptions.append("(assert (= \(fSym) \(lowered)))")
                env["\(prefix).\(fieldName)"] = SMTBinding(smt: fSym, type: fTy)
            }
        }
        return true
    }

    @discardableResult
    private static func bindBufAllocation(
        name: String,
        val: Expr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> Bool {
        guard case .call(.member(.ident(let bufKind), let allocFn), _, let args) = val,
            bufKind == "StackBuf" || bufKind == "HeapBuf", allocFn.hasPrefix("alloc"),
            let lenArg = args.first
        else { return false }
        let lenSMT = lowerExpr(lenArg.value, env: env, ctx: &ctx, hint: .usize)
        let sym = ctx.fresh("\(name)_len")
        ctx.decls.append("(declare-const \(sym) (_ BitVec 64))")
        ctx.assumptions.append("(assert (= \(sym) \(lenSMT)))")
        ctx.spanLengths[name] = sym
        let elemTy: AlType = allocFn.hasSuffix("u64") ? .u64 : (allocFn.hasSuffix("u32") ? .u32 : .u8)
        ctx.spanElemTypes[name] = elemTy
        // Model zero-initialized StackBuf/HeapBuf allocations directly as a QF_ABV extensional constant-zero array!
        let elemSort = smtSort(for: elemTy)
        let elemBits = elemTy.portableBitWidth ?? 8
        ctx.spanArrays[name] = "((as const (Array (_ BitVec 64) \(elemSort))) (_ bv0 \(elemBits)))"
        ctx.usesArrays = true
        env[name] = SMTBinding(smt: sym, type: .span(elemTy))
        return true
    }

    @discardableResult
    private static func bindSliceBinding(
        name: String,
        tyExpr: TypeExpr? = nil,
        val: Expr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> Bool {
        if case .stringLit(let raw) = val {
            var s = raw
            if s.hasPrefix("\""), s.hasSuffix("\""), s.count >= 2 { s = String(s.dropFirst().dropLast()) }
            let sym = ctx.fresh("\(name)_len")
            ctx.decls.append("(declare-const \(sym) (_ BitVec 64))")
            ctx.assumptions.append("(assert (= \(sym) (_ bv\(s.utf8.count) 64)))")
            ctx.spanLengths[name] = sym
            ctx.spanElemTypes[name] = .u8
            env[name] = SMTBinding(smt: sym, type: .span(.u8))
            return true
        }
        if case .arrayLit(let elems) = val {
            let elemTy: AlType =
                if case .named("Span", let args) = tyExpr, let first = args.first {
                    resolveScalarType(first)
                } else {
                    .u64
                }
            let sym = ctx.fresh("\(name)_len")
            ctx.decls.append("(declare-const \(sym) (_ BitVec 64))")
            ctx.assumptions.append("(assert (= \(sym) (_ bv\(elems.count) 64)))")
            ctx.spanLengths[name] = sym
            ctx.spanElemTypes[name] = elemTy
            env[name] = SMTBinding(smt: sym, type: .span(elemTy))
            let arrSym = ctx.spanArray(for: name, elemType: elemTy)
            for (idx, elemExpr) in elems.enumerated() {
                let valSMT = lowerExpr(elemExpr, env: env, ctx: &ctx, hint: elemTy)
                ctx.assumptions.append("(assert (= (select \(arrSym) (_ bv\(idx) 64)) \(valSMT)))")
            }
            return true
        }
        guard case .slice(let base, let startExpr, let endExpr, let inclusive) = val else { return false }
        let baseLen: String? =
            if case .ident(let bName) = base { ctx.spanLengths[bName] } else { nil }
        let elemTy: AlType =
            if case .ident(let bName) = base { ctx.spanElemTypes[bName] ?? .u8 } else { .u8 }
        let loSMT = startExpr.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? "(_ bv0 64)"
        let rawHiSMT = endExpr.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? (baseLen ?? "(_ bv0 64)")
        let effHiSMT: String
        if inclusive {
            // Overflow-free inclusive upper bound: require `rawHi < baseLen` (implies `rawHi + 1 <= baseLen` without wrap!)
            if let baseLen {
                ctx.addSafety(name: "span_slice_in_bounds", condition: "(bvult \(rawHiSMT) \(baseLen))")
            }
            ctx.addSafety(name: "span_slice_order", condition: "(bvule \(loSMT) \(rawHiSMT))")
            effHiSMT = "(bvadd \(rawHiSMT) (_ bv1 64))"
        } else {
            ctx.addSafety(name: "span_slice_order", condition: "(bvule \(loSMT) \(rawHiSMT))")
            if let baseLen {
                ctx.addSafety(name: "span_slice_in_bounds", condition: "(bvule \(rawHiSMT) \(baseLen))")
            }
            effHiSMT = rawHiSMT
        }
        let sym = ctx.fresh("\(name)_len")
        ctx.decls.append("(declare-const \(sym) (_ BitVec 64))")
        ctx.assumptions.append("(assert (= \(sym) (bvsub \(effHiSMT) \(loSMT))))")
        ctx.spanLengths[name] = sym
        ctx.spanElemTypes[name] = elemTy
        if case .ident(let bName) = base {
            if let parentOrigin = ctx.spanSliceOrigins[bName] {
                ctx.spanSliceOrigins[name] = (parentOrigin.base, "(bvadd \(parentOrigin.offsetSMT) \(loSMT))")
            } else {
                ctx.spanSliceOrigins[name] = (bName, loSMT)
            }
        }
        env[name] = SMTBinding(smt: sym, type: .span(elemTy))
        return true
    }

    static func lowerStmt(
        _ stmt: Stmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) -> String? {
        switch stmt {
            case .letBind(let name, let tyExpr, let val), .asyncLetBind(let name, let tyExpr, let val),
                .ghostBind(let name, let tyExpr, let val),
                .varBind(let name, let tyExpr, let val):
                if case .call(.ident(let sName), _, _) = val,
                    let layout = ctx.structLayouts[sName],
                    bindStructConstruction(val, layout: layout, prefix: name, env: &env, ctx: &ctx)
                {
                    return nil
                }
                if bindBufAllocation(name: name, val: val, env: &env, ctx: &ctx) { return nil }
                if bindSliceBinding(name: name, tyExpr: tyExpr, val: val, env: &env, ctx: &ctx) { return nil }
                if case .named(let sName, _) = tyExpr,
                    let layout = ctx.structLayouts[sName]
                {
                    let structTy: AlType = .structType(sName)
                    let lowered = lowerExpr(val, env: env, ctx: &ctx, hint: structTy)
                    env[name] = SMTBinding(smt: lowered, type: structTy)
                    for field in layout.fields {
                        let fSym = ctx.havoc(field.type, prefix: "\(name)_\(field.name)")
                        env["\(name).\(field.name)"] = SMTBinding(smt: fSym, type: field.type)
                    }
                    return nil
                }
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
                emitAssignOverflowCheck(op: op, lhs: prev.smt, rhs: rhs, type: prev.type, ctx: &ctx)
                let combined = lowerAssignOp(op, lhs: prev.smt, rhs: rhs)
                let sym = ctx.fresh(target)
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: prev.type)))")
                ctx.assumptions.append("(assert (= \(sym) \(combined)))")
                env[target] = SMTBinding(smt: sym, type: prev.type)
                return nil
            case .returnStmt, .expr:
                return nil  // lowered path-sensitively by `lowerPathStmt`
            case .forCond(let loop):
                emitLoopTerminationCheck(loop, env: &env, ctx: &ctx)
                return nil
            case .forRange(let loop):
                emitForRangeBoundsCheck(loop, env: &env, ctx: &ctx)
                return nil
            case .forIn(let loop):
                lowerForInBoundsCheck(loop, env: &env, ctx: &ctx)
                return nil
            case .indexAssign(let target, let idx, let val):
                let idxSMT = lowerExpr(idx, env: env, ctx: &ctx, hint: .usize)
                if let lenSym = ctx.spanLengths[target] {
                    ctx.addSafety(name: "span_index_in_bounds", condition: "(bvult \(idxSMT) \(lenSym))")
                }
                let elemTy = ctx.spanElemTypes[target] ?? .u8
                let valSMT = lowerExpr(val, env: env, ctx: &ctx, hint: elemTy)
                let prevArr = ctx.spanArray(for: target, elemType: elemTy)
                ctx.spanArrays[target] = "(store \(prevArr) \(idxSMT) \(valSMT))"
                return nil
            case .memberAssign:
                lowerMemberAssignStmt(stmt, env: &env, ctx: &ctx, targetType: targetType)
                return nil
            case .deferStmt, .throwStmt, .breakStmt, .continueStmt:
                return nil
        }
    }

    static func lowerAssignOp(_ op: AssignOp, lhs: String, rhs: String) -> String {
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

    private static func lowerMemberAssignStmt(
        _ stmt: Stmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) {
        guard case .memberAssign(let target, let field, let op, let val) = stmt else { return }
        if let owner = resolveStructOwner(name: target, env: env, ctx: ctx),
            let setterEntry = ctx.functions["\(owner).__set_\(field)"]
        {
            lowerComputedSetter(
                ComputedSetterRequest(
                    target: target,
                    owner: owner,
                    field: field,
                    op: op,
                    val: val,
                    entry: setterEntry
                ),
                env: &env,
                ctx: &ctx
            )
            return
        }
        let key = "\(target).\(field)"
        let binding = env[key]
        let varType = binding?.type ?? inferExprType(val, env: env, hint: targetType)
        let rhsSMT = lowerExpr(val, env: env, ctx: &ctx, hint: varType)
        let combined = binding.map { lowerAssignOp(op, lhs: $0.smt, rhs: rhsSMT) } ?? rhsSMT
        let sym = ctx.fresh("f_\(target)_\(field)")
        ctx.decls.append("(declare-const \(sym) \(smtSort(for: varType)))")
        ctx.assumptions.append("(assert (= \(sym) \(combined)))")
        env[key] = SMTBinding(smt: sym, type: varType)

        // Observable struct equality-cutoff tracking: bump __obs_version & set field bit iff value changed!
        updateObservableSMTState(
            target: target,
            field: field,
            newSym: sym,
            prev: binding,
            env: &env,
            ctx: &ctx
        )
    }

    static func inferExprType(
        _ expr: Expr,
        env: [String: SMTBinding],
        hint: AlType,
        functions: [String: (decl: FunctionDecl, sig: FunctionSignature)] = [:]
    ) -> AlType {
        switch expr {
            case .ident(let name):
                if let ty = env[name]?.type { return ty }
                if let constEntry = functions["__const_\(name)"] { return constEntry.sig.returnType }
                return hint
            case .member(.ident(let base), let field):
                if let fieldBinding = env["\(base).\(field)"] { return fieldBinding.type }
                if let constEntry = functions["\(base).__const_\(field)"] { return constEntry.sig.returnType }
                if field == "count", env[base] != nil { return .usize }
                if let baseTy = env[base]?.type {
                    let owner: String?
                    switch baseTy.unwrappedSecret {
                        case .structType(let n), .linear(let n): owner = n
                        default: owner = nil
                    }
                    if let owner, let getter = functions["\(owner).__get_\(field)"] {
                        return getter.sig.returnType
                    }
                }
                return hint
            case .index(.ident(let base), _):
                if case .span(let elem) = env[base]?.type.unwrappedSecret { return elem }
                return .u8
            case .boolLit: return .bool
            case .charLit: return .u8
            case .intLit: return hint.isInt ? hint : .i32
            case .cast(_, let ty): return resolveScalarType(ty)
            case .call(.member(.ident("RawBuf"), let m), let gArgs, _):
                if m == "load", let first = gArgs.first { return resolveScalarType(first) }
                return m == "load_u8" || m == "str_byte" ? .u8 : .u64
            case .call(.member(.ident("ObjC"), let m), _, _):
                return m == "load_u32" ? .u32 : .u64
            case .call(.ident(let fnName), _, _):
                return functions[fnName]?.sig.returnType ?? hint
            case .call(.member(.ident(let typeName), let methodName), _, _):
                return functions["\(typeName).\(methodName)"]?.sig.returnType ?? hint
            case .unary(let op, let inner):
                return op == .not ? .bool : inferExprType(inner, env: env, hint: hint, functions: functions)
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv: return .bool
                    default:
                        if isLiteralOnlyExpr(lhs) {
                            return inferExprType(rhs, env: env, hint: hint, functions: functions)
                        }
                        return inferExprType(lhs, env: env, hint: hint, functions: functions)
                }
            case .ifExpr(_, let thenB, let elseB):
                // The first result that is not literal-only carries the type (`c ? 7 : x` has x's type).
                let results = [thenB.trailingExpr, elseB?.trailingExpr].compactMap(\.self)
                guard let typed = results.first(where: { !isLiteralOnlyExpr($0) }) ?? results.first else { return hint }
                return inferExprType(typed, env: env, hint: hint, functions: functions)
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
            case .ident(let name):
                return lowerIdentOrConst(name, env: env, ctx: &ctx)
            case .member(.ident(let base), let field):
                return lowerMemberOrConst(base: base, field: field, env: env, ctx: &ctx, hint: hint)
            case .index(.ident(let base), let idx):
                let idxSMT = lowerExpr(idx, env: env, ctx: &ctx, hint: .usize)
                if let lenSym = ctx.spanLengths[base] {
                    ctx.addSafety(name: "span_index_in_bounds", condition: "(bvult \(idxSMT) \(lenSym))")
                }
                let elemTy = ctx.spanElemTypes[base] ?? hint
                if let origin = ctx.spanSliceOrigins[base] {
                    let rootArr = ctx.spanArray(for: origin.base, elemType: elemTy)
                    return "(select \(rootArr) (bvadd \(origin.offsetSMT) \(idxSMT)))"
                }
                let arrSym = ctx.spanArray(for: base, elemType: elemTy)
                return "(select \(arrSym) \(idxSMT))"
            case .range(let startExpr, let endExpr, let inclusive):
                let loSMT = lowerExpr(startExpr, env: env, ctx: &ctx, hint: .usize)
                let hiSMT = lowerExpr(endExpr, env: env, ctx: &ctx, hint: .usize)
                ctx.addSafety(name: "range_order", condition: "(bvule \(loSMT) \(hiSMT))")
                let effHi = inclusive ? "(bvadd \(hiSMT) (_ bv1 64))" : hiSMT
                return "(bvsub \(effHi) \(loSMT))"
            case .arrayLit(let elems):
                return "(_ bv\(elems.count) 64)"
            case .dictLit(let entries):
                return "(_ bv\(entries.count) 64)"
            case .spread(let inner):
                return lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
            case .slice(let base, let startExpr, let endExpr, let inclusive):
                let baseLen: String? =
                    if case .ident(let bName) = base { ctx.spanLengths[bName] } else { nil }
                let loSMT = startExpr.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? "(_ bv0 64)"
                let rawHiSMT =
                    endExpr.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? (baseLen ?? "(_ bv0 64)")
                let effHiSMT = inclusive ? "(bvadd \(rawHiSMT) (_ bv1 64))" : rawHiSMT
                ctx.addSafety(name: "span_slice_order", condition: "(bvule \(loSMT) \(effHiSMT))")
                if let baseLen {
                    ctx.addSafety(name: "span_slice_in_bounds", condition: "(bvule \(effHiSMT) \(baseLen))")
                }
                return "(bvsub \(effHiSMT) \(loSMT))"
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
            case .ifExpr, .switchExpr, .block:
                // Value position: writes in branches are havocked by the enclosing statement.
                var scratch = env
                let base = ctx.pathGuard.count
                let value = lowerValueControl(expr, env: &scratch, ctx: &ctx, hint: hint).value
                _ = popGuards(to: base, ctx: &ctx)
                return value
            case .call(let callee, let gArgs, let args):
                return lowerCall(callee: callee, genericArgs: gArgs, args: args, env: env, ctx: &ctx, hint: hint)
            case .awaitExpr(let inner), .moveExpr(let inner), .mutExpr(let inner), .tryExpr(let inner),
                .tryPropagate(let inner):
                return lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
            default:
                // Floats, strings, closures, struct literals…: not modelled, so unconstrained.
                return ctx.havoc(hint, prefix: "unmodelled")
        }
    }
}

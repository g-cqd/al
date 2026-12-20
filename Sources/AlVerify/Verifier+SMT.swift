internal import AlCheck
internal import AlParse

extension Verifier {
    /// Safety obligations plus `ensures` / protocol laws checked on every normal-return exit under that
    /// exit's path condition and state.
    static func gatherObligations(
        fn: FunctionDecl,
        protocolLaws: [(proto: String, ensures: [Expr])],
        exits: [ExitRecord],
        returnType: AlType,
        entryEnv: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> [SMTObligation] {
        var obligations = ctx.safetyObligations
        gatherInvariantExitObligations(fn: fn, exits: exits, ctx: &ctx, into: &obligations)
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
            var exitEnv = ownedParametersAtEntry(fn.params, exitEnv: exit.env, entryEnv: entryEnv)
            if let value = exit.value { exitEnv["result"] = SMTBinding(smt: value, type: returnType) }
            ctx.spanArrays = exit.spanArrays
            for post in postconditions {
                let formula = lowerExpr(post.expr, env: exitEnv, ctx: &ctx, hint: .bool)
                let guarded = exit.guardFormula == "true" ? formula : "(=> \(exit.guardFormula) \(formula))"
                obligations.append(
                    SMTObligation(name: post.name, formula: guarded, assumptionPrefix: ctx.assumptions.count)
                )
            }
        }
        ctx.spanArrays = savedArrays
        return obligations
    }

    /// An owned (`consuming` / `move`) parameter is the callee's own copy and may be reassigned (SE-0377), but the caller
    /// only ever sees the argument: in a postcondition it names its entry value, like any other by-value parameter.
    private static func ownedParametersAtEntry(
        _ params: [ParamDecl],
        exitEnv: [String: SMTBinding],
        entryEnv: [String: SMTBinding]
    ) -> [String: SMTBinding] {
        var env = exitEnv
        for param in params where param.mode == .move {
            for (key, binding) in entryEnv where key == param.name || key.hasPrefix("\(param.name).") {
                env[key] = binding
            }
        }
        return env
    }

    static func smtSort(for type: AlType) -> String {
        if let width = type.portableBitWidth { return "(_ BitVec \(width))" }
        if case .enumType = type.unwrappedSecret { return "(_ BitVec 8)" }
        if case .span = type.unwrappedSecret { return "(_ BitVec 64)" }
        if case .simd = type.unwrappedSecret { return "(_ BitVec 64)" }
        return "Bool"
    }

    /// Bit width of the SMT value a `type` lowers to: its integer width, 8 for an enum tag, otherwise 32.
    static func smtValueWidth(_ type: AlType) -> Int {
        if let width = type.portableBitWidth { return width }
        if case .enumType = type.unwrappedSecret { return 8 }
        return 32
    }

    static func bvConst(_ value: Int64, width: Int) -> String {
        bvConst(LiteralInt(value), width: width)
    }

    /// A bit-vector constant of any width: the value's low `width` bits in two's complement.
    static func bvConst(_ value: LiteralInt, width: Int) -> String {
        let bits = LiteralInt(limbs: value.twosComplement(width: width), isNegative: false)
        return "(_ bv\(bits.description) \(width))"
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
                return bindStructConstant(expr, layout: layout, prefix: prefix, env: &env, ctx: &ctx)
        }
        if prefix != "result" {
            env[prefix] = SMTBinding(smt: prefix, type: .structType(layout.name))
        }
        let fieldTypes = Dictionary(uniqueKeysWithValues: layout.fields.map { ($0.name, $0.type) })
        for (idx, arg) in args.enumerated() {
            let fieldName = arg.label ?? (idx < layout.fields.count ? layout.fields[idx].name : nil)
            guard let fieldName, let fTy = fieldTypes[fieldName] else { continue }
            if let innerLayout =
                scalarStructLayout(for: fTy, layouts: ctx.structLayouts)
                ?? structLayoutForNested(fTy, layouts: ctx.structLayouts)
            {
                if !bindStructConstruction(
                    arg.value,
                    layout: innerLayout,
                    prefix: "\(prefix).\(fieldName)",
                    env: &env,
                    ctx: &ctx
                ) {
                    _ = lowerExpr(arg.value, env: env, ctx: &ctx, hint: fTy)
                }
                continue
            }
            let lowered = lowerExpr(arg.value, env: env, ctx: &ctx, hint: fTy)
            guard fTy.portableBitWidth != nil || fTy.unwrappedSecret == .bool else { continue }
            if prefix == "result" {
                env["result.\(fieldName)"] = SMTBinding(smt: lowered, type: fTy)
            } else {
                let safePrefix = prefix.split(separator: ".").joined(separator: "_")
                let fSym = ctx.fresh("f_\(safePrefix)_\(fieldName)")
                ctx.decls.append("(declare-const \(fSym) \(smtSort(for: fTy)))")
                ctx.assumptions.append("(assert (= \(fSym) \(lowered)))")
                env["\(prefix).\(fieldName)"] = SMTBinding(smt: fSym, type: fTy)
            }
        }
        checkStructConstructionInvariants(typeName: layout.name, prefix: prefix, env: env, ctx: &ctx)
        return true
    }

    /// The element type a `StackBuf`/`HeapBuf` allocation method produces (`alloc_u64` -> `u64`, `mmap` -> `u8`).
    /// Must agree with the code generator: modelling an `i64` buffer as bytes would let proofs reason about the
    /// wrong values.
    static func bufferElementType(_ method: String) -> AlType? {
        switch method {
            case "alloc", "mmap": .u8
            case "alloc_u32": .u32
            case "alloc_u64", "mmap_u64": .u64
            case "alloc_i64": .i64
            case "alloc_f32": .f32
            case "alloc_f64": .f64
            default: nil
        }
    }

    @discardableResult
    private static func bindBufAllocation(
        name: String,
        val: Expr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> Bool {
        guard case .call(.member(.ident(let bufKind), let allocFn), _, let args) = val,
            bufKind == "StackBuf" || bufKind == "HeapBuf",
            allocFn.hasPrefix("alloc") || (bufKind == "HeapBuf" && allocFn.hasPrefix("mmap")),
            let elemTy = bufferElementType(allocFn), elemTy.portableBitWidth != nil,
            let lenArg = args.first
        else { return false }
        let lenSMT = lowerExpr(lenArg.value, env: env, ctx: &ctx, hint: .usize)
        let sym = ctx.fresh("\(name)_len")
        ctx.decls.append("(declare-const \(sym) (_ BitVec 64))")
        ctx.assumptions.append("(assert (= \(sym) \(lenSMT)))")
        ctx.spanLengths[name] = sym
        ctx.spanElemTypes[name] = elemTy
        // Model zero-initialized StackBuf/HeapBuf allocations directly as a QF_ABV extensional constant-zero array!
        let elemSort = smtSort(for: elemTy)
        let elemBits = elemTy.portableBitWidth ?? 8
        ctx.spanArrays[name] = "((as const (Array (_ BitVec 64) \(elemSort))) (_ bv0 \(elemBits)))"
        ctx.usesArrays = true
        env[name] = SMTBinding(smt: sym, type: .span(elemTy))
        return true
    }

    private static func declareFreshSpan(
        name: String,
        elemTy: AlType,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> String {
        let sym = ctx.fresh("\(name)_len")
        ctx.decls.append("(declare-const \(sym) (_ BitVec 64))")
        ctx.spanLengths[name] = sym
        ctx.spanElemTypes[name] = elemTy
        env[name] = SMTBinding(smt: sym, type: .span(elemTy))
        return sym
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
            let sym = declareFreshSpan(name: name, elemTy: .u8, env: &env, ctx: &ctx)
            ctx.assumptions.append("(assert (= \(sym) (_ bv\(StringLiteral.byteCount(raw)) 64)))")
            return true
        }
        if case .arrayLit(let elems) = val {
            let elemTy: AlType =
                if case .named("Span", let args) = tyExpr, let first = args.first {
                    resolveScalarType(first)
                } else {
                    .u64
                }
            let sym = declareFreshSpan(name: name, elemTy: elemTy, env: &env, ctx: &ctx)
            ctx.assumptions.append("(assert (= \(sym) (_ bv\(elems.count) 64)))")
            let arrSym = ctx.spanArray(for: name, elemType: elemTy)
            for (idx, elemExpr) in elems.enumerated() {
                let valSMT = lowerExpr(elemExpr, env: env, ctx: &ctx, hint: elemTy)
                ctx.assumptions.append("(assert (= (select \(arrSym) (_ bv\(idx) 64)) \(valSMT)))")
            }
            return true
        }
        if case .member(_, "utf8") = val {
            _ = declareFreshSpan(name: name, elemTy: .u8, env: &env, ctx: &ctx)
            return true
        }
        if case .slice = val {
            return bindSliceRange(name: name, sliceExpr: val, env: &env, ctx: &ctx)
        }
        if case .named("Span", let args) = tyExpr {
            let elemTy: AlType = args.first.map(resolveScalarType) ?? .u8
            _ = declareFreshSpan(name: name, elemTy: elemTy, env: &env, ctx: &ctx)
            return true
        }
        return false
    }

    private static func bindSliceRange(
        name: String,
        sliceExpr: Expr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> Bool {
        guard case .slice(let base, let startExpr, let endExpr, let inclusive) = sliceExpr else { return false }
        let baseLen: String? = if case .ident(let bName) = base { ctx.spanLengths[bName] } else { nil }
        let elemTy: AlType = if case .ident(let bName) = base { ctx.spanElemTypes[bName] ?? .u8 } else { .u8 }
        let loSMT = startExpr.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? "(_ bv0 64)"
        let rawHiSMT = endExpr.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? (baseLen ?? "(_ bv0 64)")
        let effHiSMT: String
        if inclusive {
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
        let sym = declareFreshSpan(name: name, elemTy: elemTy, env: &env, ctx: &ctx)
        ctx.assumptions.append("(assert (= \(sym) (bvsub \(effHiSMT) \(loSMT))))")
        if case .ident(let bName) = base {
            if let parentOrigin = ctx.spanSliceOrigins[bName] {
                ctx.spanSliceOrigins[name] = (parentOrigin.base, "(bvadd \(parentOrigin.offsetSMT) \(loSMT))")
            } else {
                ctx.spanSliceOrigins[name] = (bName, loSMT)
            }
        }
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
                    bindConstructedStruct(name: name, value: val, layout: layout, env: &env, ctx: &ctx)
                {
                    env[name] = SMTBinding(smt: name, type: .structType(sName))
                    return nil
                }
                if bindLocalToStructConstant(name: name, value: val, env: &env, ctx: &ctx) { return nil }
                if bindBufAllocation(name: name, val: val, env: &env, ctx: &ctx)
                    || bindSliceBinding(name: name, tyExpr: tyExpr, val: val, env: &env, ctx: &ctx)
                {
                    clearFields(of: name, env: &env)  // a new binding hides every field of an outer `name`
                    return nil
                }
                let annotated: String? = if case .named(let n, _) = tyExpr { n } else { nil }
                let untyped = tyExpr == nil ? evidentStructType(val, env: env, ctx: ctx) : nil
                if let sName = annotated ?? untyped,
                    let layout = ctx.structLayouts[sName]
                {
                    let structTy: AlType = .structType(sName)
                    let lowered = lowerExpr(val, env: env, ctx: &ctx, hint: structTy)
                    env[name] = SMTBinding(smt: lowered, type: structTy)
                    bindStructFields(prefix: name, from: val, value: lowered, layout: layout, env: &env, ctx: &ctx)
                    return nil
                }
                let ty = tyExpr.map(resolveScalarType) ?? inferExprType(val, env: env, hint: targetType)
                let lowered = lowerCoercedExpr(val, env: env, ctx: &ctx, targetType: ty)
                let sym = ctx.fresh(name)
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: ty)))")
                ctx.assumptions.append("(assert (= \(sym) \(lowered)))")
                env[name] = SMTBinding(smt: sym, type: ty)
                clearFields(of: name, env: &env)
                return nil
            case .assign(let target, let op, let val):
                guard let prev = env[target] else { return nil }
                if case .structType(let sName) = prev.type.unwrappedSecret, let layout = ctx.structLayouts[sName] {
                    assignStructValue(target: target, value: val, type: prev.type, layout: layout, env: &env, ctx: &ctx)
                    return nil
                }
                let rhs = lowerCoercedExpr(val, env: env, ctx: &ctx, targetType: prev.type)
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
                let valSMT = lowerCoercedExpr(val, env: env, ctx: &ctx, targetType: elemTy)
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
        if let place = computedSetterPlace(target: target, field: field, env: env, ctx: ctx) {
            lowerComputedSetter(
                ComputedSetterRequest(
                    target: place.base,
                    owner: place.owner,
                    field: place.property,
                    op: op,
                    val: val,
                    entry: place.entry
                ),
                env: &env,
                ctx: &ctx
            )
            return
        }
        let key = "\(target).\(field)"
        // A struct-typed field: every nested `target.field.<f>` binding is replaced.
        if op == .set, let layout = structFieldLayout(target: target, path: field, env: env, ctx: ctx) {
            assignStructValue(
                target: key,
                value: val,
                type: .structType(layout.name),
                layout: layout,
                env: &env,
                ctx: &ctx
            )
            return
        }
        let binding = env[key]
        let varType = binding?.type ?? inferExprType(val, env: env, hint: targetType)
        let rhsSMT = lowerCoercedExpr(val, env: env, ctx: &ctx, targetType: varType)
        if let prev = binding {
            emitAssignOverflowCheck(op: op, lhs: prev.smt, rhs: rhsSMT, type: varType, ctx: &ctx)
        } else if op == .add || op == .sub || op == .mul {
            let havocLHS = ctx.havoc(varType, prefix: "m_lhs")
            emitAssignOverflowCheck(op: op, lhs: havocLHS, rhs: rhsSMT, type: varType, ctx: &ctx)
        }
        let combined = binding.map { lowerAssignOp(op, lhs: $0.smt, rhs: rhsSMT) } ?? rhsSMT
        let safeField = field.split(separator: ".").joined(separator: "_")
        let sym = ctx.fresh("f_\(target)_\(safeField)")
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

    static func lowerExpr(
        _ expr: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType = .i32
    ) -> String {
        if !ctx.selfChangesWithinExpression, let owner = ctx.enclosingType,
            ctx.structLayouts[owner]?.isActor == true, containsAwait(expr)
        {
            ctx.selfChangesWithinExpression = true
            defer { ctx.selfChangesWithinExpression = false }
            return lowerExpr(expr, env: env, ctx: &ctx, hint: hint)
        }
        let width = hint.portableBitWidth ?? 32
        switch expr {
            case .intLit(let val): return bvConst(val, width: width)
            case .bigIntLit(let val): return bvConst(val, width: width)
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return bvConst(Int64(c), width: 8)
            case .ident(let name):
                return lowerIdentOrConst(name, env: env, ctx: &ctx)
            case .member(.ident(let base), let field):
                return lowerMemberOrConst(base: base, field: field, env: env, ctx: &ctx, hint: hint)
            case .member(let baseExpr, let field):
                if let key = flattenMemberPath(baseExpr, tail: field), let nested = env[key] {
                    if ctx.selfChangesWithinExpression, key.hasPrefix("self.") {
                        return ctx.havoc(nested.type, prefix: "await_self")
                    }
                    return nested.smt
                }
                if let value = lowerConstantField(of: baseExpr, path: field, env: env, ctx: &ctx) { return value }
                return ctx.havoc(hint, prefix: "nested_member")
            case .index(.ident(let base), let idx):
                return lowerIndexExpr(base: base, idx: idx, env: env, ctx: &ctx, hint: hint)
            case .range(let startExpr, let endExpr, let inclusive):
                let loSMT = lowerExpr(startExpr, env: env, ctx: &ctx, hint: .usize)
                let hiSMT = lowerExpr(endExpr, env: env, ctx: &ctx, hint: .usize)
                ctx.addSafety(name: "range_order", condition: "(bvule \(loSMT) \(hiSMT))")
                return "(bvsub \(inclusive ? "(bvadd \(hiSMT) (_ bv1 64))" : hiSMT) \(loSMT))"
            case .arrayLit(let elems):
                return "(_ bv\(elems.count) 64)"
            case .dictLit(let entries):
                return "(_ bv\(entries.count) 64)"
            case .tupleLit(let elems):
                return "(_ bv\(elems.count) 64)"
            case .spread(let inner):
                return lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
            case .slice(let base, let startExpr, let endExpr, let inclusive):
                return lowerSliceExpr(
                    base: base,
                    start: startExpr,
                    end: endExpr,
                    inclusive: inclusive,
                    env: env,
                    ctx: &ctx
                )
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

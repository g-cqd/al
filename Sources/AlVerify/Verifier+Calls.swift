internal import AlCheck
internal import AlParse

extension Verifier {
    static func lowerCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        if let builtin = lowerBuiltinCall(
            callee: callee,
            genericArgs: genericArgs,
            args: args,
            env: env,
            ctx: &ctx,
            hint: hint
        ) {
            return builtin
        }
        var instanceEnv = env
        if let value = lowerInstanceMethodCall(callee: callee, args: args, env: &instanceEnv, ctx: &ctx, hint: hint) {
            // Value position: `mut self` write-back is dropped here and havocked by the enclosing statement.
            return value
        }
        guard let key = resolveCalleeKey(callee: callee, ctx: ctx), let entry = ctx.functions[key] else {
            // Unknown callee: its result is unconstrained (never a constant), and span arguments it
            // could mutate are havocked.
            havocMutSpanArgs(args: args, ctx: &ctx)
            return ctx.havoc(hint, prefix: "unknown_call")
        }
        if entry.decl.isNative || ctx.inlineDepth >= 3 {
            return lowerOpaqueCall(key: key, entry: entry, args: args, env: env, ctx: &ctx, hint: hint)
        }
        return lowerInlinedCall(
            InlineCall(key: key, entry: entry, args: args, selfBindings: [:]),
            env: env,
            ctx: &ctx,
            hint: hint
        )
        .value
    }

    struct InlineCall {
        let key: String
        let entry: (decl: FunctionDecl, sig: FunctionSignature)
        let args: [CallArg]
        /// `self` and `self.<field>` bindings for instance-method calls (empty for static calls).
        let selfBindings: [String: SMTBinding]
    }

    /// Inlines a callee body: binds parameters (aliasing span arguments), lowers the body with every
    /// return path merged, and copies `mut` span contents back to the caller. Returns the call value and
    /// the callee's post-state (for `mut self` write-back).
    static func lowerInlinedCall(
        _ call: InlineCall,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> (value: String, postEnv: [String: SMTBinding]) {
        let entry = call.entry
        let prevSpanLengths = ctx.spanLengths
        let prevSpanElemTypes = ctx.spanElemTypes
        let prevSpanArrays = ctx.spanArrays
        var subEnv = call.selfBindings
        var callSpanArrays: [String: String] = [:]
        var mutSpanOutArgs: [(param: String, callerArg: String)] = []
        let params = zip(entry.decl.params, entry.sig.params).filter { $0.0.name != "self" }
        for ((param, pTy), arg) in zip(params, call.args) {
            // A literal passed to a span parameter is a span of known length (its contents are not modelled).
            let lowered: String =
                if case .span = pTy.unwrappedSecret, let count = literalSpanCount(arg.value) {
                    "(_ bv\(count) 64)"
                } else {
                    lowerExpr(arg.value, env: env, ctx: &ctx, hint: pTy)
                }
            subEnv[param.name] = SMTBinding(smt: lowered, type: pTy)
            if case .span(let elem) = pTy.unwrappedSecret {
                ctx.spanLengths[param.name] = lowered
                ctx.spanElemTypes[param.name] = elem
                if let argIdent = extractSpanIdent(arg.value) {
                    callSpanArrays[param.name] = ctx.spanArray(for: argIdent, elemType: elem)
                    if param.mode == .mut {
                        mutSpanOutArgs.append((param: param.name, callerArg: argIdent))
                    }
                }
            }
        }
        ctx.spanArrays = callSpanArrays

        defer {
            let postCallArrays = ctx.spanArrays
            ctx.spanLengths = prevSpanLengths
            ctx.spanElemTypes = prevSpanElemTypes
            ctx.spanArrays = prevSpanArrays
            for link in mutSpanOutArgs {
                if let updated = postCallArrays[link.param] {
                    ctx.spanArrays[link.callerArg] = updated
                }
            }
        }

        let safeKey = String(call.key.map { $0 == "." ? "_" : $0 })
        let prevEnc = ctx.enclosingType
        if call.key.contains(".") { ctx.enclosingType = String(call.key.split(separator: ".").first ?? "") }
        defer { ctx.enclosingType = prevEnc }

        // Modular verification for void callees with their own `spec`: check `requires`, havoc `mut` spans.
        if entry.sig.returnType == .void, let spec = entry.decl.spec, call.selfBindings.isEmpty {
            for req in spec.requires {
                let reqSMT = lowerExpr(req, env: subEnv, ctx: &ctx, hint: .bool)
                ctx.addSafety(name: "callee_requires_\(safeKey)", condition: reqSMT)
            }
            for link in mutSpanOutArgs {
                ctx.havocSpanContents(link.param, elemType: ctx.spanElemTypes[link.param] ?? .u8)
            }
            return (bvConst(0, width: hint.portableBitWidth ?? 32), subEnv)
        }

        if call.selfBindings.isEmpty,
            let summary = tryModularSummary(
                key: call.key,
                entry: entry,
                args: call.args,
                callerEnv: env,
                mutSpanOutArgs: mutSpanOutArgs,
                subEnv: &subEnv,
                ctx: &ctx,
                hint: hint
            )
        {
            return (summary, subEnv)
        }

        // Check `callee_requires` at inlined call sites ONLY when the caller is not already guaranteed
        // by inlining the body's own safety obligations: specifically when the callee has explicit
        // `requires` predicates (e.g., refinement subtypes `Port` where `p >= 1`). Note that
        // `callee_requires` fires before body obligations, so we emit it AFTER body lowering so
        // body-level obligations like `span_index_in_bounds` retain priority when both fail.
        ctx.inlineDepth += 1
        let res = lowerFunctionBody(entry.decl.body, env: &subEnv, ctx: &ctx, returnType: entry.sig.returnType)
        ctx.inlineDepth -= 1
        if call.selfBindings.isEmpty, let spec = entry.decl.spec {
            for req in spec.requires {
                let reqSMT = lowerExpr(req, env: subEnv, ctx: &ctx, hint: .bool)
                ctx.addSafety(name: "callee_requires_\(safeKey)", condition: reqSMT)
            }
        }
        return (res, subEnv)
    }

    /// Contract-only lowering for callees whose body is not inlined (native FFI, or past the inline depth):
    /// checks `requires` at the call site, havocs the result and every `mut Span` argument, and assumes
    /// `ensures` on the havocked result when the callee states one.
    private static func lowerOpaqueCall(
        key: String,
        entry: (decl: FunctionDecl, sig: FunctionSignature),
        args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        var subEnv: [String: SMTBinding] = [:]
        for (param, (arg, pTy)) in zip(entry.decl.params, zip(args, entry.sig.params)) {
            subEnv[param.name] = SMTBinding(smt: lowerExpr(arg.value, env: env, ctx: &ctx, hint: pTy), type: pTy)
        }
        let safeKey = String(key.map { $0 == "." ? "_" : $0 })
        let prevEnc = ctx.enclosingType
        if key.contains(".") { ctx.enclosingType = String(key.split(separator: ".").first ?? "") }
        defer { ctx.enclosingType = prevEnc }
        if let spec = entry.decl.spec {
            for req in spec.requires {
                let reqSMT = lowerExpr(req, env: subEnv, ctx: &ctx, hint: .bool)
                ctx.addSafety(name: "callee_requires_\(safeKey)", condition: reqSMT)
            }
        }
        havocMutSpanArgs(args: args, ctx: &ctx)
        let retTy = entry.sig.returnType
        guard retTy != .void else { return bvConst(0, width: hint.portableBitWidth ?? 32) }
        let resultTy: AlType = (retTy.portableBitWidth != nil || retTy.unwrappedSecret == .bool) ? retTy : hint
        let resSym = ctx.havoc(resultTy, prefix: "opaque_\(safeKey)")
        // A callee's `ensures` is a fact only when it is trusted (native FFI) or proven, and never when the
        // contract itself is contradictory: assuming one would make everything after the call provable.
        let trusted = entry.decl.isNative || ctx.verifiedFunctions.contains(key)
        if let spec = entry.decl.spec, !spec.ensures.isEmpty, trusted, !ctx.contradictoryContracts.contains(key),
            retTy.portableBitWidth != nil || retTy.unwrappedSecret == .bool
        {
            subEnv["result"] = SMTBinding(smt: resSym, type: retTy)
            let ensSMT = spec.ensures.map { lowerExpr($0, env: subEnv, ctx: &ctx, hint: .bool) }
            if ctx.verifiedFunctions.contains(key) {
                for formula in ensSMT { ctx.assume(formula) }
            } else {
                ctx.assumeTrustedContract(of: key, ensSMT)  // native: must be satisfiable at this call
            }
        }
        return resSym
    }

    /// Any `mut` span argument passed to code the encoder does not see has unknown contents afterwards.
    static func havocMutSpanArgs(args: [CallArg], ctx: inout SMTContext) {
        for arg in args where arg.mode == .mut {
            if let ident = extractSpanIdent(arg.value), let elem = ctx.spanElemTypes[ident] {
                ctx.havocSpanContents(ident, elemType: elem)
            }
        }
    }

    private static func extractSpanIdent(_ expr: Expr) -> String? {
        switch expr {
            case .ident(let n): return n
            case .mutExpr(let inner), .moveExpr(let inner): return extractSpanIdent(inner)
            default: return nil
        }
    }

    private static func lowerBuiltinCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String? {
        if case .member(.genericType(let simdBase, _), "load") = callee,
            simdBase == "Simd2" || simdBase == "Simd4" || simdBase == "Simd16",
            args.count >= 2
        {
            emitSimdSpanBoundsCheck(
                spanArg: args[0].value,
                idxArg: args[1].value,
                name: "simd_load_in_bounds",
                env: env,
                ctx: &ctx
            )
            return ctx.havoc(hint, prefix: "simd_ld")
        }
        if case .member(let recv, "store") = callee, args.count >= 2 {
            // Lower receiver first (so nested `.load(...)` inside `Simd16.load(...).xor(...).store(...)` is checked!),
            // then assert 16-byte SIMD store bounds and havoc mutated span contents!
            _ = lowerExpr(recv, env: env, ctx: &ctx, hint: .u64)
            emitSimdSpanBoundsCheck(
                spanArg: args[0].value,
                idxArg: args[1].value,
                name: "simd_store_in_bounds",
                env: env,
                ctx: &ctx
            )
            if let spanName = extractSpanIdent(args[0].value), let elem = ctx.spanElemTypes[spanName] {
                ctx.havocSpanContents(spanName, elemType: elem)
            }
            return "(_ bv0 64)"
        }
        if case .member(let recv, let method) = callee, method != "store" {
            // If the receiver itself is a chained SIMD call (`Simd4<u32>.load(...).lane(0)` or `.xor(...)`),
            // lower the receiver expression so nested `Simd*.load` bounds checks are emitted!
            if case .call = recv {
                let isKnownMethod = resolveCalleeKey(callee: callee, ctx: ctx).flatMap { ctx.functions[$0] } != nil
                if !isKnownMethod {
                    _ = lowerExpr(recv, env: env, ctx: &ctx, hint: hint)
                    for arg in args { _ = lowerExpr(arg.value, env: env, ctx: &ctx, hint: hint) }
                    return ctx.havoc(hint, prefix: "simd_op")
                }
            }
        }
        if case .member(.ident("reflect"), let rfn) = callee,
            rfn == "declassify" || rfn == "endorse", let first = args.first
        {
            return lowerExpr(first.value, env: env, ctx: &ctx, hint: hint)
        }
        if case .member(.ident("ConstantTime"), let m) = callee,
            m == "select_u32" || m == "select_u64", args.count >= 3
        {
            let elemTy: AlType = m == "select_u32" ? .u32 : .u64
            let cSMT = lowerExpr(args[0].value, env: env, ctx: &ctx, hint: .bool)
            let aSMT = lowerExpr(args[1].value, env: env, ctx: &ctx, hint: elemTy)
            let bSMT = lowerExpr(args[2].value, env: env, ctx: &ctx, hint: elemTy)
            return "(ite \(cSMT) \(aSMT) \(bSMT))"
        }
        if case .member(.ident("RawBuf"), let m) = callee {
            let w: Int
            if m == "load", let first = genericArgs.first {
                w = resolveScalarType(first).portableBitWidth ?? 64
            } else {
                w = (m == "load_u8" || m == "str_byte") ? 8 : 64
            }
            let sym = ctx.fresh("rb")
            ctx.decls.append("(declare-const \(sym) (_ BitVec \(w)))")
            return sym
        }
        return nil
    }

    static func updateObservableSMTState(
        target: String,
        field: String,
        newSym: String,
        prev: SMTBinding?,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard field != "__obs_version" && field != "__obs_dirty_mask",
            let prev,
            let owner = resolveStructOwner(name: target, env: env, ctx: ctx),
            let layout = ctx.structLayouts[owner], layout.isObservable,
            let fIdx = layout.fieldIndex(field), fIdx < 64
        else { return }
        let changed = "(not (= \(newSym) \(prev.smt)))"
        if let vBind = env["\(target).__obs_version"] {
            let nextV = ctx.fresh("obs_ver")
            ctx.decls.append("(declare-const \(nextV) (_ BitVec 64))")
            ctx.assumptions.append(
                "(assert (= \(nextV) (ite \(changed) (bvadd \(vBind.smt) (_ bv1 64)) \(vBind.smt))))"
            )
            env["\(target).__obs_version"] = SMTBinding(smt: nextV, type: .u64)
        }
        if let mBind = env["\(target).__obs_dirty_mask"] {
            let bitMask = bvConst(Int64(bitPattern: UInt64(1) << UInt64(fIdx)), width: 64)
            let nextM = ctx.fresh("obs_mask")
            ctx.decls.append("(declare-const \(nextM) (_ BitVec 64))")
            ctx.assumptions.append(
                "(assert (= \(nextM) (ite \(changed) (bvor \(mBind.smt) \(bitMask)) \(mBind.smt))))"
            )
            env["\(target).__obs_dirty_mask"] = SMTBinding(smt: nextM, type: .u64)
        }
    }

    static func resolveStructOwner(name: String, env: [String: SMTBinding], ctx: SMTContext) -> String? {
        if let ty = env[name]?.type {
            switch ty.unwrappedSecret {
                case .structType(let n), .linear(let n): return n
                default: return nil
            }
        }
        if name == "self" { return ctx.enclosingType }
        return nil
    }

    static func lowerComputedGetter(
        base: String,
        owner: String,
        entry: (decl: FunctionDecl, sig: FunctionSignature),
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> String {
        guard ctx.inlineDepth < 3 else {
            return ctx.havoc(entry.sig.returnType, prefix: "opaque_getter")
        }
        var subEnv: [String: SMTBinding] = [:]
        subEnv["self"] = SMTBinding(smt: base, type: .structType(owner))
        if let layout = ctx.structLayouts[owner] {
            for f in layout.fields {
                if let b = env["\(base).\(f.name)"] {
                    subEnv["self.\(f.name)"] = b
                }
            }
        }
        let prevEnc = ctx.enclosingType
        ctx.enclosingType = owner
        ctx.inlineDepth += 1
        let res = lowerFunctionBody(entry.decl.body, env: &subEnv, ctx: &ctx, returnType: entry.sig.returnType)
        ctx.inlineDepth -= 1
        ctx.enclosingType = prevEnc
        return res
    }

    struct ComputedSetterRequest {
        let target: String
        let owner: String
        let field: String
        let op: AssignOp
        let val: Expr
        let entry: (decl: FunctionDecl, sig: FunctionSignature)
    }

    static func lowerComputedSetter(
        _ req: ComputedSetterRequest,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let paramTy = req.entry.sig.params.count >= 2 ? req.entry.sig.params[1] : .i32
        let paramName = req.entry.decl.params.count >= 2 ? req.entry.decl.params[1].name : "new_value"
        let rhsSMT = lowerExpr(req.val, env: env, ctx: &ctx, hint: paramTy)
        let assignedSMT: String
        if req.op == .set {
            assignedSMT = rhsSMT
        } else if let getterEntry = ctx.functions["\(req.owner).__get_\(req.field)"] {
            let curSMT = lowerComputedGetter(
                base: req.target,
                owner: req.owner,
                entry: getterEntry,
                env: env,
                ctx: &ctx
            )
            assignedSMT = lowerAssignOp(req.op, lhs: curSMT, rhs: rhsSMT)
        } else {
            assignedSMT = rhsSMT
        }
        var subEnv: [String: SMTBinding] = [:]
        subEnv["self"] = SMTBinding(smt: req.target, type: .structType(req.owner))
        subEnv[paramName] = SMTBinding(smt: assignedSMT, type: paramTy)
        if let layout = ctx.structLayouts[req.owner] {
            for f in layout.fields {
                if let b = env["\(req.target).\(f.name)"] {
                    subEnv["self.\(f.name)"] = b
                }
            }
        }
        let prevEnc = ctx.enclosingType
        ctx.enclosingType = req.owner
        if let spec = req.entry.decl.spec {
            for reqExpr in spec.requires {
                let reqSMT = lowerExpr(reqExpr, env: subEnv, ctx: &ctx, hint: .bool)
                ctx.addSafety(name: "setter_requires_\(req.owner)_\(req.field)", condition: reqSMT)
            }
        }
        if ctx.inlineDepth < 3 {
            ctx.inlineDepth += 1
            _ = lowerFunctionBody(req.entry.decl.body, env: &subEnv, ctx: &ctx, returnType: .void)
            ctx.inlineDepth -= 1
            if let layout = ctx.structLayouts[req.owner] {
                for f in layout.fields {
                    if let updated = subEnv["self.\(f.name)"] {
                        env["\(req.target).\(f.name)"] = updated
                    }
                }
            }
        } else {
            havocVars(["\(req.target).*"], in: &env, ctx: &ctx)
        }
        ctx.enclosingType = prevEnc
    }

    private static func resolveCalleeKey(callee: Expr, ctx: SMTContext) -> String? {
        if case .ident(let fnName) = callee {
            if let enc = ctx.enclosingType, ctx.functions["\(enc).\(fnName)"] != nil {
                return "\(enc).\(fnName)"
            }
            return fnName
        }
        if case .member(.ident(let typeName), let methodName) = callee {
            return "\(typeName).\(methodName)"
        }
        if case .member(.genericType(let typeName, let gArgs), let methodName) = callee {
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
            return ctx.functions["\(spec).\(methodName)"] != nil
                ? "\(spec).\(methodName)" : "\(typeName).\(methodName)"
        }
        return nil
    }

    /// Verus/Dafny/SPARK-style modular contract abstraction: asserts callee `requires` at call site
    /// and assumes callee `ensures` on a fresh result symbol instead of re-blasting deep callee bodies.
    private static func bodyNeedsModularAbstraction(_ body: BlockExpr) -> Bool {
        if body.statements.count >= 8 { return true }
        for stmt in body.statements {
            switch stmt {
                case .forRange, .forCond: return true
                default: break
            }
        }
        return false
    }

    // swiftlint:disable:next function_parameter_count
    private static func tryModularSummary(
        key: String,
        entry: (decl: FunctionDecl, sig: FunctionSignature),
        args: [CallArg],
        callerEnv: [String: SMTBinding],
        mutSpanOutArgs: [(param: String, callerArg: String)],
        subEnv: inout [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String? {
        guard let spec = entry.decl.spec,
            !entry.decl.body.statements.isEmpty,
            entry.decl.params.count == args.count
        else { return nil }
        let hasScalarRet = entry.sig.returnType.portableBitWidth != nil || entry.sig.returnType == .bool
        let hasNoStructParam = !entry.sig.params.contains {
            scalarStructLayout(for: $0, layouts: ctx.structLayouts) != nil
        }
        let standardSummary = !spec.ensures.isEmpty && hasScalarRet && hasNoStructParam
        let largeOrLoopSummary = bodyNeedsModularAbstraction(entry.decl.body)
        guard standardSummary || largeOrLoopSummary else { return nil }

        // Propagate struct-field bindings for struct parameters so `spec.requires` can reference `limits.max_*`.
        for ((param, pTy), arg) in zip(zip(entry.decl.params, entry.sig.params), args) {
            guard let layout = scalarStructLayout(for: pTy, layouts: ctx.structLayouts) else { continue }
            if case .ident(let argName) = arg.value {
                for f in layout.fields {
                    if let fv = callerEnv["\(argName).\(f.name)"] {
                        subEnv["\(param.name).\(f.name)"] = fv
                    } else {
                        let h = ctx.havoc(f.type, prefix: "arg_\(param.name)_\(f.name)")
                        subEnv["\(param.name).\(f.name)"] = SMTBinding(smt: h, type: f.type)
                    }
                }
            }
        }

        let safeKey = String(key.map { $0 == "." ? "_" : $0 })
        let prevEnc = ctx.enclosingType
        if key.contains(".") { ctx.enclosingType = String(key.split(separator: ".").first ?? "") }
        for req in spec.requires {
            let reqSMT = lowerExpr(req, env: subEnv, ctx: &ctx, hint: .bool)
            ctx.addSafety(name: "callee_requires_\(safeKey)", condition: reqSMT)
        }
        // Soundly havoc every `mut Span` passed into the summarized callee!
        for link in mutSpanOutArgs {
            ctx.havocSpanContents(link.param, elemType: ctx.spanElemTypes[link.param] ?? .u8)
        }
        let retTy = entry.sig.returnType
        let resultSortTy: AlType = hasScalarRet ? retTy : hint
        let resSym = ctx.havoc(resultSortTy, prefix: "call_\(safeKey)")
        // Soundness: ONLY assume a callee's `ensures` contract if the callee itself has been
        // formally verified `.proven` (never trust deferred, skipped, or failed callees!).
        if hasScalarRet && !spec.ensures.isEmpty && ctx.verifiedFunctions.contains(key)
            && !ctx.contradictoryContracts.contains(key)
        {
            subEnv["result"] = SMTBinding(smt: resSym, type: retTy)
            for ens in spec.ensures {
                let ensSMT = lowerExpr(ens, env: subEnv, ctx: &ctx, hint: .bool)
                ctx.assume(ensSMT)
            }
        }
        ctx.enclosingType = prevEnc
        return resSym
    }

    /// Byte length of a string literal or element count of an array literal, as passed to a `Span<T>` parameter.
    static func literalSpanCount(_ expr: Expr) -> Int? {
        switch expr {
            case .stringLit(let raw):
                return StringLiteral.byteCount(raw)
            case .arrayLit(let elems):
                return elems.count
            default:
                return nil
        }
    }
}

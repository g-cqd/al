internal import AlCheck
internal import AlParse
internal import FormalSAT
internal import FormalSupport

/// Formal `QF_BV` verification of `struct` and `actor` `invariant { ... }` blocks (AX-2, RT-AX-2P2).
///
/// Enforces:
/// - **R1 (Satisfiability):** Every `invariant { ... }` conjunction (including nested struct fields) must be satisfiable.
/// - **R3 / Memberwise Construction:** Every memberwise `S(...)` construction proves `S`'s invariant (never deferred).
/// - **R4 (Preservation):** Assumes invariants on non-`extern` entry parameters; re-proves invariants at call sites
///   BEFORE calling any method or function on an invariant-bearing value, on every normal & throwing exit of `mut self`,
///   `actor`, and EVERY `mut` invariant-bearing parameter, on `init` normal returns, and BEFORE every actor `await`.
extension Verifier {
    /// Recursively declares scalar fields (including nested struct fields like `self.inner.x`) for R1 satisfiability.
    private static func declareInvariantFields(
        prefix: String,
        typeName: String,
        depth: Int,
        layouts: [String: StructLayout],
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard depth <= 4, let layout = layouts[typeName] else { return }
        for field in layout.fields {
            let key = "\(prefix).\(field.name)"
            if field.type.portableBitWidth != nil || field.type.unwrappedSecret == .bool {
                let sym = ctx.fresh("inv_\(String(key.map { $0 == "." ? "_" : $0 }))")
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: field.type)))")
                env[key] = SMTBinding(smt: sym, type: field.type)
            } else if case .structType(let nested) = field.type.unwrappedSecret {
                env[key] = SMTBinding(smt: key, type: field.type)
                declareInvariantFields(
                    prefix: key,
                    typeName: nested,
                    depth: depth + 1,
                    layouts: layouts,
                    env: &env,
                    ctx: &ctx
                )
            }
        }
    }

    /// Checks R1 satisfiability of every type's `invariant { ... }` conjunction via `FormalSAT`.
    static func verifyInvariantSatisfiability(
        _ checked: CheckedModule,
        targetCacheKey: String
    ) -> [FunctionProofReceipt] {
        guard checked.module.policy >= .safe else { return [] }
        var receipts: [FunctionProofReceipt] = []
        for typeName in checked.structInvariants.keys.sorted() {
            guard let preds = checked.structInvariants[typeName], !preds.isEmpty,
                checked.structLayouts[typeName] != nil
            else { continue }
            var ctx = SMTContext()
            ctx.structLayouts = checked.structLayouts
            ctx.enumLayouts = checked.enumLayouts
            ctx.structInvariants = checked.structInvariants
            ctx.enclosingType = typeName
            var env: [String: SMTBinding] = ["self": SMTBinding(smt: "self", type: .structType(typeName))]
            declareInvariantFields(
                prefix: "self",
                typeName: typeName,
                depth: 0,
                layouts: checked.structLayouts,
                env: &env,
                ctx: &ctx
            )
            let predSMTs = lowerInvariantPredicates(typeName: typeName, preds: preds, env: env, ctx: &ctx)
            let conj = predSMTs.count == 1 ? predSMTs[0] : "(and \(predSMTs.joined(separator: " ")))"
            var script = ctx.usesArrays ? "(set-logic QF_ABV)\n" : "(set-logic QF_BV)\n"
            if !ctx.decls.isEmpty { script += ctx.decls.joined(separator: "\n") + "\n" }
            if !ctx.assumptions.isEmpty { script += ctx.assumptions.joined(separator: "\n") + "\n" }
            script += "(assert \(conj))\n(check-sat)\n"

            var budget = Budget()
            let sat: Bool
            do {
                let res = try SMTSolver.run(source: script, budget: &budget)
                sat = (res.first == .sat)
            } catch {
                sat = false
            }
            let digest = ProofCache.sha256Hex("\(targetCacheKey)::\(script)")
            receipts.append(
                FunctionProofReceipt(
                    functionName: "\(typeName).invariant",
                    obligationsChecked: preds.count,
                    status: sat ? .proven : .counterexampleFound(obligation: "unsatisfiable_invariant_\(typeName)"),
                    smtHash: digest
                )
            )
        }
        return receipts
    }

    /// Rebinds `self.<path>` to `<prefix>.<path>` in a temporary env for lowering `typeName`'s invariant predicates.
    static func invariantEnv(
        forPrefix prefix: String,
        typeName: String,
        from env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> [String: SMTBinding] {
        var sub = env
        sub["self"] = SMTBinding(smt: prefix, type: .structType(typeName))
        let dotPrefix = "\(prefix)."
        for (k, v) in env where k.hasPrefix(dotPrefix) {
            sub["self.\(k.dropFirst(dotPrefix.count))"] = v
        }
        if let layout = ctx.structLayouts[typeName] {
            for field in layout.fields where sub["self.\(field.name)"] == nil {
                if field.type.portableBitWidth != nil || field.type.unwrappedSecret == .bool {
                    sub["self.\(field.name)"] = SMTBinding(
                        smt: ctx.havoc(field.type, prefix: "\(prefix)_\(field.name)"),
                        type: field.type
                    )
                }
            }
        }
        return sub
    }

    /// Lowers `typeName`'s invariant predicates with a re-entrancy guard (`ctx.activeInvariantTypes`) so calling
    /// a `self.method()` inside `invariant { ... }` never infinitely recurses via `assertCallArgInvariants` (SIGBUS fix)!
    static func lowerInvariantPredicates(
        typeName: String,
        preds: [Expr],
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> [String] {
        guard ctx.activeInvariantTypes.insert(typeName).inserted else { return [] }
        defer { ctx.activeInvariantTypes.remove(typeName) }
        return preds.map { lowerExpr($0, env: env, ctx: &ctx, hint: .bool) }
    }

    /// Assumes type representation invariants on non-`extern` parameters (excluding `self` inside `init`).
    static func assumeParameterInvariants(
        fn: FunctionDecl,
        enclosingType: String?,
        params: [ParamDecl],
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard fn.nativeABI == nil else { return }
        let isInit = isInitializerName(fn.name)
        for param in params {
            if isInit && param.name == "self" { continue }
            guard let binding = env[param.name] else { continue }
            let typeName: String? =
                switch binding.type.unwrappedSecret {
                    case .structType(let n), .linear(let n): n
                    default: param.name == "self" ? enclosingType : nil
                }
            guard let typeName, let preds = ctx.structInvariants[typeName], !preds.isEmpty else { continue }
            let sub = invariantEnv(forPrefix: param.name, typeName: typeName, from: env, ctx: &ctx)
            for cond in lowerInvariantPredicates(typeName: typeName, preds: preds, env: sub, ctx: &ctx) {
                ctx.assumptions.append("(assert \(cond))")
            }
        }
    }

    /// Emits SMT safety obligations proving `typeName`'s `invariant { ... }` holds on a newly constructed `prefix`.
    static func checkStructConstructionInvariants(
        typeName: String,
        prefix: String,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard let preds = ctx.structInvariants[typeName], !preds.isEmpty else { return }
        let sub = invariantEnv(forPrefix: prefix, typeName: typeName, from: env, ctx: &ctx)
        for (idx, cond) in lowerInvariantPredicates(typeName: typeName, preds: preds, env: sub, ctx: &ctx).enumerated()
        {
            ctx.addSafety(name: "invariant_\(typeName)[\(idx)]", condition: cond)
        }
    }

    /// Checks a standalone memberwise construction expression `S(f1: e1, ...)` passed directly as an expression/arg.
    /// ALWAYS lowers every argument (recursively populating nested struct fields like `Outer(inner: Inner(x: 1))`)!
    static func checkStandaloneStructLitInvariants(
        typeName: String,
        args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard let layout = ctx.structLayouts[typeName] else { return }
        var tempEnv = env
        let scratch = ctx.fresh("lit_\(typeName)")
        populateStandaloneStructFields(
            layout: layout,
            prefix: scratch,
            args: args,
            callerEnv: env,
            tempEnv: &tempEnv,
            ctx: &ctx
        )
        if let preds = ctx.structInvariants[typeName], !preds.isEmpty {
            checkStructConstructionInvariants(typeName: typeName, prefix: scratch, env: tempEnv, ctx: &ctx)
        }
    }

    private static func populateStandaloneStructFields(
        layout: StructLayout,
        prefix: String,
        args: [CallArg],
        callerEnv: [String: SMTBinding],
        tempEnv: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let fieldTypes = Dictionary(uniqueKeysWithValues: layout.fields.map { ($0.name, $0.type) })
        for (idx, arg) in args.enumerated() {
            let fname = arg.label ?? (idx < layout.fields.count ? layout.fields[idx].name : nil)
            let fTy = fname.flatMap { fieldTypes[$0] } ?? .u64
            if let fname,
                case .structType(let nestedName) = fTy.unwrappedSecret,
                let nestedLayout = ctx.structLayouts[nestedName],
                case .call(.ident(let cName), _, let nestedArgs) = arg.value,
                cName == nestedName
            {
                let nestedPrefix = "\(prefix).\(fname)"
                populateStandaloneStructFields(
                    layout: nestedLayout,
                    prefix: nestedPrefix,
                    args: nestedArgs,
                    callerEnv: callerEnv,
                    tempEnv: &tempEnv,
                    ctx: &ctx
                )
                checkStructConstructionInvariants(typeName: nestedName, prefix: nestedPrefix, env: tempEnv, ctx: &ctx)
                continue
            }
            let lowered = lowerExpr(arg.value, env: callerEnv, ctx: &ctx, hint: fTy)
            if let fname { tempEnv["\(prefix).\(fname)"] = SMTBinding(smt: lowered, type: fTy) }
        }
    }

    private static func isInitializerName(_ name: String) -> Bool {
        name == "init" || name.hasPrefix("init__ov")
    }

    /// RT-AX-2P2 CRITICAL-2: proves `invariant(arg)` BEFORE calling a method or function taking an invariant-bearing
    /// receiver (`self`) or argument (`b: Boxed`), preventing broken intermediate state from escaping into callees!
    static func assertCallArgInvariants(
        entry: (decl: FunctionDecl, sig: FunctionSignature),
        args: [CallArg],
        callerEnv: [String: SMTBinding],
        selfBindings: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let isInit = isInitializerName(entry.decl.name)
        if !isInit, !selfBindings.isEmpty,
            let selfTy = selfBindings["self"]?.type.unwrappedSecret,
            let tn = nominalInvariantType(selfTy, in: ctx.structInvariants),
            !ctx.activeInvariantTypes.contains(tn),
            let preds = ctx.structInvariants[tn]
        {
            let sub = invariantEnv(forPrefix: "self", typeName: tn, from: selfBindings, ctx: &ctx)
            for (idx, cond) in lowerInvariantPredicates(typeName: tn, preds: preds, env: sub, ctx: &ctx).enumerated() {
                ctx.addSafety(name: "call_arg_invariant_\(tn)[\(idx)]", condition: cond)
            }
        }
        let nonSelfParams = zip(entry.decl.params, entry.sig.params).filter { $0.0.name != "self" }
        for ((_, pTy), arg) in zip(nonSelfParams, args) {
            guard let tn = nominalInvariantType(pTy.unwrappedSecret, in: ctx.structInvariants),
                !ctx.activeInvariantTypes.contains(tn),
                let preds = ctx.structInvariants[tn]
            else { continue }
            let argIdent: String? =
                switch arg.value {
                    case .ident(let n): n
                    case .mutExpr(.ident(let n)), .moveExpr(.ident(let n)): n
                    default: nil
                }
            guard let argIdent else { continue }
            let sub = invariantEnv(forPrefix: argIdent, typeName: tn, from: callerEnv, ctx: &ctx)
            for (idx, cond) in lowerInvariantPredicates(typeName: tn, preds: preds, env: sub, ctx: &ctx).enumerated() {
                ctx.addSafety(name: "call_arg_invariant_\(tn)[\(idx)]", condition: cond)
            }
        }
    }

    /// Gathers R4 exit preservation obligations for `init`, `mut self`, `actor` methods, AND every `mut` parameter
    /// of an invariant-bearing type (RT-AX-2P2 CRITICAL-1)!
    static func gatherInvariantExitObligations(
        fn: FunctionDecl,
        exits: [ExitRecord],
        ctx: inout SMTContext,
        into obligations: inout [SMTObligation]
    ) {
        var targets: [(prefix: String, typeName: String, isInit: Bool)] = []
        if let owner = ctx.enclosingType, !(ctx.structInvariants[owner]?.isEmpty ?? true) {
            let isInit = isInitializerName(fn.name)
            let isMutSelf = fn.params.first(where: { $0.name == "self" })?.mode == .mut
            let isActor = ctx.structLayouts[owner]?.isActor == true
            if isInit || isMutSelf || isActor { targets.append(("self", owner, isInit)) }
        }
        if let sampleEnv = exits.first?.env {
            for param in fn.params where param.name != "self" && param.mode == .mut {
                if let pTy = sampleEnv[param.name]?.type.unwrappedSecret,
                    let tn = nominalInvariantType(pTy, in: ctx.structInvariants)
                {
                    targets.append((param.name, tn, false))
                }
            }
        }
        guard !targets.isEmpty else { return }

        let savedArrays = ctx.spanArrays
        for exit in exits {
            ctx.spanArrays = exit.spanArrays
            let exitTag = exit.kind == .thrown ? "throw_" : ""
            for target in targets {
                if target.isInit && exit.kind != .returned { continue }
                if !target.isInit && exit.kind != .returned && exit.kind != .thrown { continue }
                guard let preds = ctx.structInvariants[target.typeName] else { continue }
                let prefix =
                    target.isInit && exit.env.keys.contains(where: { $0.hasPrefix("result.") })
                    ? "result" : target.prefix
                let sub = invariantEnv(forPrefix: prefix, typeName: target.typeName, from: exit.env, ctx: &ctx)
                for (idx, formula) in lowerInvariantPredicates(
                    typeName: target.typeName,
                    preds: preds,
                    env: sub,
                    ctx: &ctx
                )
                .enumerated() {
                    let guarded = exit.guardFormula == "true" ? formula : "(=> \(exit.guardFormula) \(formula))"
                    obligations.append(
                        SMTObligation(
                            name: "\(exitTag)invariant_\(target.typeName)[\(idx)]",
                            formula: guarded,
                            assumptionPrefix: ctx.assumptions.count
                        )
                    )
                }
            }
        }
        ctx.spanArrays = savedArrays
    }

    static func nominalInvariantType(_ ty: AlType, in invariants: [String: [Expr]]) -> String? {
        switch ty {
            case .structType(let n), .linear(let n):
                return (invariants[n]?.isEmpty == false) ? n : nil
            default:
                return nil
        }
    }

    static func invariantStructLayout(for ty: AlType, ctx: SMTContext) -> StructLayout? {
        guard let tn = nominalInvariantType(ty.unwrappedSecret, in: ctx.structInvariants) else { return nil }
        return ctx.structLayouts[tn]
    }

    static func structLayoutForNested(_ ty: AlType, layouts: [String: StructLayout]) -> StructLayout? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n): return layouts[n]
            default: return nil
        }
    }

    /// Returns `true` iff `fn` constructs or mutates an invariant-bearing type (prevents unsound `non-bv-deferred`!).
    static func functionTouchesInvariantType(
        _ fn: FunctionDecl,
        enclosingType: String?,
        invariants: [String: [Expr]]
    ) -> Bool {
        guard !invariants.isEmpty else { return false }
        if let owner = enclosingType, !(invariants[owner]?.isEmpty ?? true) { return true }
        func scanExpr(_ e: Expr) -> Bool {
            switch e {
                case .call(.ident(let n), _, let args):
                    if !(invariants[n]?.isEmpty ?? true) { return true }
                    return args.contains { scanExpr($0.value) }
                case .call(let c, _, let args):
                    return scanExpr(c) || args.contains { scanExpr($0.value) }
                case .binary(_, let l, let r): return scanExpr(l) || scanExpr(r)
                case .unary(_, let i), .cast(let i, _), .tryExpr(let i), .tryPropagate(let i), .awaitExpr(let i),
                    .moveExpr(let i), .mutExpr(let i), .member(let i, _):
                    return scanExpr(i)
                case .ifExpr(let c, let t, let el):
                    return scanExpr(c) || scanBlock(t) || (el.map(scanBlock) ?? false)
                case .switchExpr(let s, let arms):
                    return scanExpr(s) || arms.contains { scanBlock($0.body) }
                case .block(let b): return scanBlock(b)
                case .doCatch(let b, _, let cb): return scanBlock(b) || scanBlock(cb)
                case .arrayLit(let elems): return elems.contains(where: scanExpr)
                default: return false
            }
        }
        func scanBlock(_ b: BlockExpr) -> Bool {
            for st in b.statements {
                switch st {
                    case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                        .ghostBind(_, _, let v), .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v),
                        .throwStmt(let v):
                        if scanExpr(v) { return true }
                    case .returnStmt(let v?): if scanExpr(v) { return true }
                    case .deferStmt(_, _, let db): if scanBlock(db) { return true }
                    case .forRange(let fr):
                        if scanExpr(fr.start) || scanExpr(fr.end) || scanBlock(fr.body) { return true }
                    case .forCond(let fc): if scanExpr(fc.cond) || scanBlock(fc.body) { return true }
                    case .forIn(let fi): if scanExpr(fi.collection) || scanBlock(fi.body) { return true }
                    default: break
                }
            }
            return b.trailingExpr.map(scanExpr) ?? false
        }
        return scanBlock(fn.body)
    }

    /// Asserts actor invariants BEFORE suspending at `await` / `async let` / waiting call.
    static func assertActorAwaitInvariants(env: [String: SMTBinding], ctx: inout SMTContext) {
        guard let owner = ctx.enclosingType,
            ctx.structLayouts[owner]?.isActor == true,
            let preds = ctx.structInvariants[owner], !preds.isEmpty
        else { return }
        let sub = invariantEnv(forPrefix: "self", typeName: owner, from: env, ctx: &ctx)
        for (idx, cond) in lowerInvariantPredicates(typeName: owner, preds: preds, env: sub, ctx: &ctx).enumerated() {
            ctx.addSafety(name: "actor_await_invariant_\(owner)[\(idx)]", condition: cond)
        }
    }

    /// Re-assumes actor invariants on fresh post-`await` `self.*` state after `havocVars(["self.*"])`.
    static func assumeActorPostAwaitInvariants(env: inout [String: SMTBinding], ctx: inout SMTContext) {
        guard let owner = ctx.enclosingType,
            let layout = ctx.structLayouts[owner],
            layout.isActor,
            let preds = ctx.structInvariants[owner], !preds.isEmpty
        else { return }
        for field in layout.fields where field.type.portableBitWidth != nil || field.type.unwrappedSecret == .bool {
            if env["self.\(field.name)"] == nil {
                env["self.\(field.name)"] = SMTBinding(
                    smt: ctx.havoc(field.type, prefix: "post_await_\(field.name)"),
                    type: field.type
                )
            }
        }
        let sub = invariantEnv(forPrefix: "self", typeName: owner, from: env, ctx: &ctx)
        for cond in lowerInvariantPredicates(typeName: owner, preds: preds, env: sub, ctx: &ctx) {
            ctx.assume(cond)
        }
    }

    static func collectVerifiableFunctions(
        _ checked: CheckedModule
    ) -> (
        items: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        table: [String: (decl: FunctionDecl, sig: FunctionSignature)],
        localNames: Set<String>
    ) {
        var table: [String: (decl: FunctionDecl, sig: FunctionSignature)] = [:]
        var items: [(qualified: String, enclosing: String?, fn: FunctionDecl)] = []
        var localNames: Set<String> = []
        let localStart = min(checked.module.localDeclStartIndex, checked.module.declarations.count)
        func append(_ qualified: String, enclosing: String?, fn: FunctionDecl, isLocal: Bool) {
            guard let sig = checked.functionTypes[qualified] else { return }
            table[qualified] = (fn, sig)
            items.append((qualified, enclosing, fn))
            if isLocal { localNames.insert(qualified) }
        }
        for (declIdx, decl) in checked.module.declarations.enumerated() {
            let isLocal = declIdx >= localStart
            switch decl {
                case .function(let fn): append(fn.name, enclosing: nil, fn: fn, isLocal: isLocal)
                case .structDecl(let s):
                    guard !Checker.requiresSpecialization(s) else { continue }
                    for m in s.methods { append("\(s.name).\(m.name)", enclosing: s.name, fn: m, isLocal: isLocal) }
                case .enumDecl(let e):
                    for m in e.methods { append("\(e.name).\(m.name)", enclosing: e.name, fn: m, isLocal: isLocal) }
                case .actorDecl(let a):
                    for m in a.methods { append("\(a.name).\(m.name)", enclosing: a.name, fn: m, isLocal: isLocal) }
                case .extendDecl(let ext):
                    for m in ext.methods {
                        append(
                            "\(ext.targetTypeName).\(m.name)",
                            enclosing: ext.targetTypeName,
                            fn: m,
                            isLocal: isLocal
                        )
                    }
                case .protocolDecl, .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias:
                    break
            }
        }
        for fn in checked.specializedFunctions {
            append(fn.name, enclosing: nil, fn: fn, isLocal: true)
        }
        for s in checked.specializedStructs {
            for m in s.methods { append("\(s.name).\(m.name)", enclosing: s.name, fn: m, isLocal: true) }
        }
        return (items, table, localNames)
    }

    static func lowerVoidContractCall(
        safeKey: String,
        spec: SpecBlock,
        subEnv: [String: SMTBinding],
        mutSpanOutArgs: [(param: String, callerArg: String)],
        ctx: inout SMTContext,
        hint: AlType
    ) -> (value: String, postEnv: [String: SMTBinding]) {
        for req in spec.requires {
            ctx.addSafety(
                name: "callee_requires_\(safeKey)",
                condition: lowerExpr(req, env: subEnv, ctx: &ctx, hint: .bool)
            )
        }
        for link in mutSpanOutArgs {
            ctx.havocSpanContents(link.param, elemType: ctx.spanElemTypes[link.param] ?? .u8)
        }
        return (bvConst(0, width: hint.portableBitWidth ?? 32), subEnv)
    }

    static func lowerInlinedCalleeBody(
        safeKey: String,
        entry: (decl: FunctionDecl, sig: FunctionSignature),
        hasSelf: Bool,
        subEnv: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> String {
        let preCallSubEnv = subEnv
        ctx.inlineDepth += 1
        let res = lowerFunctionBody(entry.decl.body, env: &subEnv, ctx: &ctx, returnType: entry.sig.returnType)
        ctx.inlineDepth -= 1
        if !hasSelf, let spec = entry.decl.spec {
            for req in spec.requires {
                let reqSMT = lowerExpr(req, env: preCallSubEnv, ctx: &ctx, hint: .bool)
                ctx.addSafety(name: "callee_requires_\(safeKey)", condition: reqSMT)
            }
        }
        return registerStructResult(entry: entry, subEnv: subEnv, ctx: &ctx) ?? res
    }
}

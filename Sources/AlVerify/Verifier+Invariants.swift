internal import AlCheck
internal import AlParse
internal import FormalSAT
internal import FormalSupport

/// Formal `QF_BV` verification of `struct` and `actor` `invariant { ... }` blocks (AX-2).
///
/// Enforces:
/// - **R1 (Satisfiability):** Every `invariant { ... }` conjunction must be satisfiable (rejects vacuous/contradictory invariants).
/// - **R3 / Memberwise Construction:** Every memberwise `S(...)` construction proves `S`'s invariant.
/// - **R4 (Preservation):** Assumes invariants on non-`extern` entry parameters; re-proves invariants on every
///   normal-return AND throwing exit of `mut self` / `actor` methods (post-`defer` with exact `pathGuard`),
///   on normal-return exits of `init`, and BEFORE every actor `await` / `async let` suspension point
///   (re-assuming the invariant on fresh post-`await` `self.*` state).
extension Verifier {
    /// Checks R1 satisfiability of every type's `invariant { ... }` conjunction via `FormalSAT`.
    static func verifyInvariantSatisfiability(
        _ checked: CheckedModule,
        targetCacheKey: String
    ) -> [FunctionProofReceipt] {
        guard checked.module.policy >= .safe else { return [] }
        var receipts: [FunctionProofReceipt] = []
        for typeName in checked.structInvariants.keys.sorted() {
            guard let preds = checked.structInvariants[typeName], !preds.isEmpty,
                let layout = checked.structLayouts[typeName]
            else { continue }
            var ctx = SMTContext()
            ctx.structLayouts = checked.structLayouts
            ctx.enumLayouts = checked.enumLayouts
            ctx.structInvariants = checked.structInvariants
            ctx.enclosingType = typeName
            var env: [String: SMTBinding] = [:]
            let selfTy: AlType = .structType(typeName)
            env["self"] = SMTBinding(smt: "self", type: selfTy)
            for field in layout.fields where field.type.portableBitWidth != nil || field.type.unwrappedSecret == .bool {
                let sym = ctx.fresh("inv_\(typeName)_\(field.name)")
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: field.type)))")
                env["self.\(field.name)"] = SMTBinding(smt: sym, type: field.type)
            }
            var predSMTs: [String] = []
            for pred in preds {
                predSMTs.append(lowerExpr(pred, env: env, ctx: &ctx, hint: .bool))
            }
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

    /// Rebinds `self.<field>` to `<prefix>.<field>` in a temporary env for lowering `typeName`'s invariant predicates.
    static func invariantEnv(
        forPrefix prefix: String,
        typeName: String,
        from env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> [String: SMTBinding] {
        var sub = env
        let selfTy: AlType = .structType(typeName)
        sub["self"] = SMTBinding(smt: prefix, type: selfTy)
        if let layout = ctx.structLayouts[typeName] {
            for field in layout.fields {
                if let binding = env["\(prefix).\(field.name)"] {
                    sub["self.\(field.name)"] = binding
                } else if prefix != "self" {
                    if field.type.portableBitWidth != nil || field.type.unwrappedSecret == .bool {
                        sub["self.\(field.name)"] = SMTBinding(
                            smt: ctx.havoc(field.type, prefix: "\(prefix)_\(field.name)"),
                            type: field.type
                        )
                    }
                }
            }
        }
        return sub
    }

    /// Assumes type representation invariants on non-`extern` parameters (excluding `self` inside `init`).
    static func assumeParameterInvariants(
        fn: FunctionDecl,
        enclosingType: String?,
        params: [ParamDecl],
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        // R5: NEVER trust invariants across `extern` FFI boundaries!
        guard fn.nativeABI == nil else { return }
        let isInit = fn.name == "init"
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
            for pred in preds {
                let cond = lowerExpr(pred, env: sub, ctx: &ctx, hint: .bool)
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
        for (idx, pred) in preds.enumerated() {
            let cond = lowerExpr(pred, env: sub, ctx: &ctx, hint: .bool)
            ctx.addSafety(name: "invariant_\(typeName)[\(idx)]", condition: cond)
        }
    }

    /// Checks a standalone memberwise construction expression `S(f1: e1, ...)` passed directly as an expression/arg.
    static func checkStandaloneStructLitInvariants(
        typeName: String,
        args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard let layout = ctx.structLayouts[typeName],
            let preds = ctx.structInvariants[typeName], !preds.isEmpty
        else { return }
        var tempEnv = env
        let scratch = ctx.fresh("lit_\(typeName)")
        let fieldTypes = Dictionary(uniqueKeysWithValues: layout.fields.map { ($0.name, $0.type) })
        for (idx, arg) in args.enumerated() {
            let fname = arg.label ?? (idx < layout.fields.count ? layout.fields[idx].name : nil)
            guard let fname, let fTy = fieldTypes[fname] else { continue }
            let lowered = lowerExpr(arg.value, env: env, ctx: &ctx, hint: fTy)
            tempEnv["\(scratch).\(fname)"] = SMTBinding(smt: lowered, type: fTy)
        }
        checkStructConstructionInvariants(typeName: typeName, prefix: scratch, env: tempEnv, ctx: &ctx)
    }

    /// Gathers R4 exit preservation obligations for `init`, `mut self`, and `actor` methods of invariant-bearing types.
    static func gatherInvariantExitObligations(
        fn: FunctionDecl,
        exits: [ExitRecord],
        ctx: inout SMTContext,
        into obligations: inout [SMTObligation]
    ) {
        guard let owner = ctx.enclosingType,
            let preds = ctx.structInvariants[owner], !preds.isEmpty
        else { return }
        let isInit = fn.name == "init"
        let isMutSelf = fn.params.first(where: { $0.name == "self" })?.mode == .mut
        let isActor = ctx.structLayouts[owner]?.isActor == true
        guard isInit || isMutSelf || isActor else { return }

        let savedArrays = ctx.spanArrays
        for exit in exits {
            // `init` only establishes the invariant on normal returns (throwing init produces no instance).
            // `mut self` & `actor` methods MUST preserve the invariant on BOTH normal AND throwing exits!
            if isInit && exit.kind != .returned { continue }
            if !isInit && exit.kind != .returned && exit.kind != .thrown { continue }
            ctx.spanArrays = exit.spanArrays
            let prefix = isInit && exit.env.keys.contains(where: { $0.hasPrefix("result.") }) ? "result" : "self"
            let sub = invariantEnv(forPrefix: prefix, typeName: owner, from: exit.env, ctx: &ctx)
            let exitTag = exit.kind == .thrown ? "throw_" : ""
            for (idx, pred) in preds.enumerated() {
                let formula = lowerExpr(pred, env: sub, ctx: &ctx, hint: .bool)
                let guarded = exit.guardFormula == "true" ? formula : "(=> \(exit.guardFormula) \(formula))"
                obligations.append(
                    SMTObligation(
                        name: "\(exitTag)invariant_\(owner)[\(idx)]",
                        formula: guarded,
                        assumptionPrefix: ctx.assumptions.count
                    )
                )
            }
        }
        ctx.spanArrays = savedArrays
    }

    /// Asserts actor invariants BEFORE suspending at `await` / `async let` / waiting call (`thread-4` R4 checklist).
    static func assertActorAwaitInvariants(env: [String: SMTBinding], ctx: inout SMTContext) {
        guard let owner = ctx.enclosingType,
            ctx.structLayouts[owner]?.isActor == true,
            let preds = ctx.structInvariants[owner], !preds.isEmpty
        else { return }
        let sub = invariantEnv(forPrefix: "self", typeName: owner, from: env, ctx: &ctx)
        for (idx, pred) in preds.enumerated() {
            let cond = lowerExpr(pred, env: sub, ctx: &ctx, hint: .bool)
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
        for pred in preds {
            let cond = lowerExpr(pred, env: sub, ctx: &ctx, hint: .bool)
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
}

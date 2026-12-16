internal import AlCheck
internal import AlParse

extension Verifier {
    /// Sound modular contract abstraction for ALREADY-VERIFIED large/looping instance methods (`self.m(...)`).
    /// Prevents exponential multi-level inlining across state-machine dispatchers (e.g. `HTTP2Connection`,
    /// `ConnectionSlab`, `WebSocket`, `HPACKDynamicTable`) while preserving 100% soundness:
    /// - Only triggers when `ctx.verifiedFunctions.contains(call.key)` (the callee itself is already `.proven`)
    ///   and `bodyNeedsModularAbstraction(entry.decl.body)` is true (small helpers keep exact field inlining).
    /// - Asserts every `spec.requires` at the call site using `subEnv` (including `self.<field>` and
    ///   struct-parameter fields).
    /// - Havocs every `mut Span` argument AND, for `mut self` methods, computes the exact frame of `self.<field>`
    ///   written or passed mutably by the callee body (conservatively havocking ALL `self.<field>` if `self` is
    ///   reassigned, indexed, `@observable`, invokes a computed setter or any `self`-rooted method, or passes a
    ///   deep `self`-rooted path mutably), preserving only provably unmodified fields like `self.capacity`.
    /// - Assumes `spec.ensures` ONLY for non-mutating (`!mutatesSelf`) scalar-returning verified methods without
    ///   contradictory contracts.
    static func tryInstanceModularSummary(
        call: InlineCall,
        callerEnv: [String: SMTBinding],
        mutSpanOutArgs: [(param: String, callerArg: String)],
        subEnv: inout [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String? {
        let entry = call.entry
        guard let spec = entry.decl.spec,
            !entry.decl.body.statements.isEmpty,
            ctx.verifiedFunctions.contains(call.key),
            bodyNeedsModularAbstraction(entry.decl.body)
        else { return nil }
        let nonSelfParams = zip(entry.decl.params, entry.sig.params).filter { $0.0.name != "self" }
        guard nonSelfParams.count == call.args.count else { return nil }

        // Propagate struct-field bindings for struct parameters so `spec.requires` can reference `hdr.length`, etc.
        for ((param, pTy), arg) in zip(nonSelfParams, call.args) {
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

        let safeKey = String(call.key.map { $0 == "." ? "_" : $0 })
        for req in spec.requires {
            let reqSMT = lowerExpr(req, env: subEnv, ctx: &ctx, hint: .bool)
            ctx.addSafety(name: "callee_requires_\(safeKey)", condition: reqSMT)
        }
        for link in mutSpanOutArgs {
            ctx.havocSpanContents(link.param, elemType: ctx.spanElemTypes[link.param] ?? .u8)
        }
        let mutatesSelf = entry.decl.params.contains { $0.name == "self" && $0.mode == .mut }
        if mutatesSelf {
            let owner = ctx.enclosingType
            let writtenFields = collectSelfWrittenFields(entry.decl.body, owner: owner, ctx: ctx)
            for (k, b) in call.selfBindings where k.hasPrefix("self.") {
                if let written = writtenFields,
                    !written.contains(k),
                    !written.contains(where: { k.hasPrefix("\($0).") })
                {
                    continue
                }
                let fresh = ctx.havoc(b.type, prefix: "post_\(safeKey)")
                subEnv[k] = SMTBinding(smt: fresh, type: b.type)
            }
        }
        let retTy = entry.sig.returnType
        let hasScalarRet = retTy.portableBitWidth != nil || retTy == .bool
        let resultSortTy: AlType = hasScalarRet ? retTy : hint
        let resSym = ctx.havoc(resultSortTy, prefix: "call_\(safeKey)")
        if !mutatesSelf && hasScalarRet && !spec.ensures.isEmpty && !ctx.contradictoryContracts.contains(call.key) {
            subEnv["result"] = SMTBinding(smt: resSym, type: retTy)
            for ens in spec.ensures {
                let ensSMT = lowerExpr(ens, env: subEnv, ctx: &ctx, hint: .bool)
                ctx.assume(ensSMT)
            }
        }
        return resSym
    }

    private struct SelfWriteScanContext {
        let owner: String?
        let isObservable: Bool
        let functions: [String: (decl: FunctionDecl, sig: FunctionSignature)]
    }

    /// Soundly collects the exact set of `"self.<field>"` bindings written or passed mutably anywhere in `block`.
    /// Returns `nil` (conservative "all `self` fields may be modified") if `self` is `@observable`, invokes a
    /// computed setter, is reassigned/indexed, is invoked as receiver of any `self`-rooted method call, or is
    /// passed as `mut`/`move` (whole `self` or deep `self.<field>.<sub...>` path).
    static func collectSelfWrittenFields(
        _ block: BlockExpr,
        owner: String? = nil,
        ctx: SMTContext? = nil
    ) -> Set<String>? {
        let isObservable = owner.flatMap { ctx?.structLayouts[$0]?.isObservable } ?? false
        if isObservable { return nil }
        // A method of an actor that waits lets other calls run on the actor meanwhile: every field may change.
        let isActor = owner.flatMap { ctx?.structLayouts[$0]?.isActor } ?? false
        if isActor, suspends(block) { return nil }
        let scanCtx = SelfWriteScanContext(
            owner: owner,
            isObservable: isObservable,
            functions: ctx?.functions ?? [:]
        )
        var written: Set<String> = []
        guard scanBlockForSelfWrites(block, scanCtx: scanCtx, into: &written) else { return nil }
        return written
    }

    static func containsAwait(_ expr: Expr) -> Bool {
        var found = false
        ExprWalker.visit(expr) { if isWait($0) { found = true } }
        return found
    }

    /// A wait: an `await`. A task group whose tasks wait is written `await TaskGroup.run`, so it is one too; a
    /// group whose tasks only compute keeps its starter's actor held, and its tasks cannot reach the actor.
    static func isWait(_ expr: Expr) -> Bool {
        if case .awaitExpr = expr { return true }
        return false
    }

    /// Whether running `block` can release the actor it runs on: an `await`, or an `async let`, whose child is
    /// joined when its scope ends whether or not it was awaited.
    static func suspends(_ block: BlockExpr) -> Bool {
        var found = false
        ExprWalker.visitAll(
            block,
            onStmt: { if case .asyncLetBind = $0 { found = true } },
            onExpr: { if isWait($0) { found = true } }
        )
        return found
    }

    static func suspends(_ stmt: Stmt) -> Bool {
        if case .asyncLetBind = stmt { return true }
        return suspends(BlockExpr(statements: [stmt], trailingExpr: nil))
    }

    /// Whether `expr` calls, on `self`, a method of the actor that waits, directly or through other methods of
    /// the actor. Such a call releases the actor like a wait written here, whether or not it takes `mut self`.
    static func callsWaitingMethod(_ expr: Expr, ctx: SMTContext) -> Bool {
        guard let owner = ctx.enclosingType, ctx.structLayouts[owner]?.isActor == true else { return false }
        var found = false
        ExprWalker.visit(expr) { inner in
            if case .call(.member(.ident("self"), let method), _, _) = inner,
                methodWaits("\(owner).\(method)", owner: owner, ctx: ctx, visiting: [])
            {
                found = true
            }
        }
        return found
    }

    static func callsWaitingMethod(_ stmt: Stmt, ctx: SMTContext) -> Bool {
        guard isActorCode(ctx) else { return false }
        var found = false
        ExprWalker.visit(stmt) { if !found, callsWaitingMethod($0, ctx: ctx) { found = true } }
        return found
    }

    private static func methodWaits(_ key: String, owner: String, ctx: SMTContext, visiting: Set<String>) -> Bool {
        guard !visiting.contains(key), let body = ctx.functions[key]?.decl.body else { return false }
        if suspends(body) { return true }
        var found = false
        ExprWalker.visit(body) { inner in
            if case .call(.member(.ident("self"), let method), _, _) = inner,
                methodWaits("\(owner).\(method)", owner: owner, ctx: ctx, visiting: visiting.union([key]))
            {
                found = true
            }
        }
        return found
    }

    /// Whether the code being lowered belongs to an actor, whose state other calls may change while it waits.
    static func isActorCode(_ ctx: SMTContext) -> Bool {
        ctx.enclosingType.flatMap { ctx.structLayouts[$0]?.isActor } ?? false
    }

    /// Forgets everything known about the actor's own state, proving invariants hold BEFORE suspending
    /// and re-assuming them on fresh post-`await` state afterwards (AX-2 R4 actor re-entrancy rule).
    static func forgetActorState(env: inout [String: SMTBinding], ctx: inout SMTContext) {
        assertActorAwaitInvariants(env: env, ctx: &ctx)
        havocVars(["self.*"], in: &env, ctx: &ctx)
    }

    private static func isSelfRooted(_ expr: Expr) -> Bool {
        switch expr {
            case .ident("self"):
                return true
            case .member(let base, _), .index(let base, _), .slice(let base, _, _, _),
                .mutExpr(let base), .moveExpr(let base), .cast(let base, _):
                return isSelfRooted(base)
            default:
                return false
        }
    }

    /// Records a mutable/consuming target rooted at `self`.
    /// - `self.<field>` (direct stored field without computed setter) -> inserts `"self.<field>"`, returns `true`.
    /// - Whole `self`, computed setter target, or deep `self.<field>.<sub...>` -> returns `false` (havoc ALL `self.*`).
    /// - Non-`self`-rooted target -> returns `true`.
    private static func recordSelfMutation(
        _ expr: Expr,
        scanCtx: SelfWriteScanContext,
        into written: inout Set<String>
    ) -> Bool {
        switch expr {
            case .mutExpr(let inner), .moveExpr(let inner):
                return recordSelfMutation(inner, scanCtx: scanCtx, into: &written)
            case .ident("self"):
                return false
            case .member(.ident("self"), let field):
                if let owner = scanCtx.owner, scanCtx.functions["\(owner).__set_\(field)"] != nil {
                    return false
                }
                written.insert("self.\(field)")
                return true
            default:
                return !isSelfRooted(expr)
        }
    }

    private static func scanBlockForSelfWrites(
        _ block: BlockExpr,
        scanCtx: SelfWriteScanContext,
        into written: inout Set<String>
    ) -> Bool {
        for stmt in block.statements where !scanStmtForSelfWrites(stmt, scanCtx: scanCtx, into: &written) {
            return false
        }
        if let trailing = block.trailingExpr,
            !scanExprForSelfWrites(trailing, scanCtx: scanCtx, into: &written)
        {
            return false
        }
        return true
    }

    private static func scanStmtForSelfWrites(
        _ stmt: Stmt,
        scanCtx: SelfWriteScanContext,
        into written: inout Set<String>
    ) -> Bool {
        switch stmt {
            case .letBind(_, _, let val), .asyncLetBind(_, _, let val), .ghostBind(_, _, let val),
                .varBind(_, _, let val), .expr(let val), .throwStmt(let val):
                return scanExprForSelfWrites(val, scanCtx: scanCtx, into: &written)
            case .assign(let name, _, let val):
                if name == "self" || name.hasPrefix("self.") { return false }
                return scanExprForSelfWrites(val, scanCtx: scanCtx, into: &written)
            case .memberAssign(let base, let field, _, let val):
                if base == "self" {
                    if let owner = scanCtx.owner, scanCtx.functions["\(owner).__set_\(field)"] != nil {
                        return false
                    }
                    written.insert("self.\(field)")
                } else if base.hasPrefix("self.") {
                    return false
                }
                return scanExprForSelfWrites(val, scanCtx: scanCtx, into: &written)
            case .indexAssign(let base, let idx, let val):
                if base == "self" || base.hasPrefix("self.") { return false }
                return scanExprForSelfWrites(idx, scanCtx: scanCtx, into: &written)
                    && scanExprForSelfWrites(val, scanCtx: scanCtx, into: &written)
            case .returnStmt(let opt):
                return opt.map { scanExprForSelfWrites($0, scanCtx: scanCtx, into: &written) } ?? true
            case .forRange(let fr):
                return scanExprForSelfWrites(fr.start, scanCtx: scanCtx, into: &written)
                    && scanExprForSelfWrites(fr.end, scanCtx: scanCtx, into: &written)
                    && scanBlockForSelfWrites(fr.body, scanCtx: scanCtx, into: &written)
            case .forIn(let fi):
                return scanExprForSelfWrites(fi.collection, scanCtx: scanCtx, into: &written)
                    && scanBlockForSelfWrites(fi.body, scanCtx: scanCtx, into: &written)
            case .forCond(let fc):
                return scanExprForSelfWrites(fc.cond, scanCtx: scanCtx, into: &written)
                    && scanBlockForSelfWrites(fc.body, scanCtx: scanCtx, into: &written)
            case .deferStmt(_, _, let body):
                return scanBlockForSelfWrites(body, scanCtx: scanCtx, into: &written)
            case .breakStmt, .continueStmt:
                return true
        }
    }

    private static func scanExprForSelfWrites(
        _ expr: Expr,
        scanCtx: SelfWriteScanContext,
        into written: inout Set<String>
    ) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .keyPath, .genericType:
                return true
            case .unary(_, let inner), .tryExpr(let inner), .tryPropagate(let inner), .awaitExpr(let inner),
                .cast(let inner, _), .spread(let inner):
                return scanExprForSelfWrites(inner, scanCtx: scanCtx, into: &written)
            case .mutExpr(let inner), .moveExpr(let inner):
                guard recordSelfMutation(inner, scanCtx: scanCtx, into: &written) else { return false }
                return scanExprForSelfWrites(inner, scanCtx: scanCtx, into: &written)
            case .binary(_, let lhs, let rhs):
                return scanExprForSelfWrites(lhs, scanCtx: scanCtx, into: &written)
                    && scanExprForSelfWrites(rhs, scanCtx: scanCtx, into: &written)
            case .range(let start, let end, _):
                return scanExprForSelfWrites(start, scanCtx: scanCtx, into: &written)
                    && scanExprForSelfWrites(end, scanCtx: scanCtx, into: &written)
            case .member(let base, _):
                return scanExprForSelfWrites(base, scanCtx: scanCtx, into: &written)
            case .index(let base, let idx):
                return scanExprForSelfWrites(base, scanCtx: scanCtx, into: &written)
                    && scanExprForSelfWrites(idx, scanCtx: scanCtx, into: &written)
            case .slice(let base, let start, let end, _):
                return scanExprForSelfWrites(base, scanCtx: scanCtx, into: &written)
                    && (start.map { scanExprForSelfWrites($0, scanCtx: scanCtx, into: &written) } ?? true)
                    && (end.map { scanExprForSelfWrites($0, scanCtx: scanCtx, into: &written) } ?? true)
            case .call(let callee, _, let args):
                if case .member(let recv, _) = callee, isSelfRooted(recv) { return false }
                if !scanExprForSelfWrites(callee, scanCtx: scanCtx, into: &written) { return false }
                for arg in args {
                    if arg.mode != .borrow, !recordSelfMutation(arg.value, scanCtx: scanCtx, into: &written) {
                        return false
                    }
                    if !scanExprForSelfWrites(arg.value, scanCtx: scanCtx, into: &written) { return false }
                }
                return true
            case .ifExpr(let cond, let thenB, let elseB):
                guard scanExprForSelfWrites(cond, scanCtx: scanCtx, into: &written),
                    scanBlockForSelfWrites(thenB, scanCtx: scanCtx, into: &written)
                else { return false }
                if let elseB { return scanBlockForSelfWrites(elseB, scanCtx: scanCtx, into: &written) }
                return true
            case .block(let b):
                return scanBlockForSelfWrites(b, scanCtx: scanCtx, into: &written)
            case .arrayLit(let elems):
                return elems.allSatisfy { scanExprForSelfWrites($0, scanCtx: scanCtx, into: &written) }
            default:
                return false
        }
    }
}

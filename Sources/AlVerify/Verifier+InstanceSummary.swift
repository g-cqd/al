internal import AlCheck
internal import AlParse

extension Verifier {
    /// Sound modular contract abstraction for ALREADY-VERIFIED large/looping instance methods (`self.m(...)`).
    /// Prevents exponential multi-level inlining across state-machine dispatchers (e.g. `HTTP2Connection`,
    /// `ConnSlab`, `WebSocket`, `HPACKDynamicTable`) while preserving 100% soundness:
    /// - Only triggers when `ctx.verifiedFunctions.contains(call.key)` (the callee itself is already `.proven`)
    ///   and `bodyNeedsModularAbstraction(entry.decl.body)` is true (small helpers keep exact field inlining).
    /// - Asserts every `spec.requires` at the call site using `subEnv` (including `self.<field>` and
    ///   struct-parameter fields).
    /// - Havocs every `mut Span` argument AND, for `mut self` methods, computes the exact frame of `self.<field>`
    ///   written by the callee body (conservatively havocking ALL `self.<field>` if `self` is reassigned or
    ///   passed mutably to any sub-call), preserving unmodified read-only fields like `self.capacity`.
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
            let writtenFields = collectSelfWrittenFields(entry.decl.body)
            for (k, b) in call.selfBindings where k.hasPrefix("self.") {
                if let written = writtenFields, !written.contains(k) { continue }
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

    /// Soundly collects the exact set of `"self.<field>"` bindings written anywhere in `block`.
    /// Returns `nil` (conservative "all `self` fields may be modified") if `self` is reassigned as a whole,
    /// passed as `mut`/`move` to any call, or invoked as the receiver of a sub-method call.
    static func collectSelfWrittenFields(_ block: BlockExpr) -> Set<String>? {
        var written: Set<String> = []
        guard scanBlockForSelfWrites(block, into: &written) else { return nil }
        return written
    }

    private static func scanBlockForSelfWrites(_ block: BlockExpr, into written: inout Set<String>) -> Bool {
        for stmt in block.statements where !scanStmtForSelfWrites(stmt, into: &written) {
            return false
        }
        if let trailing = block.trailingExpr, !scanExprForSelfWrites(trailing, into: &written) {
            return false
        }
        return true
    }

    private static func scanStmtForSelfWrites(_ stmt: Stmt, into written: inout Set<String>) -> Bool {
        switch stmt {
            case .letBind(_, _, let val), .asyncLetBind(_, _, let val), .ghostBind(_, _, let val),
                .varBind(_, _, let val), .expr(let val), .throwStmt(let val):
                return scanExprForSelfWrites(val, into: &written)
            case .assign(let name, _, let val):
                if name == "self" { return false }
                return scanExprForSelfWrites(val, into: &written)
            case .memberAssign(let base, let field, _, let val):
                if base == "self" { written.insert("self.\(field)") }
                return scanExprForSelfWrites(val, into: &written)
            case .indexAssign(let base, let idx, let val):
                if base == "self" { return false }
                return scanExprForSelfWrites(idx, into: &written) && scanExprForSelfWrites(val, into: &written)
            case .returnStmt(let opt):
                return opt.map { scanExprForSelfWrites($0, into: &written) } ?? true
            case .forRange(let fr):
                return scanExprForSelfWrites(fr.start, into: &written)
                    && scanExprForSelfWrites(fr.end, into: &written)
                    && scanBlockForSelfWrites(fr.body, into: &written)
            case .forIn(let fi):
                return scanExprForSelfWrites(fi.collection, into: &written)
                    && scanBlockForSelfWrites(fi.body, into: &written)
            case .forCond(let fc):
                return scanExprForSelfWrites(fc.cond, into: &written)
                    && scanBlockForSelfWrites(fc.body, into: &written)
            case .deferStmt(_, let body):
                return scanBlockForSelfWrites(body, into: &written)
            case .breakStmt, .continueStmt:
                return true
        }
    }

    private static func scanExprForSelfWrites(_ expr: Expr, into written: inout Set<String>) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .keyPath, .genericType:
                return true
            case .unary(_, let inner), .tryExpr(let inner), .tryPropagate(let inner), .awaitExpr(let inner),
                .cast(let inner, _), .spread(let inner):
                return scanExprForSelfWrites(inner, into: &written)
            case .mutExpr(let inner), .moveExpr(let inner):
                if case .ident("self") = inner { return false }
                return scanExprForSelfWrites(inner, into: &written)
            case .binary(_, let lhs, let rhs):
                return scanExprForSelfWrites(lhs, into: &written) && scanExprForSelfWrites(rhs, into: &written)
            case .range(let start, let end, _):
                return scanExprForSelfWrites(start, into: &written) && scanExprForSelfWrites(end, into: &written)
            case .member(let base, _):
                return scanExprForSelfWrites(base, into: &written)
            case .index(let base, let idx):
                return scanExprForSelfWrites(base, into: &written) && scanExprForSelfWrites(idx, into: &written)
            case .slice(let base, let start, let end, _):
                return scanExprForSelfWrites(base, into: &written)
                    && (start.map { scanExprForSelfWrites($0, into: &written) } ?? true)
                    && (end.map { scanExprForSelfWrites($0, into: &written) } ?? true)
            case .call(let callee, _, let args):
                if case .member(.ident("self"), _) = callee { return false }
                if !scanExprForSelfWrites(callee, into: &written) { return false }
                for arg in args {
                    if arg.mode != .borrow, case .ident("self") = arg.value { return false }
                    if !scanExprForSelfWrites(arg.value, into: &written) { return false }
                }
                return true
            case .ifExpr(let cond, let thenB, let elseB):
                guard scanExprForSelfWrites(cond, into: &written),
                    scanBlockForSelfWrites(thenB, into: &written)
                else { return false }
                if let elseB { return scanBlockForSelfWrites(elseB, into: &written) }
                return true
            case .block(let b):
                return scanBlockForSelfWrites(b, into: &written)
            case .arrayLit(let elems):
                return elems.allSatisfy { scanExprForSelfWrites($0, into: &written) }
            default:
                return false
        }
    }
}

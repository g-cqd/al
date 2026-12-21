internal import AlCheck
internal import AlParse

extension Verifier {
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
        for cond in lowerInvariantPredicates(
            typeName: owner,
            preds: preds,
            env: sub,
            asObligation: false,
            ctx: &ctx
        ) {
            ctx.assume(cond)
        }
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

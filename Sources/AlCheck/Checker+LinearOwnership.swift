internal import AlParse

/// Rules that keep a linear value single: it is consumed exactly once, on every path.
extension Checker {
    /// A struct that is not `linear` is copied freely, and each copy would carry the linear field: the value
    /// could then be released twice, or never. Only a `linear struct` may hold a linear value.
    static func linearFieldOfCopyableType(
        _ owner: String,
        _ field: String,
        _ type: AlType,
        linearTypes: Set<String>,
        kind: String = "struct"
    ) -> [CheckDiagnostic] {
        guard case .linear(let held) = type.unwrappedSecret, !linearTypes.contains(owner) else { return [] }
        let member = kind == "enum" ? "case" : "field"
        return [
            CheckDiagnostic(
                message:
                    "\(member) '\(owner).\(field)' holds the linear type '\(held)', but '\(owner)' is not linear: a copy of it would duplicate the value (declare 'linear \(kind) \(owner)')",
                functionName: owner
            )
        ]
    }

    /// Who owns a linear parameter: the function, for `move` (it must consume it; `move self` is taken apart by
    /// the method instead), otherwise the caller (borrowed or `mut`: it cannot be consumed here).
    static func registerLinearParameter(_ param: ParamDecl, type: AlType, ctx: inout FunctionContext) {
        if param.name == "self", param.mode == .move { ctx.ownsSelf = true }
        guard type.isLinear else { return }
        if param.mode != .move {
            ctx.borrowedLinearParams.insert(param.name)
        } else if param.name != "self" {
            ctx.unconsumedLinear.insert(param.name)
        }
    }

    /// `t = other` while `t` still holds a linear value drops that value unconsumed. Once `t` was consumed, the
    /// assignment gives it a new value, which has to be consumed in turn.
    static func checkLinearReassignment(_ target: String, value: AlType, ctx: inout FunctionContext) {
        guard value.isLinear || ctx.env[target]?.isLinear == true else { return }
        if ctx.unconsumedLinear.contains(target) {
            ctx.error(
                "linear value '\(target)' is overwritten before it is consumed: consume it first, or the value it holds is lost"
            )
        } else if ctx.env[target] != nil {
            ctx.consumedLinear.remove(target)
            ctx.unconsumedLinear.insert(target)
        }
    }

    /// A linear value that is the result of a statement, or bound to `_`, is never consumed.
    static func rejectDiscardedLinear(_ type: AlType, of expr: Expr, ctx: inout FunctionContext) {
        guard type.isLinear else { return }
        ctx.error("this linear value is discarded: bind it and consume it, or pass it to a function that takes it")
    }

    /// Reading a field of, or calling a borrowing method on, a linear value that nobody owns leaves it unconsumed.
    static func rejectUnownedLinear(_ type: AlType, _ expr: Expr, use: String, ctx: inout FunctionContext) {
        guard type.isLinear, isLinearTemporary(expr, ctx: ctx) else { return }
        ctx.error("\(use) a linear value that nobody owns leaves it unconsumed: bind it first")
    }

    /// A method that takes `move self` consumes its receiver. One that only borrows it cannot be called on a
    /// value nobody owns.
    static func consumeOrRejectLinearReceiver(name: String, callee: Expr, ctx: inout FunctionContext) {
        guard case .member(let receiver, let method) = callee else { return }
        if ctx.consumingMethods.contains(name) {
            if case .ident(let binding) = receiver {
                consumeLinear(binding, ctx: &ctx)
            } else if case .member(let base, let field) = receiver {
                consumeLinearField(of: base, field, ctx: &ctx)
            }
        } else if let receiverType = ctx.fnSigs[name]?.params.first {
            rejectUnownedLinear(receiverType, receiver, use: "calling '\(method)' on", ctx: &ctx)
        }
    }

    /// A value owned by nobody: anything that is not a place. A call, a conditional, a block, a `move`.
    private static func isLinearTemporary(_ expr: Expr, ctx: FunctionContext) -> Bool {
        switch expr {
            case .ident: false
            case .member(let base, _), .index(let base, _): isLinearTemporary(base, ctx: ctx)
            default: true
        }
    }

    /// A linear field belongs to the value that holds it. It is consumed only when that value is taken apart,
    /// which is what a `move self` method of its type does, once per field.
    static func consumeLinearField(of base: Expr, _ field: String, ctx: inout FunctionContext) {
        guard base == .ident("self"), ctx.ownsSelf else {
            ctx.error(
                "linear field '.\(field)' cannot be consumed here: its owner would keep a value that is gone (only a 'move self' method of the owner takes it apart)"
            )
            return
        }
        if !ctx.consumedLinear.insert("self.\(field)").inserted {
            ctx.error("linear field 'self.\(field)' cannot be moved more than once")
        }
    }

    /// Assigning to a linear field drops the value it held. Only an initializer, which starts with nothing,
    /// sets one.
    static func rejectLinearFieldOverwrite(target: String, field: String, value: AlType, ctx: inout FunctionContext) {
        guard value.isLinear, !(target == "self" && ctx.fnName.hasSuffix(".init")) else { return }
        ctx.error(
            "linear field '\(target).\(field)' cannot be assigned: the value it holds would be lost (build a new '\(target)' instead)"
        )
    }

    /// A linear temporary lent to a parameter that only borrows it is still owned by nobody when the call
    /// returns.
    static func rejectLentLinearTemporaries(
        name: String,
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) {
        guard let sig = ctx.fnSigs[name] else { return }
        // A method's signature starts with its receiver.
        let offset = sig.paramModes.count == args.count + 1 ? 1 : 0
        for (index, arg) in args.enumerated() where index < argTypes.count && argTypes[index].isLinear {
            // A value moved out of its binding for the call is owned by nobody either.
            var given = arg.value
            if case .moveExpr(let inner) = given { given = inner }
            let isMoved = arg.mode == .move || given != arg.value
            guard isMoved || isLinearTemporary(given, ctx: ctx) else { continue }
            guard index + offset < sig.paramModes.count else { continue }
            if sig.paramModes[index + offset] != .move {
                ctx.error(
                    "argument \(index + 1) of '\(name)' is a linear value that nobody owns: the parameter only borrows it, so it is never consumed (bind it first)"
                )
            }
        }
    }

    /// A binding named like a linear value that is still to be consumed would hide it: what is consumed under
    /// that name afterwards is the new binding, and the hidden value is lost.
    static func rejectHidingUnconsumedLinear(_ name: String, ctx: inout FunctionContext) {
        guard ctx.unconsumedLinear.contains(name) else { return }
        ctx.error("'\(name)' would hide a linear value of the same name that is not consumed yet")
    }

    /// A new linear binding may reuse the name of one that was consumed: it is a value of its own, to be
    /// consumed in turn. (Only for a linear binding: it puts the name back among the consumed ones before its
    /// scope ends, so a later use of the earlier value is still reported.)
    static func beginLinearBinding(_ name: String, ctx: inout FunctionContext) {
        ctx.borrowedLinearParams.remove(name)
        ctx.consumedLinear.remove(name)
        ctx.unconsumedLinear.insert(name)
    }

    /// `break` and `continue` leave the loop body: a linear value created in it and not consumed, by this point
    /// or by a `defer` of the body, is lost.
    static func checkLinearOnLoopExit(_ keyword: String, ctx: inout FunctionContext) {
        guard let baseline = ctx.loopLinearBaselines.last else { return }
        guard !ctx.unconsumedLinear.subtracting(baseline.linear).isEmpty else { return }
        var sim = ctx
        sim.diagnostics = []
        sim.activeDeferBlocks = []
        if baseline.defers < ctx.activeDeferBlocks.count {
            for entry in ctx.activeDeferBlocks[baseline.defers...].reversed() where !entry.onError {
                checkDeferBody(entry.body, errorBinding: entry.errorBinding, ctx: &sim)
            }
        }
        for leaked in sim.unconsumedLinear.subtracting(baseline.linear).sorted() {
            ctx.error("linear value '\(leaked)' is not consumed on '\(keyword)'")
        }
    }
}

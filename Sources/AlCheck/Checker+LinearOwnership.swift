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
        guard isLinearType(type, linearTypes: linearTypes), !linearTypes.contains(owner) else { return [] }
        let held: String =
            switch type.unwrappedSecret {
                case .linear(let name), .enumType(let name): name
                default: "\(type)"
            }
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
        guard ctx.isLinear(type) else { return }
        if param.mode != .move {
            ctx.borrowedLinearParams.insert(param.name)
        } else if param.name != "self" {
            ctx.unconsumedLinear.insert(param.name)
        } else {
            // A `move self` method is what ends the value. What the value holds that is itself linear has to
            // end with it: each linear field of a struct, the payload of an enum.
            ctx.unconsumedLinear.formUnion(linearPartsOfSelf(type, ctx: ctx))
        }
    }

    /// What a `move self` method has to consume: `self.field` for each linear field of a struct, `self` for an
    /// enum one of whose cases holds a linear value (it is taken apart by `switch self`).
    private static func linearPartsOfSelf(_ type: AlType, ctx: FunctionContext) -> [String] {
        if case .enumType(let name) = type.unwrappedSecret {
            let holdsLinear = ctx.enumLayouts[name]?.cases.contains { $0.payloadType.map(ctx.isLinear) == true } == true
            return holdsLinear ? ["self"] : []
        }
        guard let owner = structTypeName(type), let layout = ctx.structLayouts[owner] else { return [] }
        return layout.fields.filter { ctx.isLinear($0.type) }.map { "self.\($0.name)" }
    }

    /// `self` consumed as a whole by a `move self` method (passed on, returned, or taken apart by `switch`):
    /// its linear fields go with it. Returns whether `name` was handled here.
    static func consumeWholeSelf(ctx: inout FunctionContext) {
        if ctx.consumedLinear.contains(where: { $0.hasPrefix("self.") }) {
            ctx.error("'self' cannot be consumed as a whole: some of its linear fields were already consumed")
        }
        for field in ctx.unconsumedLinear where field.hasPrefix("self.") { ctx.unconsumedLinear.remove(field) }
        if ctx.consumedLinear.contains("self") {
            ctx.error("linear value 'self' cannot be moved more than once")
        } else {
            ctx.unconsumedLinear.remove("self")
            ctx.consumedLinear.insert("self")
        }
    }

    /// Whether `name` is a linear value this function owns and has not consumed yet.
    static func isOwnedLinear(_ name: String, ctx: FunctionContext) -> Bool {
        if ctx.unconsumedLinear.contains(name) { return true }
        return name == "self" && ctx.ownsSelf && !ctx.consumedLinear.contains("self")
            && ctx.env["self"].map(ctx.isLinear) == true
    }

    /// A function gives its caller a linear value it owns. One it only borrows stays the caller's: returning
    /// it would make two.
    static func rejectReturningBorrowed(_ expr: Expr, type: AlType, ctx: inout FunctionContext) {
        if case .ident(let name) = expr, ctx.borrowedLinearParams.contains(name) {
            ctx.error(
                "linear value '\(name)' is only borrowed here and cannot be returned: its owner would still hold it (take it as 'move \(name)')"
            )
        }
        // A linear field given as the result leaves its owner: legal only where the owner is being taken apart.
        if ctx.isLinear(type), case .member(let base, let field) = expr {
            consumeLinearField(of: base, field, ctx: &ctx)
        }
    }

    /// A field that moved out of `self` is gone, and `self` is no longer a whole value that could be lent.
    static func rejectUseOfMovedField(_ base: Expr, _ field: String, ctx: inout FunctionContext) {
        guard base == .ident("self"), ctx.consumedLinear.contains("self.\(field)") else { return }
        ctx.error("use of linear field 'self.\(field)' after it was moved out of 'self'")
    }

    static func rejectLendingPartialSelf(_ expr: Expr, to use: String, ctx: inout FunctionContext) {
        guard expr == .ident("self"), ctx.ownsSelf, ctx.consumedLinear.contains(where: { $0.hasPrefix("self.") })
        else { return }
        ctx.error("'self' cannot be \(use): some of its linear fields were already moved out")
    }

    /// `t = other` while `t` still holds a linear value drops that value unconsumed. Once `t` was consumed, the
    /// assignment gives it a new value, which has to be consumed in turn.
    static func checkLinearReassignment(_ target: String, value: AlType, ctx: inout FunctionContext) {
        // A value assigned again is a new value, consumed or not before.
        ctx.consumedCopyable.remove(target)
        guard ctx.isLinear(value) || ctx.env[target].map(ctx.isLinear) == true else { return }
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
        guard ctx.isLinear(type) else { return }
        ctx.error("this linear value is discarded: bind it and consume it, or pass it to a function that takes it")
    }

    /// Reading a field of, or calling a borrowing method on, a linear value that nobody owns leaves it unconsumed.
    static func rejectUnownedLinear(_ type: AlType, _ expr: Expr, use: String, ctx: inout FunctionContext) {
        guard ctx.isLinear(type), isLinearTemporary(expr, ctx: ctx) else { return }
        ctx.error("\(use) a linear value that nobody owns leaves it unconsumed: bind it first")
    }

    /// A method that takes `move self` consumes its receiver. One that only borrows it cannot be called on a
    /// value nobody owns.
    static func consumeOrRejectLinearReceiver(
        name: String,
        callee: Expr,
        args: [CallArg],
        ctx: inout FunctionContext
    ) {
        guard case .member(let receiver, let method) = callee else { return }
        // `Type.method(value)`, which is also how a method call on an enum value reaches the checker: the first
        // argument is the receiver.
        if case .ident(let owner) = receiver, ctx.env[owner] == nil, ctx.consumingMethods.contains(name) {
            if let first = args.first, first.mode != .move, case .ident(let binding) = first.value,
                isOwnedLinear(binding, ctx: ctx) || ctx.borrowedLinearParams.contains(binding)
            {
                consumeLinear(binding, ctx: &ctx)
            }
            return
        }
        if ctx.consumingMethods.contains(name) {
            if case .ident(let binding) = receiver {
                consumeLinear(binding, ctx: &ctx)
            } else if case .member(let base, let field) = receiver {
                consumeLinearField(of: base, field, ctx: &ctx)
            }
        } else if let receiverType = ctx.fnSigs[name]?.params.first {
            rejectUnownedLinear(receiverType, receiver, use: "calling '\(method)' on", ctx: &ctx)
            rejectLendingPartialSelf(receiver, to: "used to call '\(method)'", ctx: &ctx)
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
        let key = "self.\(field)"
        if ctx.consumedLinear.contains("self") {
            ctx.error("linear field '\(key)' cannot be consumed: 'self' was already consumed as a whole")
        } else if !ctx.consumedLinear.insert(key).inserted {
            ctx.error("linear field '\(key)' cannot be moved more than once")
        }
        ctx.unconsumedLinear.remove(key)
    }

    /// Assigning to a linear field drops the value it held. Only an initializer, which starts with nothing,
    /// sets one.
    static func rejectLinearFieldOverwrite(target: String, field: String, value: AlType, ctx: inout FunctionContext) {
        guard ctx.isLinear(value), !(target == "self" && ctx.fnName.hasSuffix(".init")) else { return }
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
        for (index, arg) in args.enumerated() where index < argTypes.count && ctx.isLinear(argTypes[index]) {
            rejectLendingPartialSelf(arg.value, to: "passed to '\(name)'", ctx: &ctx)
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

    /// The receiver of a method call is an argument like the others: while a method mutates it, nothing rooted
    /// at it may be passed alongside, and while a method reads it, nothing rooted at it may be passed as `mut`.
    /// (A scalar read from it is a copy taken before the call, and is fine.)
    static func checkReceiverExclusivity(name: String, callee: Expr, args: [CallArg], ctx: inout FunctionContext) {
        checkClosureArgumentExclusivity(name: name, callee: callee, args: args, ctx: &ctx)
        guard case .member(let receiver, let method) = callee, let root = rootBindingName(of: receiver),
            ctx.env[root] != nil, let sig = ctx.fnSigs[name], sig.params.count == args.count + 1
        else { return }
        let mutatesReceiver = sig.paramModes.first == .mut
        for (index, arg) in args.enumerated() {
            var value = arg.value
            var isMut = arg.mode == .mut
            if case .mutExpr(let inner) = value {
                value = inner
                isMut = true
            }
            guard rootBindingName(of: value) == root else { continue }
            if isMut {
                ctx.error(
                    "exclusivity violation: argument \(index + 1) of '\(method)' is 'mut' and reaches '\(root)', which the call already uses as its receiver"
                )
            } else if mutatesReceiver, index + 1 < sig.params.count, !isCopiedScalar(sig.params[index + 1]) {
                ctx.error(
                    "exclusivity violation: argument \(index + 1) of '\(method)' borrows from '\(root)' while '\(method)' mutates it"
                )
            }
        }
    }

    /// A closure passed to a call runs during it. If it captured a value the same call holds as `mut` (an
    /// argument, or the receiver of a mutating method), the closure and the callee reach the same storage:
    /// the callee's view of it, and any proof about it, no longer describe what happens.
    private static func checkClosureArgumentExclusivity(
        name: String,
        callee: Expr,
        args: [CallArg],
        ctx: inout FunctionContext
    ) {
        guard let sig = ctx.fnSigs[name] else { return }
        let offset = sig.params.count == args.count + 1 ? 1 : 0
        var held: Set<String> = []
        if offset == 1, sig.paramModes.first == .mut, case .member(let receiver, _) = callee,
            let root = rootBindingName(of: receiver), ctx.env[root] != nil
        {
            held.insert(root)
        }
        for arg in args {
            if case .mutExpr(let inner) = arg.value, let root = rootBindingName(of: inner) { held.insert(root) }
            if arg.mode == .mut, let root = rootBindingName(of: arg.value) { held.insert(root) }
        }
        guard !held.isEmpty else { return }
        for (index, arg) in args.enumerated() where index + offset < sig.params.count {
            guard case .fnType = sig.params[index + offset].unwrappedSecret,
                let captures = capturesOfFunctionValue(arg.value, ctx: ctx)
            else { continue }
            for captured in captures.intersection(held).sorted() {
                ctx.error(
                    "exclusivity violation: the closure in argument \(index + 1) uses '\(captured)', which this call holds as 'mut'"
                )
            }
        }
    }

    private static func isCopiedScalar(_ type: AlType) -> Bool {
        switch type.unwrappedSecret {
            case .span, .structType, .linear, .fnType: false
            default: true
        }
    }
}

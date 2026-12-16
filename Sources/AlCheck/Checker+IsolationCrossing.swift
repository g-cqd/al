internal import AlParse

/// What may pass from one isolation to another: into an actor and back, into a child task, into a new actor.
extension Checker {
    /// Why a value of `type` cannot be handed to another isolation, or `nil` when it can.
    ///
    /// A `Sendable` value can: both sides may use it. A value with one owner can as well, moved or lent while
    /// its owner waits: a linear value, a `local struct`, a span. But only as far as what it *holds* allows:
    /// a field that can be copied and is not `Sendable` may have been copied out before the hand-over, and the
    /// receiver can copy it out too, so both sides would reach the same memory.
    static func whyCannotCross(_ type: AlType, ctx: FunctionContext, visiting: Set<String> = []) -> String? {
        switch type.unwrappedSecret {
            case .span(let element):
                return whyNotSendable(element, ctx: ctx).map { "its elements are not Sendable (\($0))" }
            case .enumType(let name) where ctx.linearTypes.contains(name):
                guard !visiting.contains(name), let layout = ctx.enumLayouts[name] else { return nil }
                for payload in layout.cases.compactMap(\.payloadType) {
                    if let why = whyCannotCross(payload, ctx: ctx, visiting: visiting.union([name])) {
                        return "'\(name)' holds a value that cannot cross: \(why)"
                    }
                }
                return nil
            case .linear(let name), .structType(let name):
                guard let layout = ctx.structLayouts[name], type.isLinear || layout.isLocal else {
                    return whyNotSendable(type, ctx: ctx)
                }
                guard !visiting.contains(name) else { return nil }
                for field in layout.fields {
                    if let why = whyCannotCross(field.type, ctx: ctx, visiting: visiting.union([name])) {
                        return "field '\(name).\(field.name)' cannot cross: \(why)"
                    }
                }
                return nil
            default:
                return whyNotSendable(type, ctx: ctx)
        }
    }

    /// The isolation a call to `name` crosses into, or `nil` when the caller is already in it.
    static func isolationCrossed(name: String, callee: Expr, ctx: FunctionContext) -> String? {
        guard case .actor(let target)? = ctx.fnIsolation[name] else { return nil }
        if !ctx.isolation.matchesDomain(.actor(target)) { return target }
        guard ctx.actorTypes.contains(target), case .member(let receiver, _) = callee else { return nil }
        // Another instance of the same actor is another isolation; `Type.make()` names no instance.
        let namesTheType = receiver == .ident(target) && ctx.env[target] == nil
        return receiver == .ident("self") || namesTheType ? nil : target
    }

    /// A call into another isolation hands its arguments to code that runs under a different lock, and hands
    /// the result back.
    static func checkValuesCrossingIsolation(
        name: String,
        callee: Expr,
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) {
        guard let target = isolationCrossed(name: name, callee: callee, ctx: ctx), let sig = ctx.fnSigs[name] else {
            return
        }
        let shown = (name.firstRange(of: "__ov").map { String(name[..<$0.lowerBound]) } ?? name)
            .replacing("__get_", with: "")
        // A method's signature starts with its receiver.
        let offset = sig.params.count == args.count + 1 ? 1 : 0
        for (index, type) in argTypes.enumerated() {
            let declared = index + offset < sig.params.count ? sig.params[index + offset] : type
            if case .fnType = declared.unwrappedSecret, index < args.count {
                // A function value brings what it captured.
                guard let captures = capturesOfFunctionValue(args[index].value, ctx: ctx) else { continue }
                let found = hazards(of: args[index].value, capturing: captures, ctx: ctx)
                for captured in found.keys.sorted() {
                    ctx.error(
                        "argument \(index + 1) of '\(shown)' crosses into 'isolated(\(target))' and \(found[captured] ?? "")"
                    )
                }
            } else if let why = whyCannotCross(type, ctx: ctx) {
                ctx.error(
                    "argument \(index + 1) of '\(shown)' crosses into 'isolated(\(target))' and its type is not Sendable (\(why))"
                )
            }
        }
        if let why = whyCannotCross(sig.returnType, ctx: ctx) {
            ctx.error("the result of '\(shown)' leaves 'isolated(\(target))' and its type is not Sendable (\(why))")
        }
    }

    /// A new actor keeps what it is built from: each value given to it becomes state that only the actor may
    /// reach, so it has to be something the builder can no longer reach, or that both may use.
    static func checkValuesGivenToNewActor(typeName: String, argTypes: [AlType], ctx: inout FunctionContext) {
        guard ctx.actorTypes.contains(typeName) else { return }
        for (index, type) in argTypes.enumerated() {
            if let why = whyCannotCross(type, ctx: ctx) {
                ctx.error(
                    "argument \(index + 1) of '\(typeName)' becomes state of the new actor and its type is not Sendable (\(why))"
                )
            }
        }
    }
}

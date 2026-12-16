internal import AlParse

/// An enum declared `linear` has an enum type like any other; what makes its values linear is the declaration.
/// These are the places where that is looked up, and the rules for taking such a value apart with `switch`.
extension Checker {
    /// Whether values of `type` are linear: a linear struct, or an enum declared `linear`.
    static func isLinearType(_ type: AlType, linearTypes: Set<String>) -> Bool {
        if type.isLinear { return true }
        if case .enumType(let name) = type.unwrappedSecret { return linearTypes.contains(name) }
        return false
    }

    /// Who owns the payloads a `switch` binds.
    enum PayloadOwnership {
        /// The subject is not linear: nothing to track.
        case untracked
        /// The subject was owned and is consumed by the `switch`: each arm owns the payload it binds.
        case owned
        /// The subject is only borrowed (a parameter, a field): so are the payloads.
        case borrowed
    }

    /// Decides who owns the payloads of `switch subject`, and consumes the subject when it is taken apart.
    static func beginLinearSwitch(_ subject: Expr, type: AlType, ctx: inout FunctionContext) -> PayloadOwnership {
        guard ctx.isLinear(type) else { return .untracked }
        guard case .ident(let name) = subject else {
            // A value nobody owns yet is owned by the switch; a field stays with its owner.
            if case .member = subject { return .borrowed }
            return .owned
        }
        if ctx.unconsumedLinear.contains(name) {
            consumeLinear(name, ctx: &ctx)
            return .owned
        }
        return .borrowed
    }

    /// Binds what the patterns of `arm` introduce, and reports which cases it covers.
    static func bindSwitchPatterns(
        _ arm: SwitchArm,
        of subject: (layout: EnumLayout?, type: AlType),
        payloads: PayloadOwnership,
        ctx: inout FunctionContext
    ) -> (isCatchAll: Bool, cases: Set<String>, linearBindings: [String]) {
        var isCatchAll = arm.isDefault
        var cases: Set<String> = []
        var linearBindings: [String] = []
        for pattern in arm.patterns {
            switch pattern {
                case .wildcard:
                    isCatchAll = true
                case .enumCase(let caseName, let bindings):
                    cases.insert(caseName)
                    guard let payloadType = subject.layout?.case(caseName)?.payloadType else { continue }
                    let binding = bindings.first
                    if let binding { ctx.env[binding] = payloadType }
                    guard ctx.isLinear(payloadType), payloads != .untracked else { continue }
                    switch (payloads, binding) {
                        case (.owned, let name?) where name != "_":
                            beginLinearBinding(name, ctx: &ctx)
                            linearBindings.append(name)
                        case (.owned, _):
                            ctx.error(
                                "case '.\(caseName)' holds a linear value: bind it and consume it, or it is lost with the enum"
                            )
                        case (_, let name?):
                            ctx.borrowedLinearParams.insert(name)
                        default:
                            break
                    }
                case .intLit(let value):
                    checkLiteralFits(.intLit(value), as: subject.type, what: "switch case pattern", ctx: &ctx)
                case .bigIntLit(let value):
                    checkLiteralFits(.bigIntLit(value), as: subject.type, what: "switch case pattern", ctx: &ctx)
                case .charLit:
                    break
            }
        }
        if isCatchAll, payloads == .owned, let layout = subject.layout {
            let lost = layout.cases.filter { $0.payloadType.map(ctx.isLinear) == true }.map { ".\($0.name)" }
            if !lost.isEmpty {
                ctx.error(
                    "a default case would lose the linear value held by \(lost.joined(separator: ", ")): name each such case and consume what it holds"
                )
            }
        }
        return (isCatchAll, cases, linearBindings)
    }

    /// At the end of an arm, the payload it was given must be gone. The names are the arm's own: they are
    /// removed so that the comparison between arms only sees what the arms share.
    static func endLinearPayloads(_ bindings: [String], exits: Bool, ctx: inout FunctionContext) {
        for name in bindings {
            if ctx.unconsumedLinear.remove(name) != nil, !exits {
                ctx.error("linear value '\(name)' bound by this case is never consumed")
            }
            ctx.consumedLinear.remove(name)
        }
    }
}

extension Checker.FunctionContext {
    /// Whether values of `type` are linear in this module (see `Checker.isLinearType`).
    func isLinear(_ type: AlType) -> Bool { Checker.isLinearType(type, linearTypes: linearTypes) }
}

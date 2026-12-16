internal import AlParse

/// `Sendable`: one value of the type may be used by two tasks at once without a race. al has no reference
/// types, so the compiler derives it from what a type is made of; nothing has to be written.
extension Checker {
    /// The name of the address type: an integer that stands for a place in memory. A value that holds one
    /// reaches memory nobody else knows it shares, so it is the one scalar that is not `Sendable`.
    static let rawAddressType = "RawAddress"
    /// The conformance written by a type whose author asserts that it synchronises itself.
    static let unsafeSendableConformance = "unsafe Sendable"

    /// The types declared `: unsafe Sendable`.
    static func typesAssertedSendable(_ conformances: [String: [TypeExpr]]) -> Set<String> {
        Set(conformances.filter { $0.value.contains(.named(name: unsafeSendableConformance, args: [])) }.keys)
    }

    /// What the derivation needs to know about the module's types.
    struct SendableFacts {
        let linearTypes: Set<String>
        let actorTypes: Set<String>
        let structLayouts: [String: StructLayout]
        let enumLayouts: [String: EnumLayout]
        let unsafeSendable: Set<String>
    }

    static func whyNotSendable(_ type: AlType, ctx: FunctionContext) -> String? {
        let facts = SendableFacts(
            linearTypes: ctx.linearTypes,
            actorTypes: ctx.actorTypes,
            structLayouts: ctx.structLayouts,
            enumLayouts: ctx.enumLayouts,
            unsafeSendable: ctx.unsafeSendable
        )
        return whyNotSendable(type, facts, visiting: [])
    }

    /// Why `type` is not `Sendable`, or `nil` when it is.
    ///
    /// - A number, a `bool`, a `Str`, and an enum or struct made only of `Sendable` parts are.
    /// - `Atomic`, `Mutex`, `Semaphore` and actors are: they synchronise.
    /// - A span and a `local struct` are not: they borrow storage someone else owns.
    /// - A linear value is not: it has one owner.
    /// - `RawAddress` is not, and so is anything that holds one, unless its type says `unsafe Sendable`.
    ///
    /// A function value counts as `Sendable` here; what it captured is not known from its type yet.
    static func whyNotSendable(_ type: AlType, _ ctx: SendableFacts, visiting: Set<String>) -> String? {
        switch type.unwrappedSecret {
            case .span:
                return "a span borrows storage that its owner may change"
            case .untrusted(let inner):
                return whyNotSendable(inner, ctx, visiting: visiting)
            case .enumType(let name):
                if ctx.linearTypes.contains(name) { return "'\(name)' is linear: it has one owner" }
                guard !visiting.contains(name), let layout = ctx.enumLayouts[name] else { return nil }
                for payload in layout.cases.compactMap(\.payloadType) {
                    if let why = whyNotSendable(payload, ctx, visiting: visiting.union([name])) {
                        return "'\(name)' holds a value that is not: \(why)"
                    }
                }
                return nil
            case .structType(let name), .linear(let name):
                if isThreadSafeSyncType(type, actorTypes: ctx.actorTypes) { return nil }
                // A specialization of a generic type is named `Base__Arguments`.
                let base = name.firstRange(of: "__").map { String(name[..<$0.lowerBound]) } ?? name
                if ctx.unsafeSendable.contains(name) || ctx.unsafeSendable.contains(base) { return nil }
                if type.isLinear { return "'\(name)' is linear: it has one owner" }
                if name == rawAddressType { return "a '\(rawAddressType)' reaches memory that may be shared" }
                guard !visiting.contains(name), let layout = ctx.structLayouts[name] else { return nil }
                if layout.isLocal { return "'\(name)' is a 'local struct': it borrows storage on a stack" }
                for field in layout.fields {
                    if let why = whyNotSendable(field.type, ctx, visiting: visiting.union([name])) {
                        return "field '\(name).\(field.name)' is not: \(why)"
                    }
                }
                return nil
            default:
                return nil
        }
    }

    /// The outer bindings a concurrent closure may not use because their type is not `Sendable`, each with the
    /// reason. A span is left to the rule for spans (it may be read, not written), and so is a `local struct`.
    static func outerNonSendableBindings(in ctx: FunctionContext) -> [String: String] {
        guard !ctx.isUnsafe else { return [:] }
        var found: [String: String] = [:]
        for (name, type) in ctx.env {
            if case .span = type.unwrappedSecret { continue }
            if let owner = structTypeName(type), ctx.structLayouts[owner]?.isLocal == true { continue }
            if let why = whyNotSendable(type, ctx: ctx) { found[name] = why }
        }
        return found
    }

    /// A type that says `: Sendable` promises it: the promise is checked against what the type holds. For a
    /// generic type that is every instantiation in the module, and the fields that do not depend on its
    /// parameters. `unsafe Sendable` asserts it instead, which makes no sense for a value that has one owner
    /// or that borrows a stack frame.
    static func checkDeclaredSendable(
        _ module: ModuleFile,
        tables: ModuleTables,
        conformances: [String: [TypeExpr]]
    ) -> [CheckDiagnostic] {
        let facts = SendableFacts(
            linearTypes: tables.linearTypes,
            actorTypes: tables.actorTypes,
            structLayouts: tables.structLayouts,
            enumLayouts: tables.enumLayouts,
            unsafeSendable: tables.unsafeSendable
        )
        let promise = TypeExpr.named(name: "Sendable", args: [])
        let assertion = TypeExpr.named(name: unsafeSendableConformance, args: [])
        let start = min(module.localDeclStartIndex, module.declarations.count)
        var found: [CheckDiagnostic] = []
        func report(_ name: String, _ message: String) {
            found.append(CheckDiagnostic(message: message, functionName: name))
        }
        func checkPromise(_ name: String, _ type: AlType) {
            if let why = whyNotSendable(type, facts, visiting: []) {
                report(name, "'\(name)' is declared 'Sendable' but is not: \(why)")
            }
        }
        for decl in module.declarations[start...] {
            switch decl {
                case .structDecl(let d):
                    if d.conformances.contains(assertion), d.isLinear || d.isLocal {
                        let kind =
                            d.isLinear ? "linear: it has one owner" : "a 'local struct': it borrows a stack frame"
                        report(d.name, "'\(d.name)' cannot be 'unsafe Sendable': it is \(kind)")
                    }
                    guard d.conformances.contains(promise) else { continue }
                    if d.genericParams.isEmpty {
                        checkPromise(d.name, d.isLinear ? .linear(d.name) : .structType(d.name))
                        continue
                    }
                    let parameters = Set(d.genericParams.map(\.name))
                    for field in d.fields {
                        guard case .named(let typeName, _) = field.type, !parameters.contains(typeName) else {
                            continue
                        }
                        let fieldType: AlType? =
                            if tables.structLayouts[typeName] != nil {
                                tables.linearTypes.contains(typeName) ? .linear(typeName) : .structType(typeName)
                            } else if tables.enumLayouts[typeName] != nil {
                                .enumType(typeName)
                            } else if typeName == "Span" {
                                .span(.u8)
                            } else {
                                nil
                            }
                        if let fieldType, let why = whyNotSendable(fieldType, facts, visiting: []) {
                            report(
                                d.name,
                                "'\(d.name)' is declared 'Sendable' but field '\(field.name)' is not: \(why)"
                            )
                        }
                    }
                    for instance in tables.structLayouts.keys.sorted() where instance.hasPrefix(d.name + "__") {
                        checkPromise(instance, .structType(instance))
                    }
                // `enum E: Sendable` is read by the parser as a raw type, which `Sendable` is not.
                case .enumDecl(let d) where d.rawType == promise || conformances[d.name]?.contains(promise) == true:
                    checkPromise(d.name, .enumType(d.name))
                default:
                    break
            }
        }
        return found
    }

    /// A value that is not `Sendable` cannot be shared, but it can be lent to one child task: the code that
    /// starts an `async let` then leaves the value alone until it has awaited the child. (The tasks of a
    /// `TaskGroup` are several: a value lent to them would be shared among them, so that stays an error.)
    struct ChildLoans {
        /// While an `async let` initializer is checked: the outer bindings it may borrow, and those it did.
        var candidates: [String: String] = [:]
        var borrowed: Set<String> = []
        /// What is lent, to which child, and the depth of the block that started the child.
        var lent: [String: (child: String, depth: Int)] = [:]
        var blockDepth = 0
    }

    /// Runs `check` on the initializer of `async let child`, then records what it borrowed as lent to `child`.
    static func lendingToChild<T>(
        _ child: String,
        ctx: inout FunctionContext,
        _ check: (inout FunctionContext) -> T
    ) -> T {
        let saved = (ctx.childLoans.candidates, ctx.childLoans.borrowed, ctx.concurrentOuterNonSendable)
        // Only a linear value can be lent: it has one owner, so nothing else reaches it meanwhile. A value
        // that can be copied may have been copied, or captured by a closure, before the child started.
        let scope = ctx
        let nonSendable = outerNonSendableBindings(in: ctx)
        ctx.childLoans.candidates = nonSendable.filter { scope.env[$0.key].map(scope.isLinear) == true }
        ctx.concurrentOuterNonSendable.merge(nonSendable.filter { ctx.childLoans.candidates[$0.key] == nil }) {
            old,
            _ in old
        }
        ctx.childLoans.borrowed = []
        let result = check(&ctx)
        for name in ctx.childLoans.borrowed { ctx.childLoans.lent[name] = (child, ctx.childLoans.blockDepth) }
        (ctx.childLoans.candidates, ctx.childLoans.borrowed, ctx.concurrentOuterNonSendable) = saved
        return result
    }

    /// A use of the outer binding `name`: an error while it is lent to a child, a loan when a child's
    /// initializer is what uses it. Returns whether the use was a loan.
    static func checkChildLoan(_ name: String, ctx: inout FunctionContext) -> Bool {
        if let loan = ctx.childLoans.lent[name] {
            ctx.error(
                "'\(name)' is lent to the child task '\(loan.child)' and cannot be used until 'await \(loan.child)': its type is not Sendable"
            )
            return true
        }
        guard ctx.detachedCode?.kind == .asyncLet, ctx.childLoans.candidates[name] != nil, !ctx.movingOut else {
            return false
        }
        ctx.childLoans.borrowed.insert(name)
        return true
    }

    /// `await child` in the block that started `child` ends its loans; so does the end of that block, where the
    /// child is joined. An `await` nested in a branch or a loop does not: the other path has not waited.
    static func endChildLoans(awaiting child: String? = nil, ctx: inout FunctionContext) {
        let depth = ctx.childLoans.blockDepth
        ctx.childLoans.lent = ctx.childLoans.lent.filter { entry in
            entry.value.depth != depth || (child != nil && entry.value.child != child)
        }
    }

    /// A call into another isolation (another actor, or another instance of the same one) hands its arguments
    /// to code that runs under a different lock, and hands the result back. A value that can be copied and is
    /// not `Sendable` would then be reachable from both sides. A linear value is fine: it is moved or lent,
    /// and the caller waits. A span is lent for the call in the same way.
    static func checkValuesCrossingIsolation(
        name: String,
        callee: Expr,
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) {
        guard case .actor(let target)? = ctx.fnIsolation[name], let sig = ctx.fnSigs[name] else { return }
        var crosses = !ctx.isolation.matchesDomain(.actor(target))
        if !crosses, ctx.actorTypes.contains(target), case .member(let receiver, _) = callee {
            // Another instance of the same actor is another isolation; `Type.make()` names no instance.
            let namesTheType = receiver == .ident(target) && ctx.env[target] == nil
            crosses = receiver != .ident("self") && !namesTheType
        }
        guard crosses else { return }
        func problem(_ type: AlType) -> String? {
            if case .span = type.unwrappedSecret { return nil }
            if ctx.isLinear(type) { return nil }
            if let owner = structTypeName(type), ctx.structLayouts[owner]?.isLocal == true { return nil }
            return whyNotSendable(type, ctx: ctx)
        }
        let shown = name.firstRange(of: "__ov").map { String(name[..<$0.lowerBound]) } ?? name
        for (index, type) in argTypes.enumerated() {
            if let why = problem(type) {
                ctx.error(
                    "argument \(index + 1) of '\(shown)' crosses into 'isolated(\(target))' and its type is not Sendable (\(why))"
                )
            }
        }
        if let why = problem(sig.returnType) {
            ctx.error("the result of '\(shown)' leaves 'isolated(\(target))' and its type is not Sendable (\(why))")
        }
    }
}

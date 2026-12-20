internal import AlParse

/// `Sendable`: one value of the type may be used by two tasks at once without a race. al has no reference
/// types, so the compiler derives it from what a type is made of; nothing has to be written.
extension Checker {
    /// The name of the address type: an integer that stands for a place in memory. A value that holds one
    /// reaches memory nobody else knows it shares, so it is the one scalar that is not `Sendable`.
    static let rawAddressType = "RawAddress"
    /// The conformance written by a type whose author asserts that it synchronises itself.
    static let unsafeSendableConformance = "unsafe Sendable"

    /// `T: Sendable` on a generic parameter.
    static let sendableBound = TypeExpr.named(name: "Sendable", args: [])
    private static let pendingBoundCode = "sendable-bound-pending"

    /// A generic is instantiated before the layouts of the module's types exist, and whether a type is
    /// `Sendable` depends on them. The instantiation leaves this note; `resolvingSendableBounds` decides it.
    static func pendingSendableBound(_ type: String, parameter: String, requiredBy owner: String) -> CheckDiagnostic {
        CheckDiagnostic(message: "\(type)|\(parameter)", functionName: owner, code: pendingBoundCode)
    }

    /// Replaces each pending note by an error when the type argument is not `Sendable`, and drops it otherwise.
    static func resolvingSendableBounds(_ diagnostics: [CheckDiagnostic], meta: ModuleMetadata) -> [CheckDiagnostic] {
        guard diagnostics.contains(where: { $0.code == pendingBoundCode }) else { return diagnostics }
        let facts = SendableFacts(
            linearTypes: meta.linearTypes,
            actorTypes: meta.actorTypes,
            structLayouts: meta.structLayouts,
            enumLayouts: meta.enumLayouts,
            unsafeSendable: typesAssertedSendable(meta.typeConformances),
            publicWithoutSendable: meta.concurrency.publicWithoutSendable
        )
        var seen: Set<String> = []
        return diagnostics.compactMap { diagnostic -> CheckDiagnostic? in
            guard diagnostic.code == pendingBoundCode else { return diagnostic }
            let parts = diagnostic.message.split(separator: "|").map(String.init)
            guard parts.count == 2, seen.insert("\(diagnostic.functionName ?? "")|\(diagnostic.message)").inserted
            else {
                return nil
            }
            let (name, parameter) = (parts[0], parts[1])
            let type: AlType? =
                if name == "Span" || name.hasPrefix("Span__") {
                    .span(.u8)
                } else if meta.structLayouts[name] != nil {
                    meta.linearTypes.contains(name) ? .linear(name) : .structType(name)
                } else if meta.enumLayouts[name] != nil {
                    .enumType(name)
                } else {
                    nil  // a scalar, or a name reported elsewhere
                }
            guard let type, let why = whyNotSendable(type, facts, visiting: []) else { return nil }
            return CheckDiagnostic(
                message:
                    "'\(name)' is not Sendable, which '\(diagnostic.functionName ?? "")' requires of '\(parameter)': \(why)",
                functionName: diagnostic.functionName
            )
        }
    }

    /// One pending note for each parameter of a generic type that is bounded `: Sendable`, for the argument it
    /// is instantiated with.
    static func sendableBoundNotes(of owner: String, _ parameters: [GenericParam], arguments: [TypeExpr])
        -> [CheckDiagnostic]
    {
        var notes: [CheckDiagnostic] = []
        for (parameter, argument) in zip(parameters, arguments) where parameter.constraint == sendableBound {
            guard case .named(let raw, let inner) = argument else { continue }
            let name = inner.isEmpty ? raw : (specializedStructName(raw, args: inner) ?? raw)
            notes.append(pendingSendableBound(name, parameter: parameter.name, requiredBy: owner))
        }
        return notes
    }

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
        let publicWithoutSendable: Set<String>
    }

    static func whyNotSendable(_ type: AlType, ctx: FunctionContext) -> String? {
        let facts = SendableFacts(
            linearTypes: ctx.linearTypes,
            actorTypes: ctx.actorTypes,
            structLayouts: ctx.structLayouts,
            enumLayouts: ctx.enumLayouts,
            unsafeSendable: ctx.unsafeSendable,
            publicWithoutSendable: ctx.declared.publicWithoutSendable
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
                // What the type holds comes first: that reason cannot be fixed by stating a word.
                let unstated =
                    ctx.publicWithoutSendable.contains(name) ? "'\(name)' is public and does not state 'Sendable'" : nil
                guard !visiting.contains(name), let layout = ctx.enumLayouts[name] else { return unstated }
                for payload in layout.cases.compactMap(\.payloadType) {
                    if let why = whyNotSendable(payload, ctx, visiting: visiting.union([name])) {
                        return "'\(name)' holds a value that is not: \(why)"
                    }
                }
                return unstated
            case .structType(let name), .linear(let name):
                if isThreadSafeSyncType(type, actorTypes: ctx.actorTypes) { return nil }
                // A specialization of a generic type is named `Base__Arguments`.
                let base = name.firstRange(of: "__").map { String(name[..<$0.lowerBound]) } ?? name
                if ctx.unsafeSendable.contains(name) || ctx.unsafeSendable.contains(base) { return nil }
                if type.isLinear { return "'\(name)' is linear: it has one owner" }
                if name == rawAddressType { return "a '\(rawAddressType)' reaches memory that may be shared" }
                let unstated =
                    ctx.publicWithoutSendable.contains(base) ? "'\(base)' is public and does not state 'Sendable'" : nil
                guard !visiting.contains(name), let layout = ctx.structLayouts[name] else { return unstated }
                if layout.isLocal { return "'\(name)' is a 'local struct': it borrows storage on a stack" }
                for field in layout.fields {
                    if let why = whyNotSendable(field.type, ctx, visiting: visiting.union([name])) {
                        return "field '\(name).\(field.name)' is not: \(why)"
                    }
                }
                return unstated
            default:
                return nil
        }
    }

    /// The outer bindings a concurrent closure may not use because their type is not `Sendable`, each with the
    /// reason. A span is left to the rule for spans (it may be read, not written), and so is a `local struct`.
    static func outerNonSendableBindings(in ctx: FunctionContext) -> [String: String] {
        guard !ctx.inUnsafeBlock else { return [:] }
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
            unsafeSendable: tables.unsafeSendable,
            publicWithoutSendable: tables.concurrency.publicWithoutSendable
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
                    found += genericPromiseDiagnostics(d, facts: facts)
                // `enum E: Sendable` is read by the parser as a raw type, which `Sendable` is not.
                case .enumDecl(let d)
                where d.rawType == promise || d.conformances.contains(promise)
                    || conformances[d.name]?.contains(promise) == true:
                    checkPromise(d.name, .enumType(d.name))
                    let bounded = Set(d.genericParams.filter { $0.constraint == sendableBound }.map(\.name))
                    let parameters = Set(d.genericParams.map(\.name))
                    for enumCase in d.cases {
                        for field in enumCase.payload {
                            guard case .named(let parameter, _) = field.type, parameters.contains(parameter),
                                !bounded.contains(parameter)
                            else { continue }
                            report(
                                d.name,
                                "'\(d.name)' is declared 'Sendable' but case '\(enumCase.name)' holds '\(parameter)', which may be anything: declare '\(parameter): Sendable'"
                            )
                        }
                    }
                default:
                    break
            }
        }
        return found
    }

    /// A generic type that promises `Sendable`: a field whose type is one of its parameters needs that parameter
    /// bounded (`T: Sendable`), its other fields are judged as they are, and no instantiation may break a bound.
    private static func genericPromiseDiagnostics(_ d: StructDecl, facts: SendableFacts) -> [CheckDiagnostic] {
        var found: [CheckDiagnostic] = []
        func report(_ name: String, _ message: String) {
            found.append(CheckDiagnostic(message: message, functionName: name))
        }
        let parameters = Set(d.genericParams.map(\.name))
        let bounded = Set(d.genericParams.filter { $0.constraint == sendableBound }.map(\.name))
        for field in d.fields {
            if case .named(let parameter, _) = field.type, parameters.contains(parameter),
                !bounded.contains(parameter)
            {
                report(
                    d.name,
                    "'\(d.name)' is declared 'Sendable' but field '\(field.name)' has type '\(parameter)', which may be anything: declare '\(parameter): Sendable'"
                )
            }
            guard case .named(let typeName, _) = field.type, !parameters.contains(typeName) else {
                continue
            }
            let fieldType: AlType? =
                if facts.structLayouts[typeName] != nil {
                    facts.linearTypes.contains(typeName) ? .linear(typeName) : .structType(typeName)
                } else if facts.enumLayouts[typeName] != nil {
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
        // An instantiation with an argument that is not Sendable breaks the bound.
        for instance in facts.structLayouts.keys.sorted() where instance.hasPrefix(d.name + "__") {
            guard let layout = facts.structLayouts[instance] else { continue }
            for field in d.fields {
                guard case .named(let parameter, _) = field.type, bounded.contains(parameter),
                    let actual = layout.field(field.name)?.type,
                    let why = whyNotSendable(actual, facts, visiting: [])
                else { continue }
                report(
                    instance,
                    "'\(instance)' gives '\(d.name)' a type for '\(parameter)' that is not Sendable: \(why)"
                )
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
        ctx.childLoans.candidates = nonSendable.filter { entry in
            scope.env[entry.key].map { scope.isLinear($0) && whyCannotCross($0, ctx: scope) == nil } == true
        }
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
}

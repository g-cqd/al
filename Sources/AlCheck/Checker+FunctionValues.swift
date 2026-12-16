internal import AlParse

/// A function value carries what its closure captured, and its type does not say so. These rules follow the
/// value instead: which closures a function binds and what they captured, and which function parameters end up
/// being called from other tasks.
extension Checker {
    /// The names a piece of code uses from around it: every identifier it reads or assigns that is not one of
    /// its own parameters. A closure bound to a local stands for what it captured in turn.
    static func capturedNames(params: [String] = [], in body: BlockExpr, ctx: FunctionContext) -> Set<String> {
        var names: Set<String> = []
        ExprWalker.visitAll(
            body,
            onStmt: { stmt in
                switch stmt {
                    case .assign(let target, _, _), .memberAssign(let target, _, _, _), .indexAssign(let target, _, _):
                        names.insert(target)
                    default: break
                }
            },
            onExpr: { if case .ident(let name) = $0 { names.insert(name) } }
        )
        names.subtract(params)
        var captured = names.filter { ctx.env[$0] != nil }
        for name in names { captured.formUnion(ctx.closureCaptures[name] ?? []) }
        return captured
    }

    /// What a function value given as `expr` captured, when that can be seen: a closure, a brace block standing
    /// for one, or a local bound to a closure. `nil` for anything else (a named function captures nothing; a
    /// parameter's captures were checked where its closure was written).
    static func capturesOfFunctionValue(_ expr: Expr, ctx: FunctionContext) -> Set<String>? {
        switch expr {
            case .closure(let params, let body): capturedNames(params: params, in: body, ctx: ctx)
            case .block(let body): capturedNames(in: body, ctx: ctx)
            case .ident(let name): ctx.closureCaptures[name]
            // A value chosen among several (`flag ? a : b`, an `if` or a `switch`) may be any of them: it
            // carries what every closure named or written in the expression captured.
            default: capturedNames(in: BlockExpr(statements: [], trailingExpr: expr), ctx: ctx)
        }
    }

    /// Remembers what a closure bound to `name` captured.
    static func recordClosureBinding(_ name: String, type: AlType, value: Expr, ctx: inout FunctionContext) {
        ctx.closureCaptures[name] = nil
        ctx.closureHazards[name] = nil
        guard case .fnType = type.unwrappedSecret else { return }
        // A closure without parameters is written as a brace block.
        guard let captures = capturesOfFunctionValue(value, ctx: ctx) else { return }
        ctx.closureCaptures[name] = captures
        ctx.closureHazards[name] = hazards(of: value, capturing: captures, ctx: ctx)
    }

    /// What makes a function value unfit for other tasks: each capture that is mutable or not `Sendable`, with
    /// the words that say so. It is decided here, from the bindings the value captures now; a closure made
    /// earlier and named in `value` brings what was decided when it was made, since a later binding of the same
    /// name is another value.
    static func hazards(of value: Expr, capturing captures: Set<String>, ctx: FunctionContext) -> [String: String] {
        var found: [String: String] = [:]
        var earlier: Set<String> = []
        ExprWalker.visit(value) { expr in
            guard case .ident(let name) = expr, let known = ctx.closureHazards[name] else { return }
            found.merge(known) { old, _ in old }
            earlier.formUnion(ctx.closureCaptures[name] ?? [])
        }
        // Inside a task, only what comes from outside the task is shared; the task's own locals are its own.
        let inTask = ctx.detachedCode?.inTask == true
        let mutable = inTask ? ctx.concurrentOuterMutable : outerUnsafeMutableBindings(in: ctx)
        let nonSendable = inTask ? ctx.concurrentOuterNonSendable : outerNonSendableBindings(in: ctx)
        // A name an earlier closure captured was judged then, whatever it names now.
        for captured in captures where found[captured] == nil && !earlier.contains(captured) {
            if mutable.contains(captured) {
                found[captured] = "captured mutable '\(captured)'"
            } else if let why = nonSendable[captured] {
                found[captured] = "captured '\(captured)', whose type is not Sendable (\(why))"
            }
        }
        return found
    }

    /// A use of a local closure: inside a task body it brings what it captured with it, and while one of its
    /// captures is lent to a child task it would reach the lent value.
    static func checkClosureUse(_ name: String, ctx: inout FunctionContext) {
        guard let captures = ctx.closureCaptures[name] else { return }
        if let lent = captures.first(where: { ctx.childLoans.lent[$0] != nil }), let loan = ctx.childLoans.lent[lent] {
            ctx.error(
                "'\(name)' captured '\(lent)', which is lent to the child task '\(loan.child)': it cannot be used until 'await \(loan.child)'"
            )
        }
        // Inside the body of a task, the closure runs on that task with everything it captured.
        guard ctx.detachedCode?.inTask == true, let hazards = ctx.closureHazards[name] else { return }
        for captured in hazards.keys.sorted() {
            ctx.error("data race: '\(name)' is used by concurrent tasks and \(hazards[captured] ?? "")")
        }
    }

    /// The arguments of a call to `name` that are function values handed to a parameter the callee runs on
    /// other tasks: what they captured must be shareable.
    static func checkFunctionValueArguments(name: String, args: [CallArg], ctx: inout FunctionContext) {
        let base = name.firstRange(of: "__ov").map { String(name[..<$0.lowerBound]) } ?? name
        let concurrent = sendableParameters(of: name, ctx: ctx)
        guard !concurrent.isEmpty, let declared = ctx.fnSigs[name]?.params.count else { return }
        // A method's signature starts with its receiver.
        let offset = declared == args.count + 1 ? 1 : 0
        for (index, arg) in args.enumerated() where concurrent.contains(index + offset) {
            guard let captures = capturesOfFunctionValue(arg.value, ctx: ctx) else { continue }
            let found = hazards(of: arg.value, capturing: captures, ctx: ctx)
            for captured in found.keys.sorted() {
                ctx.error(
                    "data race: argument \(index + 1) of '\(base)' runs on other tasks and \(found[captured] ?? "")"
                )
            }
        }
    }

    /// What a module's declarations say about concurrency, as written, before any pass renames or copies them.
    struct ConcurrencyDeclarations {
        /// For every function, the positions of the parameters it declares `sendable`.
        var sendableParameters: [String: Set<Int>] = [:]
        /// Public types that do not state `Sendable`: a public type is `Sendable` only if it says so, so that
        /// adding a field can never silently change what its users may do with it.
        var publicWithoutSendable: Set<String> = []

        init() {}

        init(_ module: ModuleFile) {
            sendableParameters = Checker.sendableFunctionParameters(module)
            publicWithoutSendable = Checker.publicTypesWithoutSendable(module)
        }
    }

    /// The public structs, and public enums that carry a payload, which state neither `Sendable` nor
    /// `unsafe Sendable`, in their declaration or in an extension. (An enum without payloads is a number.)
    static func publicTypesWithoutSendable(_ module: ModuleFile) -> Set<String> {
        let assertion = TypeExpr.named(name: unsafeSendableConformance, args: [])
        func states(_ conformances: [TypeExpr]) -> Bool {
            conformances.contains(sendableBound) || conformances.contains(assertion)
        }
        var silent: Set<String> = []
        var statedElsewhere: Set<String> = []
        for decl in module.declarations {
            switch decl {
                case .structDecl(let d) where d.isPublic && !states(d.conformances):
                    silent.insert(d.name)
                case .enumDecl(let d)
                where d.isPublic && d.rawType != sendableBound && d.cases.contains(where: { !$0.payload.isEmpty }):
                    silent.insert(d.name)
                case .extendDecl(let d) where states(d.conformances):
                    statedElsewhere.insert(d.targetTypeName)
                default:
                    break
            }
        }
        return silent.subtracting(statedElsewhere)
    }

    /// For every function, the positions of the parameters it declares `sendable`: the ones it may run on other
    /// tasks. Taken from the declarations as written, by the name of the function without what later passes add
    /// to it (overloads and specializations share their marks, which errs on the strict side).
    static func sendableFunctionParameters(_ module: ModuleFile) -> [String: Set<Int>] {
        var marked: [String: Set<Int>] = [:]
        func record(_ function: FunctionDecl, owner: String?) {
            let positions = Set(function.params.indices.filter { function.params[$0].isSendable })
            guard !positions.isEmpty else { return }
            marked[owner.map { "\($0).\(function.name)" } ?? function.name, default: []].formUnion(positions)
        }
        for decl in module.declarations {
            switch decl {
                case .function(let d): record(d, owner: nil)
                case .structDecl(let d): d.methods.forEach { record($0, owner: d.name) }
                case .enumDecl(let d): d.methods.forEach { record($0, owner: d.name) }
                case .actorDecl(let d): d.methods.forEach { record($0, owner: d.name) }
                case .extendDecl(let d): d.methods.forEach { record($0, owner: d.targetTypeName) }
                default: break
            }
        }
        return marked
    }

    /// `Box__u64.map__ov2_a_b` as written: `Box.map`.
    static func declaredFunctionName(_ name: String) -> String {
        name.split(separator: ".", omittingEmptySubsequences: false)
            .map { part in part.firstRange(of: "__").map { String(part[..<$0.lowerBound]) } ?? String(part) }
            .joined(separator: ".")
    }

    /// The `sendable` parameters of the function called `name`.
    static func sendableParameters(of name: String, ctx: FunctionContext) -> Set<Int> {
        ctx.declared.sendableParameters[name] ?? ctx.declared.sendableParameters[declaredFunctionName(name)] ?? []
    }

    /// A function-typed parameter that is not `sendable` may be called, and handed on to another plain
    /// parameter. What it captured is unknown here, so it cannot reach another task: it is given the standing
    /// of a closure with a capture that tasks cannot share.
    static func markPlainFunctionParameters(_ function: FunctionDecl, ctx: inout FunctionContext) {
        let sendable = sendableParameters(of: ctx.fnName, ctx: ctx)
        for (index, param) in function.params.enumerated() where !sendable.contains(index) {
            guard case .fnType? = ctx.env[param.name]?.unwrappedSecret else { continue }
            ctx.closureCaptures[param.name] = []
            ctx.closureHazards[param.name] = [
                param.name:
                    "the parameter '\(param.name)' is not declared 'sendable', so what it captured is unknown"
            ]
        }
    }
}

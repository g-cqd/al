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
        guard let concurrent = ctx.concurrentParameters[name] ?? ctx.concurrentParameters[base],
            let declared = ctx.fnSigs[name]?.params.count
        else { return }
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

    /// For every function, the positions of the function-typed parameters it runs on other tasks: used in the
    /// body of a `TaskGroup` task or of an `async let`, or handed on to a parameter of another function that is.
    static func concurrentFunctionParameters(
        _ functions: [(qualified: String, enclosing: String?, fn: FunctionDecl)]
    ) -> [String: Set<Int>] {
        var marked: [String: Set<Int>] = [:]
        var bySuffix: [String: [String]] = [:]
        for item in functions {
            bySuffix[item.fn.name, default: []].append(item.qualified)
        }
        let candidates = functions.filter { item in
            item.fn.params.contains { if case .fnType = $0.type { true } else { false } }
        }
        func names(in expr: Expr) -> Set<String> {
            var found: Set<String> = []
            ExprWalker.visit(expr) { if case .ident(let name) = $0 { found.insert(name) } }
            return found
        }
        func callees(_ callee: Expr, from enclosing: String?) -> [String] {
            switch callee {
                case .ident(let name):
                    return [name] + (enclosing.map { ["\($0).\(name)"] } ?? [])
                case .member(.ident(let type), let method) where marked["\(type).\(method)"] != nil:
                    return ["\(type).\(method)"]
                case .member(_, let method):
                    // The receiver's type is not known here: every method of that name counts.
                    return bySuffix[method] ?? []
                default:
                    return []
            }
        }
        var changed = true
        while changed {
            changed = false
            for item in candidates {
                var positions: [String: Int] = [:]
                for (index, param) in item.fn.params.enumerated() {
                    if case .fnType = param.type { positions[param.name] = index }
                }
                var found = marked[item.qualified] ?? []
                func mark(_ used: Set<String>) {
                    for name in used { if let index = positions[name] { found.insert(index) } }
                }
                ExprWalker.visitAll(
                    item.fn.body,
                    onStmt: { if case .asyncLetBind(_, _, let value) = $0 { mark(names(in: value)) } },
                    onExpr: { expr in
                        guard case .call(let callee, _, let args) = expr else { return }
                        if isTaskGroupRunCallee(callee) {
                            for arg in args { mark(names(in: arg.value)) }
                            return
                        }
                        for target in callees(callee, from: item.enclosing) {
                            guard let concurrent = marked[target] else { continue }
                            for (index, arg) in args.enumerated()
                            where concurrent.contains(index) || concurrent.contains(index + 1) {
                                mark(names(in: arg.value))
                            }
                        }
                    }
                )
                if found != marked[item.qualified] ?? [] {
                    marked[item.qualified] = found
                    changed = true
                }
            }
        }
        return marked
    }
}

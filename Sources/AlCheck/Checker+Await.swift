internal import AlParse

extension Checker {
    /// A `Str` parameter or call result is a pointer to NUL-terminated bytes with no stored length; code generators
    /// have no lowering for its `s.len`, `s[i]` or `for c in s`, which used to compile to the constant 0.
    static let unsupportedStrAccess =
        "this 'Str' has no known length (only literals and locals bound to them do): "
        + "use 'UnsafeRawBuffer.str_byte(s, at: i)', a 'String', or a 'Span<u8>' literal"

    /// A `Str` whose length the code generator cannot know: a literal, or a local bound to one, carries its byte
    /// length; a parameter or call result is only a pointer.
    static func isUnsizedStr(_ expr: Expr, _ ty: AlType, ctx: FunctionContext) -> Bool {
        guard ty.unwrappedSecret == .structType("Str") else { return false }
        return evalConstSpanLen(expr, ctx: ctx) == nil
    }

    static func checkAwait(_ inner: Expr, ctx: inout FunctionContext) -> AlType {
        if case .ident(let child) = inner { endChildLoans(awaiting: child, ctx: &ctx) }
        // A task body may wait whatever function it is written in; any other closure is called by a function
        // that does not expect to be suspended. A test is the root of its own program.
        switch ctx.detachedCode?.kind {
            case .taskBody?, .asyncLet?: break
            case .closure?:
                ctx.error(
                    "'await' cannot be used in a closure: only the closure given to 'TaskGroup.run' is a task of its own"
                )
            case nil:
                if !ctx.isAsync, ctx.fnName != testFunctionName {
                    ctx.error("'await' can only be used inside an 'async' function")
                }
        }
        for held in ctx.unconsumedLinear.sorted() {
            if let ty = ctx.env[held], case .linear(let name) = ty,
                name == "Lock" || name == "ReadLock" || name == "WriteLock" || name == "Permit"
            {
                ctx.error("cannot hold linear synchronization handle '\(held)' (\(name)) across an 'await' suspension")
            }
        }
        let prev = ctx.inAwait
        ctx.inAwait = true
        let ty = checkExpr(inner, ctx: &ctx)
        ctx.inAwait = prev
        return ty
    }

    /// `let` bindings and parameters not passed `mut` cannot be reassigned or written through.
    static func checkMutable(_ target: String, what: String, ctx: inout FunctionContext) {
        guard ctx.immutableBindings.contains(target) else { return }
        ctx.error("cannot \(what) '\(target)': it is a 'let' binding or a parameter not declared 'mut'")
    }

    /// Rejects writes/mutable borrows through either an immutable binding OR a `var` alias whose
    /// backing `Span` memory originated from an immutable parameter / `let` binding / string literal.
    static func checkWritableBacking(_ target: String, what: String, ctx: inout FunctionContext) {
        if ctx.immutableBindings.contains(target) {
            ctx.error("cannot \(what) '\(target)': it is a 'let' binding or a parameter not declared 'mut'")
        } else if ctx.readOnlySpans.contains(target) {
            ctx.error("cannot \(what) '\(target)': its backing span is immutable (not declared 'mut')")
        }
    }

    /// Returns `true` if `expr` may alias read-only `Span` backing memory (immutable param, `let`
    /// span, slice/branch/identity-call of a read-only span, or `.utf8`/string literal).
    static func exprHasReadOnlySpanBacking(_ expr: Expr, ctx: FunctionContext) -> Bool {
        switch expr {
            case .ident(let n):
                return ctx.immutableBindings.contains(n) || ctx.readOnlySpans.contains(n)
            case .slice(let base, _, _, _):
                return exprHasReadOnlySpanBacking(base, ctx: ctx)
            case .mutExpr(let i), .moveExpr(let i), .cast(let i, _), .tryExpr(let i), .awaitExpr(let i):
                return exprHasReadOnlySpanBacking(i, ctx: ctx)
            case .ifExpr(_, let thenB, let elseB):
                let tRO = thenB.trailingExpr.map { exprHasReadOnlySpanBacking($0, ctx: ctx) } ?? false
                let eRO = elseB?.trailingExpr.map { exprHasReadOnlySpanBacking($0, ctx: ctx) } ?? false
                return tRO || eRO
            case .switchExpr(_, let arms):
                return arms.contains { $0.body.trailingExpr.map { exprHasReadOnlySpanBacking($0, ctx: ctx) } ?? false }
            case .block(let b):
                return b.trailingExpr.map { exprHasReadOnlySpanBacking($0, ctx: ctx) } ?? false
            case .stringLit, .member(_, "utf8"):
                return true
            case .member(let base, _):
                return exprHasReadOnlySpanBacking(base, ctx: ctx)
            case .call(.member(.ident(let base), _), _, _)
            where base == "StackBuf" || base == "HeapBuf" || base == "UnsafeRawBuffer":
                return false
            case .call(.genericType("Span", _), _, _), .call(.ident("Span"), _, _):
                return false
            case .call(_, _, let args):
                return args.contains { exprHasReadOnlySpanBacking($0.value, ctx: ctx) }
            default:
                return false
        }
    }

    /// Propagates read-only `Span` backing taint on `let`/`var` bindings and reassignments
    /// (for both direct `Span<T>` bindings and structs wrapping `Span<T>` fields).
    static func updateReadOnlySpanBacking(
        name: String,
        type: AlType,
        from val: Expr,
        isReassign: Bool,
        ctx: inout FunctionContext
    ) {
        let rootName = name.split(separator: ".").first.map(String.init) ?? name
        let rootType = ctx.env[rootName] ?? type
        guard typeMayHoldSpan(rootType, layouts: ctx.structLayouts) else {
            if !isReassign { ctx.readOnlySpans.remove(rootName) }
            return
        }
        if exprHasReadOnlySpanBacking(val, ctx: ctx) {
            if isReassign && ctx.mutParamNames.contains(rootName) {
                ctx.error(
                    "cannot store immutable span into caller-owned 'mut' parameter '\(rootName)'"
                )
            }
            ctx.readOnlySpans.insert(rootName)
        } else if !isReassign {
            ctx.readOnlySpans.remove(rootName)
        }
    }

    /// Monotonic fixpoint pre-pass over a loop body: pre-populates `ctx.readOnlySpans` with any
    /// outer binding (or struct root) that can receive a read-only `Span` along a loop back-edge
    /// (including multi-hop chains `a = b; b = out`, field writes `b.s = out`, and local bridges).
    static func propagateLoopBackedgeReadOnlySpans(in body: BlockExpr, ctx: inout FunctionContext) {
        var edges: [(lhs: String, rhs: Expr, isLocal: Bool)] = []
        collectLoopSpanEdges(in: body, into: &edges)
        guard !edges.isEmpty else { return }
        var localTainted: Set<String> = []
        var changed = true
        while changed {
            changed = false
            for edge in edges {
                let lhsTainted = edge.isLocal ? localTainted.contains(edge.lhs) : ctx.readOnlySpans.contains(edge.lhs)
                guard !lhsTainted else { continue }
                var probeCtx = ctx
                probeCtx.readOnlySpans.formUnion(localTainted)
                if exprHasReadOnlySpanBacking(edge.rhs, ctx: probeCtx) {
                    if edge.isLocal {
                        localTainted.insert(edge.lhs)
                    } else if let ty = ctx.env[edge.lhs], typeMayHoldSpan(ty, layouts: ctx.structLayouts) {
                        ctx.readOnlySpans.insert(edge.lhs)
                    } else {
                        continue
                    }
                    changed = true
                }
            }
        }
    }

    private static func collectLoopSpanEdges(
        in block: BlockExpr,
        into edges: inout [(lhs: String, rhs: Expr, isLocal: Bool)]
    ) {
        for stmt in block.statements {
            switch stmt {
                case .assign(let target, _, let val):
                    let root = target.split(separator: ".").first.map(String.init) ?? target
                    edges.append((root, val, false))
                case .memberAssign(let target, _, _, let val):
                    let root = target.split(separator: ".").first.map(String.init) ?? target
                    edges.append((root, val, false))
                case .letBind(let name, _, let val), .varBind(let name, _, let val),
                    .asyncLetBind(let name, _, let val):
                    edges.append((name, val, true))
                case .forRange(let l):
                    collectLoopSpanEdges(in: l.body, into: &edges)
                case .forIn(let l):
                    collectLoopSpanEdges(in: l.body, into: &edges)
                case .forCond(let l):
                    collectLoopSpanEdges(in: l.body, into: &edges)
                case .deferStmt(_, _, let b):
                    collectLoopSpanEdges(in: b, into: &edges)
                case .expr(let e):
                    collectLoopSpanEdges(inExpr: e, into: &edges)
                default:
                    break
            }
        }
        if let tail = block.trailingExpr { collectLoopSpanEdges(inExpr: tail, into: &edges) }
    }

    private static func collectLoopSpanEdges(
        inExpr expr: Expr,
        into edges: inout [(lhs: String, rhs: Expr, isLocal: Bool)]
    ) {
        switch expr {
            case .ifExpr(_, let thenB, let elseB):
                collectLoopSpanEdges(in: thenB, into: &edges)
                if let elseB { collectLoopSpanEdges(in: elseB, into: &edges) }
            case .switchExpr(_, let arms):
                for arm in arms { collectLoopSpanEdges(in: arm.body, into: &edges) }
            case .block(let b):
                collectLoopSpanEdges(in: b, into: &edges)
            case .doCatch(let body, _, let catchBody):
                collectLoopSpanEdges(in: body, into: &edges)
                collectLoopSpanEdges(in: catchBody, into: &edges)
            default:
                break
        }
    }

    private static func typeMayHoldSpan(
        _ type: AlType,
        layouts: [String: StructLayout],
        visited: Set<String> = []
    ) -> Bool {
        switch type.unwrappedSecret {
            case .span: return true
            case .structType(let name), .linear(let name):
                guard !visited.contains(name), let layout = layouts[name] else { return false }
                var next = visited
                next.insert(name)
                return layout.fields.contains { typeMayHoldSpan($0.type, layouts: layouts, visited: next) }
            default: return false
        }
    }
}

extension Checker.ModuleMetadata {
    mutating func registerEnumLayout(_ decl: EnumDecl) {
        if decl.cases.count > 256 {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "enum '\(decl.name)' has \(decl.cases.count) cases, exceeding the 256-case u8 tag limit",
                    functionName: decl.name
                )
            )
        }
        var nextTag: Int64 = 0
        var seenTags: [Int64: String] = [:]
        let resolved = decl.cases.map { c -> EnumCaseLayout in
            let tag = Checker.explicitEnumTag(c.rawValue) ?? nextTag
            if tag < 0 || tag > 255 {
                diagnostics.append(
                    CheckDiagnostic(
                        message: "enum case '\(decl.name).\(c.name)' has tag \(tag) outside valid u8 range 0...255",
                        functionName: decl.name
                    )
                )
            } else if let prior = seenTags[tag] {
                diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "duplicate enum tag \(tag) on '\(decl.name).\(c.name)' (already used by '\(decl.name).\(prior)')",
                        functionName: decl.name
                    )
                )
            } else {
                seenTags[tag] = c.name
            }
            nextTag = tag &+ 1  // an out-of-range tag is already an error; never trap here
            let payloadTy = c.payload.first.map {
                Checker.resolveType(
                    $0.type,
                    linearTypes: linearTypes,
                    enumNames: enumNames,
                    fn: decl.name,
                    into: &diagnostics
                )
            }
            if let payloadTy {
                diagnostics += Checker.linearFieldOfCopyableType(
                    decl.name,
                    c.name,
                    payloadTy,
                    linearTypes: linearTypes,
                    kind: "enum"
                )
            }
            return EnumCaseLayout(name: c.name, tag: tag, payloadType: payloadTy)
        }
        enumLayouts[decl.name] = EnumLayout(name: decl.name, cases: resolved)
    }
}

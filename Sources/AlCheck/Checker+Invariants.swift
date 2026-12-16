internal import AlParse

/// Static checking of `invariant { ... }` representation blocks on `struct` and `actor` types (AX-2, RT-AX-2P2).
///
/// Enforces:
/// - **Type & Purity:** Every predicate in `invariant { ... }` must type-check as `bool` with `self: Self`,
///   be side-effect-free (zero `await`, `try`, `unsafe`, `mut`, `move`, closures, or statements), and only
///   call pure functions (`spec { effects no_alloc, no_recursion }`, non-`unsafe`, non-`async`, non-`throws`).
/// - **R3 Encapsulation:** Fields referenced in `invariant { ... }` cannot be `pub var`, cannot be
///   assigned externally (`x.field = ...` outside the owning type), and cannot escape via `mut` at ANY
///   nesting depth (`mut self.field`, `mut self.inner.field`, etc.).
/// - **§4.1b #1 FFI/Raw Load Boundary:** `UnsafeRawBuffer.load<T>` is forbidden on invariant-bearing
///   types in `safe`/`proven` modules.
/// - **§4.1b #3 `init` Discipline:** `init` (including inside `extend S`) cannot invoke `self.method(...)`
///   anywhere in its body (including `switch`, `do/catch`, `if`, loops, `defer`).
extension Checker {
    static func collectTypeInvariants(
        module: ModuleFile,
        specialized: [StructDecl]
    ) -> (invariants: [String: [Expr]], constrainedFields: [String: Set<String>]) {
        var invs: [String: [Expr]] = [:]
        var fields: [String: Set<String>] = [:]
        func record(_ name: String, _ preds: [Expr]) {
            guard !preds.isEmpty else { return }
            invs[name, default: []].append(contentsOf: preds)
            var refs = fields[name] ?? []
            for p in preds { collectSelfReferencedFields(p, into: &refs) }
            fields[name] = refs
        }
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s) where !requiresSpecialization(s):
                    record(s.name, s.invariants)
                case .actorDecl(let a):
                    record(a.name, a.invariants)
                default:
                    break
            }
        }
        for s in specialized { record(s.name, s.invariants) }
        return (invs, fields)
    }

    static func collectSelfReferencedFields(_ expr: Expr, into out: inout Set<String>) {
        switch expr {
            case .member(.ident("self"), let field):
                out.insert(field)
            case .member(let base, _):
                collectSelfReferencedFields(base, into: &out)
            case .binary(_, let lhs, let rhs):
                collectSelfReferencedFields(lhs, into: &out)
                collectSelfReferencedFields(rhs, into: &out)
            case .unary(_, let inner), .cast(let inner, _), .tryExpr(let inner), .tryPropagate(let inner),
                .awaitExpr(let inner), .moveExpr(let inner), .mutExpr(let inner):
                collectSelfReferencedFields(inner, into: &out)
            case .ifExpr(let c, let t, let e):
                collectSelfReferencedFields(c, into: &out)
                if let tv = t.trailingExpr { collectSelfReferencedFields(tv, into: &out) }
                if let ev = e?.trailingExpr { collectSelfReferencedFields(ev, into: &out) }
            case .switchExpr(let subj, let arms):
                collectSelfReferencedFields(subj, into: &out)
                for arm in arms {
                    if let tv = arm.body.trailingExpr { collectSelfReferencedFields(tv, into: &out) }
                }
            case .call(let callee, _, let args):
                collectSelfReferencedFields(callee, into: &out)
                for a in args { collectSelfReferencedFields(a.value, into: &out) }
            case .index(let b, let i):
                collectSelfReferencedFields(b, into: &out)
                collectSelfReferencedFields(i, into: &out)
            default:
                break
        }
    }

    private struct InvariantCheckTarget {
        let typeName: String
        let fields: [FieldDecl]
        let methods: [FunctionDecl]
        let invariants: [Expr]
    }

    /// Collects qualified & unqualified names of functions explicitly proven pure (`no_alloc`, `no_recursion`,
    /// non-`unsafe`, non-`async`, non-`throws`, non-`extern`).
    static func collectPureInvariantCallees(module: ModuleFile, specialized: [StructDecl]) -> Set<String> {
        var pure: Set<String> = []
        func isPure(_ fn: FunctionDecl) -> Bool {
            guard fn.nativeABI == nil, !fn.isAsync, fn.thrownType == nil, let effects = fn.spec?.effects else {
                return false
            }
            return effects.contains(.noAlloc) && effects.contains(.noRecursion) && !effects.contains(.unsafe)
        }
        func scanMethods(_ owner: String, _ methods: [FunctionDecl]) {
            for m in methods where isPure(m) { pure.insert("\(owner).\(m.name)") }
        }
        for decl in module.declarations {
            switch decl {
                case .function(let fn) where isPure(fn): pure.insert(fn.name)
                case .structDecl(let s): scanMethods(s.name, s.methods)
                case .actorDecl(let a): scanMethods(a.name, a.methods)
                case .enumDecl(let e): scanMethods(e.name, e.methods)
                case .extendDecl(let ext): scanMethods(ext.targetTypeName, ext.methods)
                default: break
            }
        }
        for s in specialized { scanMethods(s.name, s.methods) }
        return pure
    }

    static func isInitializerName(_ name: String) -> Bool {
        name == "init" || name.hasPrefix("init__ov")
    }

    static func checkTypeInvariants(
        module: ModuleFile,
        specialized: [StructDecl],
        tables: ModuleTables,
        into diagnostics: inout [CheckDiagnostic]
    ) {
        let pureCallees = collectPureInvariantCallees(module: module, specialized: specialized)
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s) where !requiresSpecialization(s) && !s.invariants.isEmpty:
                    checkOneTypeInvariants(
                        InvariantCheckTarget(
                            typeName: s.name,
                            fields: s.fields,
                            methods: s.methods,
                            invariants: s.invariants
                        ),
                        policy: module.policy,
                        tables: tables,
                        pureCallees: pureCallees,
                        into: &diagnostics
                    )
                case .actorDecl(let a) where !a.invariants.isEmpty:
                    checkOneTypeInvariants(
                        InvariantCheckTarget(
                            typeName: a.name,
                            fields: a.fields,
                            methods: a.methods,
                            invariants: a.invariants
                        ),
                        policy: module.policy,
                        tables: tables,
                        pureCallees: pureCallees,
                        into: &diagnostics
                    )
                case .extendDecl(let ext) where !(tables.structInvariants[ext.targetTypeName]?.isEmpty ?? true):
                    // RT-AX-2P2 HIGH-1: enforce §4.1b #3 on `extend S { init(...) }` (including overloaded inits)!
                    for m in ext.methods where isInitializerName(m.name) {
                        checkInitNoSelfMethodCalls(m.body, typeName: ext.targetTypeName, into: &diagnostics)
                    }
                default:
                    break
            }
        }
        for s in specialized where !s.invariants.isEmpty {
            checkOneTypeInvariants(
                InvariantCheckTarget(
                    typeName: s.name,
                    fields: s.fields,
                    methods: s.methods,
                    invariants: s.invariants
                ),
                policy: module.policy,
                tables: tables,
                pureCallees: pureCallees,
                into: &diagnostics
            )
        }
    }

    private static func checkOneTypeInvariants(
        _ target: InvariantCheckTarget,
        policy: SafetyPolicy,
        tables: ModuleTables,
        pureCallees: Set<String>,
        into diagnostics: inout [CheckDiagnostic]
    ) {
        let typeName = target.typeName
        let constrained = tables.invariantFields[typeName] ?? []
        for f in target.fields where f.isPublic && f.isMutable && constrained.contains(f.name) {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "field '\(f.name)' of '\(typeName)' is constrained by an 'invariant' block and cannot be 'pub var'; make it 'let' or 'private var'",
                    functionName: typeName
                )
            )
        }

        let selfType: AlType = tables.linearTypes.contains(typeName) ? .linear(typeName) : .structType(typeName)
        let synthFn = FunctionDecl(
            visibility: .private,
            target: nil,
            name: "\(typeName).invariant",
            genericParams: [],
            params: [],
            returnType: .named(name: "bool", args: []),
            spec: nil,
            body: BlockExpr(statements: [], trailingExpr: nil)
        )
        var ctx = makeContext(
            fn: synthFn,
            qualifiedName: "\(typeName).invariant",
            enclosingType: typeName,
            policy: policy,
            tables: tables
        )
        ctx.env["self"] = selfType
        ctx.immutableBindings.insert("self")
        ctx.inGhostContext = true

        for pred in target.invariants {
            checkInvariantPurity(pred, typeName: typeName, pureCallees: pureCallees, into: &ctx.diagnostics)
            let ty: AlType = checkExpr(pred, ctx: &ctx).unwrappedSecret
            if ty != .bool {
                ctx.error("invariant predicate on '\(typeName)' must have type 'bool', got '\(ty)'")
            }
        }
        diagnostics.append(contentsOf: ctx.diagnostics)

        for m in target.methods where isInitializerName(m.name) {
            checkInitNoSelfMethodCalls(m.body, typeName: typeName, into: &diagnostics)
        }
    }

    private static func checkInvariantPurity(
        _ expr: Expr,
        typeName: String,
        pureCallees: Set<String>,
        into diagnostics: inout [CheckDiagnostic]
    ) {
        func fail(_ what: String) {
            diagnostics.append(
                CheckDiagnostic(
                    message: "'invariant' predicate on '\(typeName)' must be pure (cannot contain \(what))",
                    functionName: "\(typeName).invariant"
                )
            )
        }
        switch expr {
            case .awaitExpr: fail("'await'")
            case .tryExpr, .tryPropagate, .doCatch: fail("'try'")
            case .mutExpr: fail("'mut'")
            case .moveExpr: fail("'move'")
            case .closure: fail("closures")
            case .block(let b):
                if b.isUnsafe { fail("'unsafe'") }
                if !b.statements.isEmpty { fail("statements") }
                if let t = b.trailingExpr {
                    checkInvariantPurity(t, typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
                }
            case .binary(_, let l, let r):
                checkInvariantPurity(l, typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
                checkInvariantPurity(r, typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
            case .unary(_, let inner), .cast(let inner, _), .member(let inner, _):
                checkInvariantPurity(inner, typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
            case .ifExpr(let c, let t, let e):
                checkInvariantPurity(c, typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
                checkInvariantPurity(.block(t), typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
                if let e {
                    checkInvariantPurity(.block(e), typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
                }
            case .switchExpr(let subj, let arms):
                checkInvariantPurity(subj, typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
                for arm in arms {
                    checkInvariantPurity(
                        .block(arm.body),
                        typeName: typeName,
                        pureCallees: pureCallees,
                        into: &diagnostics
                    )
                }
            case .call(let callee, _, let args):
                // RT-AX-2P2 HIGH-2: reject calls to impure/unannotated functions inside `invariant { ... }`!
                let calleeKey: String? =
                    switch callee {
                        case .ident(let n): n
                        case .member(.ident("self"), let m): "\(typeName).\(m)"
                        case .member(.ident(let t), let m): "\(t).\(m)"
                        default: nil
                    }
                if let calleeKey, !pureCallees.contains(calleeKey) {
                    fail("call to impure function '\(calleeKey)' (requires 'spec { effects no_alloc, no_recursion }')")
                } else if calleeKey == nil {
                    fail("dynamic call")
                }
                checkInvariantPurity(callee, typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
                for a in args {
                    checkInvariantPurity(a.value, typeName: typeName, pureCallees: pureCallees, into: &diagnostics)
                }
            default:
                break
        }
    }

    private static func checkInitNoSelfMethodCalls(
        _ block: BlockExpr,
        typeName: String,
        into diagnostics: inout [CheckDiagnostic]
    ) {
        func scanExpr(_ e: Expr) {
            switch e {
                case .call(.member(.ident("self"), let method), _, let args):
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "cannot call 'self.\(method)(...)' inside '\(typeName).init' before the type invariant is established",
                            functionName: "\(typeName).init"
                        )
                    )
                    for a in args { scanExpr(a.value) }
                case .call(let c, _, let args):
                    scanExpr(c)
                    for a in args { scanExpr(a.value) }
                case .binary(_, let l, let r):
                    scanExpr(l)
                    scanExpr(r)
                case .unary(_, let i), .cast(let i, _), .tryExpr(let i), .tryPropagate(let i), .awaitExpr(let i),
                    .moveExpr(let i), .mutExpr(let i), .member(let i, _), .spread(let i):
                    scanExpr(i)
                case .index(let b, let i):
                    scanExpr(b)
                    scanExpr(i)
                case .arrayLit(let elems):
                    for el in elems { scanExpr(el) }
                case .ifExpr(let c, let t, let el):
                    scanExpr(c)
                    checkInitNoSelfMethodCalls(t, typeName: typeName, into: &diagnostics)
                    if let el { checkInitNoSelfMethodCalls(el, typeName: typeName, into: &diagnostics) }
                case .switchExpr(let subj, let arms):
                    scanExpr(subj)
                    for arm in arms { checkInitNoSelfMethodCalls(arm.body, typeName: typeName, into: &diagnostics) }
                case .doCatch(let body, _, let catchBody):
                    checkInitNoSelfMethodCalls(body, typeName: typeName, into: &diagnostics)
                    checkInitNoSelfMethodCalls(catchBody, typeName: typeName, into: &diagnostics)
                case .block(let b):
                    checkInitNoSelfMethodCalls(b, typeName: typeName, into: &diagnostics)
                case .closure(_, let b):
                    checkInitNoSelfMethodCalls(b, typeName: typeName, into: &diagnostics)
                default:
                    break
            }
        }
        for stmt in block.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                    .ghostBind(_, _, let v), .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v):
                    scanExpr(v)
                case .indexAssign(_, let idx, let v):
                    scanExpr(idx)
                    scanExpr(v)
                case .returnStmt(let v):
                    if let v { scanExpr(v) }
                case .throwStmt(let v):
                    scanExpr(v)
                case .deferStmt(_, _, let b):
                    checkInitNoSelfMethodCalls(b, typeName: typeName, into: &diagnostics)
                case .forRange(let fr):
                    scanExpr(fr.start)
                    scanExpr(fr.end)
                    checkInitNoSelfMethodCalls(fr.body, typeName: typeName, into: &diagnostics)
                case .forCond(let fc):
                    scanExpr(fc.cond)
                    checkInitNoSelfMethodCalls(fc.body, typeName: typeName, into: &diagnostics)
                case .forIn(let fi):
                    scanExpr(fi.collection)
                    checkInitNoSelfMethodCalls(fi.body, typeName: typeName, into: &diagnostics)
                default:
                    break
            }
        }
        if let tail = block.trailingExpr { scanExpr(tail) }
    }

    static func checkInvariantFieldMutation(typeName: String, field: String, ctx: inout FunctionContext) {
        guard let constrained = ctx.invariantFields[typeName], constrained.contains(field) else { return }
        if ctx.enclosingType != typeName {
            ctx.error(
                "cannot mutate invariant-constrained field '\(typeName).\(field)' outside '\(typeName)'"
            )
        }
    }

    static func checkNestedInvariantMutation(target: String, field: String, ctx: inout FunctionContext) {
        let segs = field.split(separator: ".").map(String.init)
        guard var curTy = ctx.env[target] else { return }
        for seg in segs {
            guard let tn = structTypeName(curTy), let layout = ctx.structLayouts[tn], let fInfo = layout.field(seg)
            else { break }
            checkInvariantFieldMutation(typeName: tn, field: seg, ctx: &ctx)
            curTy = fInfo.type
        }
    }

    static func checkMutExpr(_ inner: Expr, ctx: inout FunctionContext) -> AlType {
        checkInvariantMutBorrowEscape(inner, ctx: &ctx)
        return checkExpr(inner, ctx: &ctx)
    }

    /// RT-AX-2P2 HIGH-3: walks the FULL `.member` chain (`mut self.inner.x`) and rejects if ANY
    /// ancestor field along the chain is constrained by its owning type's `invariant { ... }`!
    static func checkInvariantMutBorrowEscape(_ inner: Expr, ctx: inout FunctionContext) {
        var cur = inner
        while case .member(let base, let field) = cur {
            let baseTy = checkExpr(base, ctx: &ctx)
            if let typeName = structTypeName(baseTy),
                let constrained = ctx.invariantFields[typeName],
                constrained.contains(field)
            {
                ctx.error(
                    "cannot pass invariant-constrained field '\(typeName).\(field)' by 'mut' (would bypass '\(typeName)' invariant checking)"
                )
                return
            }
            cur = base
        }
    }

    static func buildModuleTables(
        from meta: ModuleMetadata,
        invariants: [String: [Expr]] = [:],
        invariantFields: [String: Set<String>] = [:]
    ) -> ModuleTables {
        ModuleTables(
            linearTypes: meta.linearTypes,
            actorTypes: meta.actorTypes,
            consumingMethods: meta.consumingMethods,
            ctFunctions: meta.ctFunctions,
            enumNames: meta.enumNames,
            fnSigs: meta.fnSigs,
            fnIsolation: meta.fnIsolation,
            structLayouts: meta.structLayouts,
            enumLayouts: meta.enumLayouts,
            unsafeSendable: typesAssertedSendable(meta.typeConformances),
            sendableParameters: meta.sendableParameters,
            structInvariants: invariants,
            invariantFields: invariantFields
        )
    }
}

/// Rewrites every expression of a module bottom-up through one transform: function, method and test bodies, spec
/// clauses, parameter and field defaults, enum raw values and loop clauses. Children are rewritten before their
/// parent, so a transform sees already-rewritten subexpressions.
public struct ExprRewriter {
    public let transform: (Expr) -> Expr
    /// Replaces the default handling of nested blocks (`if`, `switch`, closures, `do`/`catch`, loops, `defer`), for
    /// rewrites that track bindings in scope.
    public let blockOverride: ((BlockExpr) -> BlockExpr)?

    public init(_ transform: @escaping (Expr) -> Expr) {
        self.transform = transform
        self.blockOverride = nil
    }

    public init(blocks: @escaping (BlockExpr) -> BlockExpr, _ transform: @escaping (Expr) -> Expr) {
        self.transform = transform
        self.blockOverride = blocks
    }

    public func module(_ m: ModuleFile, isTrustedStdlib: Bool = false) -> ModuleFile {
        ModuleFile(
            policy: m.policy,
            isSeam: m.isSeam,
            name: m.name,
            imports: m.imports,
            declarations: m.declarations.map(decl),
            syntax: m.syntax,
            localDeclStartIndex: m.localDeclStartIndex,
            isTrustedStdlib: isTrustedStdlib
        )
    }

    public func decl(_ d: Decl) -> Decl {
        switch d {
            case .function(let f): return .function(function(f))
            case .structDecl(let s): return .structDecl(structDecl(s))
            case .enumDecl(let e): return .enumDecl(enumDecl(e))
            case .actorDecl(let a): return .actorDecl(actorDecl(a))
            case .extendDecl(let x): return .extendDecl(extendDecl(x))
            case .comptimeBlock(let b): return .comptimeBlock(block(b))
            case .testDecl(let t): return .testDecl(test(t))
            case .suiteDecl(let s):
                return .suiteDecl(SuiteDecl(name: s.name, isSerialized: s.isSerialized, tests: s.tests.map(test)))
            case .protocolDecl(let p):
                return .protocolDecl(
                    ProtocolDecl(
                        isPublic: p.isPublic,
                        name: p.name,
                        genericParams: p.genericParams,
                        inheritedProtocols: p.inheritedProtocols,
                        associatedTypes: p.associatedTypes,
                        requirements: p.requirements.map(function),
                        axioms: p.axioms.map { ax in
                            ProtocolAxiomDecl(
                                name: ax.name,
                                params: ax.params,
                                precondition: ax.precondition.map(expr),
                                predicates: ax.predicates.map(expr)
                            )
                        }
                    )
                )
            case .typeAlias(let t):
                return .typeAlias(
                    TypeAliasDecl(
                        visibility: t.visibility,
                        name: t.name,
                        underlying: t.underlying,
                        wherePredicate: t.wherePredicate.map(expr)
                    )
                )
            case .sessionDecl: return d
            case .macroDecl(let m):
                return .macroDecl(
                    MacroDecl(
                        visibility: m.visibility,
                        name: m.name,
                        params: m.params,
                        body: expr(m.body),
                        proceduralFunction: m.proceduralFunction.map(function)
                    )
                )
        }
    }

    public func function(_ f: FunctionDecl) -> FunctionDecl {
        FunctionDecl(
            visibility: f.visibility,
            isNative: f.isNative,
            nativeABI: f.nativeABI,
            isAsync: f.isAsync,
            isThrows: f.isThrows,
            thrownType: f.thrownType,
            isolation: f.isolation,
            target: f.target,
            name: f.name,
            genericParams: f.genericParams,
            params: f.params.map(param),
            returnType: f.returnType,
            spec: f.spec.map(spec),
            body: block(f.body),
            isStatic: f.isStatic,
            attributes: f.attributes
        )
    }

    public func block(_ b: BlockExpr) -> BlockExpr {
        if let blockOverride { return blockOverride(b) }
        // Iteratively unwind linear nested-block chains (`{ { { ... } } }`) so hostile
        // 600-deep block nesting never overflows 512 KiB Swift Concurrency worker stacks.
        var outerUnsafeFlags: [Bool] = []
        var cur = b
        while cur.statements.isEmpty, case .block(let inner) = cur.trailingExpr {
            outerUnsafeFlags.append(cur.isUnsafe)
            cur = inner
        }
        var rewrittenStmts: [Stmt] = []
        rewrittenStmts.reserveCapacity(cur.statements.count)
        for s in cur.statements { rewrittenStmts.append(stmt(s)) }
        let rewrittenTrailing: Expr? = if let t = cur.trailingExpr { expr(t) } else { nil }
        var result = BlockExpr(
            statements: rewrittenStmts,
            trailingExpr: rewrittenTrailing,
            isUnsafe: cur.isUnsafe
        )
        for isUnsafe in outerUnsafeFlags.reversed() {
            result = BlockExpr(
                statements: [],
                trailingExpr: transform(.block(result)),
                isUnsafe: isUnsafe
            )
        }
        return result
    }

    public func stmt(_ s: Stmt) -> Stmt {
        switch s {
            case .letBind(let n, let t, let v): return .letBind(name: n, type: t, value: expr(v))
            case .asyncLetBind(let n, let t, let v): return .asyncLetBind(name: n, type: t, value: expr(v))
            case .ghostBind(let n, let t, let v): return .ghostBind(name: n, type: t, value: expr(v))
            case .varBind(let n, let t, let v): return .varBind(name: n, type: t, value: expr(v))
            case .assign(let t, let op, let v): return .assign(target: t, op: op, value: expr(v))
            case .memberAssign(let t, let f, let op, let v):
                return .memberAssign(target: t, field: f, op: op, value: expr(v))
            case .indexAssign(let t, let i, let v): return .indexAssign(target: t, index: expr(i), value: expr(v))
            case .returnStmt(let v): return .returnStmt(v.map(expr))
            case .throwStmt(let v): return .throwStmt(expr(v))
            case .breakStmt, .continueStmt: return s
            case .forRange(let l):
                return .forRange(
                    ForRangeStmt(
                        binding: l.binding,
                        start: expr(l.start),
                        end: expr(l.end),
                        inclusive: l.inclusive,
                        invariant: l.invariant.map(expr),
                        limit: l.limit.map(expr),
                        body: block(l.body)
                    )
                )
            case .forIn(let l):
                return .forIn(
                    ForInStmt(
                        binding: l.binding,
                        collection: expr(l.collection),
                        invariant: l.invariant.map(expr),
                        limit: l.limit.map(expr),
                        body: block(l.body)
                    )
                )
            case .forCond(let l):
                return .forCond(
                    ForCondStmt(
                        cond: expr(l.cond),
                        invariant: l.invariant.map(expr),
                        limit: l.limit.map(expr),
                        body: block(l.body)
                    )
                )
            case .deferStmt(let onError, let errBinding, let b):
                return .deferStmt(onError: onError, errorBinding: errBinding, body: block(b))
            case .expr(let e): return .expr(expr(e))
        }
    }

    public func expr(_ e: Expr) -> Expr {
        transform(children(e))
    }

    private func children(_ e: Expr) -> Expr {
        switch e {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .keyPath, .genericType:
                return e
            case .arrayLit(let xs): return .arrayLit(xs.map(expr))
            case .dictLit(let es): return .dictLit(es.map { DictEntry(key: expr($0.key), value: expr($0.value)) })
            case .tupleLit(let es):
                return .tupleLit(es.map { TupleExprElement(label: $0.label, value: expr($0.value)) })
            case .range(let s, let t, let inc): return .range(start: expr(s), end: expr(t), inclusive: inc)
            case .spread(let x): return .spread(expr(x))
            case .contextualInit(let args): return .contextualInit(args.map(arg))
            case .contextualMember(let n, let args): return .contextualMember(name: n, args: args.map { $0.map(arg) })
            case .member(let b, let n): return .member(base: expr(b), name: n)
            case .index(let b, let i): return .index(base: expr(b), index: expr(i))
            case .slice(let b, let s, let t, let inc):
                return .slice(base: expr(b), start: s.map(expr), end: t.map(expr), inclusive: inc)
            case .call(let c, let g, let args): return .call(callee: expr(c), genericArgs: g, args: args.map(arg))
            case .closure(let ps, let b): return .closure(params: ps, body: block(b))
            case .unary(let op, let x): return .unary(op, expr(x))
            case .binary(let op, let l, let r): return .binary(op, expr(l), expr(r))
            case .cast(let x, let t): return .cast(expr(x), t)
            case .ifExpr(let c, let t, let el):
                return .ifExpr(cond: expr(c), thenBranch: block(t), elseBranch: el.map(block))
            case .switchExpr(let subj, let arms):
                return .switchExpr(
                    subject: expr(subj),
                    arms: arms.map {
                        SwitchArm(
                            patterns: $0.patterns,
                            guardExpr: $0.guardExpr.map(expr),
                            isDefault: $0.isDefault,
                            body: block($0.body)
                        )
                    }
                )
            case .block(let b): return .block(block(b))
            case .moveExpr(let x): return .moveExpr(expr(x))
            case .mutExpr(let x): return .mutExpr(expr(x))
            case .awaitExpr(let x): return .awaitExpr(expr(x))
            case .tryExpr(let x): return .tryExpr(expr(x))
            case .doCatch(let b, let n, let h): return .doCatch(body: block(b), errorBinding: n, catchBody: block(h))
            case .tryPropagate(let x): return .tryPropagate(expr(x))
        }
    }

    private func arg(_ a: CallArg) -> CallArg {
        CallArg(label: a.label, mode: a.mode, value: expr(a.value), isSpread: a.isSpread)
    }

    private func param(_ p: ParamDecl) -> ParamDecl {
        ParamDecl(
            externalLabel: p.externalLabel,
            name: p.name,
            mode: p.mode,
            type: p.type,
            defaultValue: p.defaultValue.map(expr),
            isGhost: p.isGhost,
            isVariadic: p.isVariadic,
            isSendable: p.isSendable
        )
    }

    private func spec(_ s: SpecBlock) -> SpecBlock {
        s.mappingExpressions(expr)
    }

    private func field(_ f: FieldDecl) -> FieldDecl {
        FieldDecl(
            visibility: f.visibility,
            isMutable: f.isMutable,
            name: f.name,
            type: f.type,
            defaultValue: f.defaultValue.map(expr),
            attributes: f.attributes
        )
    }

    private func test(_ t: TestDecl) -> TestDecl {
        t.withBody(block(t.body), paramCases: t.paramCases.map(expr))
    }

    private func structDecl(_ s: StructDecl) -> StructDecl {
        s.withMembers(fields: s.fields.map(field), methods: s.methods.map(function), invariants: s.invariants.map(expr))
    }

    private func enumDecl(_ e: EnumDecl) -> EnumDecl {
        EnumDecl(
            isPublic: e.isPublic,
            isLinear: e.isLinear,
            isPacked: e.isPacked,
            name: e.name,
            genericParams: e.genericParams,
            rawType: e.rawType,
            conformances: e.conformances,
            cases: e.cases.map { EnumCaseDecl(name: $0.name, payload: $0.payload, rawValue: $0.rawValue.map(expr)) },
            methods: e.methods.map(function),
            attributes: e.attributes
        )
    }

    private func actorDecl(_ a: ActorDecl) -> ActorDecl {
        a.withMembers(fields: a.fields.map(field), methods: a.methods.map(function), invariants: a.invariants.map(expr))
    }

    private func extendDecl(_ x: ExtendDecl) -> ExtendDecl {
        ExtendDecl(
            targetTypeName: x.targetTypeName,
            genericParams: x.genericParams,
            isolation: x.isolation,
            conformances: x.conformances,
            whereConstraints: x.whereConstraints,
            methods: x.methods.map(function)
        )
    }
}

extension SpecBlock {
    /// The same spec with every clause expression mapped.
    public func mappingExpressions(_ f: (Expr) -> Expr) -> SpecBlock {
        SpecBlock(
            effects: effects,
            requires: requires.map(f),
            ensures: ensures.map(f),
            invariants: invariants.map(f),
            limits: limits.map(f),
            proves: proves.map(f)
        )
    }
}

extension TestDecl {
    public func withBody(_ body: BlockExpr, paramCases: [Expr]) -> TestDecl {
        TestDecl(
            name: name,
            isSerialized: isSerialized,
            isAsync: isAsync,
            isThrows: isThrows,
            paramName: paramName,
            paramCases: paramCases,
            body: body
        )
    }
}

extension StructDecl {
    public func withMembers(fields: [FieldDecl], methods: [FunctionDecl], invariants: [Expr]? = nil) -> StructDecl {
        StructDecl(
            visibility: visibility,
            isLinear: isLinear,
            isPacked: isPacked,
            isLocal: isLocal,
            isImportedSpecialization: isImportedSpecialization,
            isolation: isolation,
            name: name,
            genericParams: genericParams,
            conformances: conformances,
            typeAliases: typeAliases,
            fields: fields,
            methods: methods,
            invariants: invariants ?? self.invariants,
            attributes: attributes
        )
    }
}

extension ActorDecl {
    public func withMembers(fields: [FieldDecl], methods: [FunctionDecl], invariants: [Expr]? = nil) -> ActorDecl {
        ActorDecl(
            isPublic: isPublic,
            isGlobal: isGlobal,
            name: name,
            genericParams: genericParams,
            conformances: conformances,
            fields: fields,
            methods: methods,
            invariants: invariants ?? self.invariants
        )
    }
}

extension FunctionDecl {
    /// The same function with new generic parameters, parameters and body.
    public func with(genericParams: [GenericParam], params: [ParamDecl], body: BlockExpr) -> FunctionDecl {
        with(genericParams: genericParams, params: params, returnType: returnType, body: body)
    }

    /// The same function with new generic parameters, parameters, result type and body.
    public func with(
        genericParams: [GenericParam],
        params: [ParamDecl],
        returnType: TypeExpr?,
        body: BlockExpr
    ) -> FunctionDecl {
        FunctionDecl(
            visibility: visibility,
            isNative: isNative,
            nativeABI: nativeABI,
            isAsync: isAsync,
            isThrows: isThrows,
            thrownType: thrownType,
            isolation: isolation,
            target: target,
            name: name,
            genericParams: genericParams,
            params: params,
            returnType: returnType,
            spec: spec,
            body: body,
            isStatic: isStatic,
            attributes: attributes
        )
    }
}

extension EnumDecl {
    public func withMethods(_ methods: [FunctionDecl]) -> EnumDecl {
        EnumDecl(
            isPublic: isPublic,
            isLinear: isLinear,
            isPacked: isPacked,
            name: name,
            genericParams: genericParams,
            rawType: rawType,
            conformances: conformances,
            cases: cases,
            methods: methods,
            attributes: attributes
        )
    }
}

extension ExtendDecl {
    public func withMethods(_ methods: [FunctionDecl]) -> ExtendDecl {
        ExtendDecl(
            targetTypeName: targetTypeName,
            genericParams: genericParams,
            isolation: isolation,
            conformances: conformances,
            whereConstraints: whereConstraints,
            methods: methods
        )
    }
}

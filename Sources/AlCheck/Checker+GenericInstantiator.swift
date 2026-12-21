internal import AlParse

/// Compile-time generic & comptime-parameter struct monomorphization
/// (`Box<u32>` -> `Box__u32`, `Atomic<u64>` -> `Atomic__u64`, `Taquin<3>` -> `Taquin__3`, `Taquin<4>` -> `Taquin__4`)
/// — zero boxing, zero runtime dispatch, zero runtime division for power-of-two comptime constants!
struct GenericInstantiator {
    let template: StructDecl
    let specName: String
    let typeSubst: [String: TypeExpr]
    let constSubst: [String: Int64]
    let constMethods: [String: Expr]
    let isImportedSpecialization: Bool
    let specType: TypeExpr

    init(
        template: StructDecl,
        specName: String,
        args: [TypeExpr],
        constMethods: [String: Expr] = [:],
        isImportedSpecialization: Bool = false
    ) {
        self.template = template
        self.specName = specName
        self.constMethods = constMethods
        self.isImportedSpecialization = isImportedSpecialization
        var tMap: [String: TypeExpr] = [:]
        var cMap: [String: Int64] = [:]
        for (gp, arg) in zip(template.genericParams, args) {
            tMap[gp.name] = arg
            if case .intConstant(let v) = arg {
                cMap[gp.name] = Int64(v)
            }
        }
        self.typeSubst = tMap
        self.constSubst = cMap
        self.specType = .named(name: specName, args: [])
    }

    func build() -> StructDecl {
        let newFields = template.fields.map {
            FieldDecl(
                visibility: $0.visibility,
                isMutable: $0.isMutable,
                name: $0.name,
                type: substType($0.type),
                defaultValue: $0.defaultValue
            )
        }
        return StructDecl(
            visibility: template.visibility,
            isLinear: template.isLinear,
            isPacked: template.isPacked,
            isLocal: template.isLocal,
            isImportedSpecialization: isImportedSpecialization,
            isolation: template.isolation,
            name: specName,
            genericParams: [],
            conformances: template.conformances,
            typeAliases: template.typeAliases.mapValues(substType),
            fields: newFields,
            methods: template.methods.map(substMethod),
            invariants: template.invariants
        )
    }

    private func substMethod(_ m: FunctionDecl) -> FunctionDecl {
        let newParams = m.params.map {
            ParamDecl(
                externalLabel: $0.externalLabel,
                name: $0.name,
                mode: $0.mode,
                type: substType($0.type),
                defaultValue: $0.defaultValue,
                isGhost: $0.isGhost,
                isVariadic: $0.isVariadic,
                isSendable: $0.isSendable
            )
        }
        return FunctionDecl(
            visibility: m.visibility,
            isPublic: m.isPublic,
            isNative: m.isNative,
            nativeABI: m.nativeABI,
            isAsync: m.isAsync,
            isThrows: m.isThrows,
            thrownType: m.thrownType.map(substType),
            isolation: m.isolation,
            target: m.target,
            name: m.name,
            genericParams: [],
            params: newParams,
            returnType: m.returnType.map(substType),
            spec: m.spec.map(substSpec),
            body: ComptimeFolder.foldBlock(substBlock(m.body), constMethods: constMethods),
            isStatic: m.isStatic,
            attributes: m.attributes
        )
    }

    private func substSpec(_ spec: SpecBlock) -> SpecBlock {
        SpecBlock(
            effects: spec.effects,
            requires: spec.requires.map { ComptimeFolder.foldExpr(substExpr($0), constMethods: constMethods) },
            ensures: spec.ensures.map { ComptimeFolder.foldExpr(substExpr($0), constMethods: constMethods) },
            invariants: spec.invariants.map { ComptimeFolder.foldExpr(substExpr($0), constMethods: constMethods) },
            limits: spec.limits.map { ComptimeFolder.foldExpr(substExpr($0), constMethods: constMethods) },
            proves: spec.proves.map { ComptimeFolder.foldExpr(substExpr($0), constMethods: constMethods) }
        )
    }

    private func substType(_ ty: TypeExpr) -> TypeExpr {
        switch ty {
            case .named(let n, let innerArgs):
                if innerArgs.isEmpty, let rep = typeSubst[n] { return rep }
                if n == template.name, !innerArgs.isEmpty { return specType }
                return .named(name: n, args: innerArgs.map(substType))
            case .optional(let i): return .optional(substType(i))
            case .secret(let i): return .secret(substType(i))
            case .untrusted(let i): return .untrusted(substType(i))
            case .linear(let i): return .linear(substType(i))
            case .tuple(let es): return .tuple(es.map { TupleTypeElement(label: $0.label, type: substType($0.type)) })
            case .comptimeFun(let ps, let r): return .comptimeFun(params: ps.map(substType), result: substType(r))
            case .fnType(let iso, let a, let t, let ps, let r):
                return .fnType(
                    isolation: iso,
                    isAsync: a,
                    isThrows: t,
                    params: ps.map(substType),
                    result: substType(r)
                )
            case .intConstant: return ty
        }
    }

    private func substBlock(_ block: BlockExpr) -> BlockExpr {
        BlockExpr(statements: block.statements.map(substStmt), trailingExpr: block.trailingExpr.map(substExpr))
    }

    private func substStmt(_ stmt: Stmt) -> Stmt {
        switch stmt {
            case .letBind(let n, let t, let v):
                return .letBind(name: n, type: t.map(substType), value: substExpr(v))
            case .asyncLetBind(let n, let t, let v):
                return .asyncLetBind(name: n, type: t.map(substType), value: substExpr(v))
            case .ghostBind(let n, let t, let v):
                return .ghostBind(name: n, type: t.map(substType), value: substExpr(v))
            case .varBind(let n, let t, let v):
                return .varBind(name: n, type: t.map(substType), value: substExpr(v))
            case .assign(let n, let op, let v):
                return .assign(target: n, op: op, value: substExpr(v))
            case .memberAssign(let n, let f, let op, let v):
                return .memberAssign(target: n, field: f, op: op, value: substExpr(v))
            case .indexAssign(let n, let idx, let v):
                return .indexAssign(target: n, index: substExpr(idx), value: substExpr(v))
            case .returnStmt(let v):
                return .returnStmt(v.map(substExpr))
            case .forRange(let fr):
                return .forRange(
                    ForRangeStmt(
                        binding: fr.binding,
                        start: substExpr(fr.start),
                        end: substExpr(fr.end),
                        inclusive: fr.inclusive,
                        invariant: fr.invariant.map(substExpr),
                        limit: fr.limit.map(substExpr),
                        body: substBlock(fr.body)
                    )
                )
            case .forIn(let fi):
                return .forIn(
                    ForInStmt(
                        binding: fi.binding,
                        collection: substExpr(fi.collection),
                        invariant: fi.invariant.map(substExpr),
                        limit: fi.limit.map(substExpr),
                        body: substBlock(fi.body)
                    )
                )
            case .forCond(let fc):
                return .forCond(
                    ForCondStmt(
                        cond: substExpr(fc.cond),
                        invariant: fc.invariant.map(substExpr),
                        limit: fc.limit.map(substExpr),
                        body: substBlock(fc.body)
                    )
                )
            case .deferStmt(let onErr, let errB, let b):
                return .deferStmt(onError: onErr, errorBinding: errB, body: substBlock(b))
            case .throwStmt(let e):
                return .throwStmt(substExpr(e))
            case .expr(let v):
                return .expr(substExpr(v))
            case .breakStmt, .continueStmt:
                return stmt
        }
    }

    private func substExpr(_ expr: Expr) -> Expr {
        switch expr {
            case .ident(let n):
                if let cv = constSubst[n] { return .intLit(cv) }
                return expr
            case .genericType(let n, let gArgs):
                let mapped = gArgs.map(substType)
                if n == template.name {
                    return .ident(Checker.specializedStructName(n, args: mapped) ?? specName)
                }
                return .genericType(name: n, args: mapped)
            case .call(let callee, let gArgs, let callArgs):
                let mappedG = gArgs.map(substType)
                let newCallee: Expr =
                    if case .ident(let n) = callee, n == template.name, !mappedG.isEmpty {
                        .ident(specName)
                    } else {
                        substExpr(callee)
                    }
                let newArgs = callArgs.map {
                    CallArg(label: $0.label, mode: $0.mode, value: substExpr($0.value), isSpread: $0.isSpread)
                }
                return .call(callee: newCallee, genericArgs: mappedG, args: newArgs)
            case .member(.ident(let baseName), let m):
                if case .named(let targetType, let inner) = typeSubst[baseName], inner.isEmpty {
                    return .member(base: .ident(targetType), name: m)
                }
                return .member(base: .ident(baseName), name: m)
            case .member(let b, let m): return .member(base: substExpr(b), name: m)
            case .index(let b, let i): return .index(base: substExpr(b), index: substExpr(i))
            case .slice(let b, let s, let e, let inc):
                return .slice(base: substExpr(b), start: s.map(substExpr), end: e.map(substExpr), inclusive: inc)
            case .arrayLit(let elems):
                return .arrayLit(elems.map(substExpr))
            case .dictLit(let entries):
                return .dictLit(entries.map { DictEntry(key: substExpr($0.key), value: substExpr($0.value)) })
            case .tupleLit(let elems):
                return .tupleLit(elems.map { TupleExprElement(label: $0.label, value: substExpr($0.value)) })
            case .range(let lo, let hi, let inc):
                return .range(start: substExpr(lo), end: substExpr(hi), inclusive: inc)
            case .spread(let inner):
                return .spread(substExpr(inner))
            case .binary(let op, let l, let r): return .binary(op, substExpr(l), substExpr(r))
            case .unary(let op, let i): return .unary(op, substExpr(i))
            case .moveExpr(let i): return .moveExpr(substExpr(i))
            case .mutExpr(let i): return .mutExpr(substExpr(i))
            case .awaitExpr(let i): return .awaitExpr(substExpr(i))
            case .tryExpr(let i): return .tryExpr(substExpr(i))
            case .doCatch(let b, let bind, let c):
                return .doCatch(body: substBlock(b), errorBinding: bind, catchBody: substBlock(c))
            case .tryPropagate(let i): return .tryPropagate(substExpr(i))
            case .cast(let i, let t): return .cast(substExpr(i), substType(t))
            case .ifExpr(let c, let t, let e):
                return .ifExpr(cond: substExpr(c), thenBranch: substBlock(t), elseBranch: e.map(substBlock))
            case .switchExpr(let s, let arms):
                let newArms = arms.map {
                    SwitchArm(
                        patterns: $0.patterns,
                        guardExpr: $0.guardExpr.map(substExpr),
                        isDefault: $0.isDefault,
                        body: substBlock($0.body)
                    )
                }
                return .switchExpr(subject: substExpr(s), arms: newArms)
            case .block(let b): return .block(substBlock(b))
            case .closure(let ps, let b): return .closure(params: ps, body: substBlock(b))
            default: return expr
        }
    }
}

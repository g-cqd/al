public import AlParse

/// Monomorphizes generic protocol-constrained top-level functions (`fun run<D: ComputeDevice>(...)`)
/// at compile time and validates protocol conformance bounds on every type argument.
extension Checker {
    static func collectSpecializedFunctions(
        from module: ModuleFile,
        typeConformances: [String: [TypeExpr]],
        diagnostics: inout [CheckDiagnostic]
    ) -> [FunctionDecl] {
        var templates: [String: FunctionDecl] = [:]
        for decl in module.declarations {
            if case .function(let fn) = decl, !fn.genericParams.isEmpty {
                templates[fn.name] = fn
            }
        }
        guard !templates.isEmpty else { return [] }

        var scanner = GenericFnScanner(
            templates: templates,
            typeConformances: typeConformances,
            instantiations: [:],
            diagnostics: diagnostics
        )
        scanner.scan(module: module)
        diagnostics = scanner.diagnostics

        let constMethods = ComptimeFolder.inferConstMethods(in: module)
        return scanner.instantiations.keys.sorted()
            .compactMap { specName in
                guard let entry = scanner.instantiations[specName] else { return nil }
                let subst = Dictionary(uniqueKeysWithValues: zip(entry.template.genericParams.map(\.name), entry.args))
                return GenericFnSubstitutor(subst: subst, constMethods: constMethods)
                    .specialize(entry.template, as: specName)
            }
    }
}

private struct GenericFnScanner {
    let templates: [String: FunctionDecl]
    let typeConformances: [String: [TypeExpr]]
    var instantiations: [String: (template: FunctionDecl, args: [TypeExpr])]
    var diagnostics: [CheckDiagnostic]

    mutating func scan(module: ModuleFile) {
        for decl in module.declarations {
            switch decl {
                case .function(let f): scanBlock(f.body)
                case .structDecl(let s): for m in s.methods { scanBlock(m.body) }
                case .enumDecl(let e): for m in e.methods { scanBlock(m.body) }
                case .actorDecl(let a): for m in a.methods { scanBlock(m.body) }
                case .extendDecl(let ext): for m in ext.methods { scanBlock(m.body) }
                case .testDecl(let t): scanBlock(t.body)
                case .suiteDecl(let s): for t in s.tests { scanBlock(t.body) }
                default: break
            }
        }
    }

    private mutating func noteCall(name: String, args: [TypeExpr]) {
        guard let tmpl = templates[name],
            args.count == tmpl.genericParams.count,
            let specName = Checker.specializedStructName(name, args: args),
            instantiations[specName] == nil
        else { return }
        for (gp, arg) in zip(tmpl.genericParams, args) {
            if let proto = gp.constraint, case .named(let rawName, let inner) = arg {
                let argName = inner.isEmpty ? rawName : (Checker.specializedStructName(rawName, args: inner) ?? rawName)
                let conforms = typeConformances[argName] ?? []
                if !conforms.contains(proto) {
                    diagnostics.append(
                        CheckDiagnostic(
                            message: "type '\(argName)' does not conform to protocol '\(proto)' required by '\(name)'",
                            functionName: name
                        )
                    )
                }
            }
        }
        instantiations[specName] = (tmpl, args)
    }

    private mutating func scanExpr(_ expr: Expr) {
        switch expr {
            case .call(let callee, let gArgs, let args):
                if !gArgs.isEmpty, case .ident(let fnName) = callee { noteCall(name: fnName, args: gArgs) }
                scanExpr(callee)
                for a in args { scanExpr(a.value) }
            case .member(let base, _): scanExpr(base)
            case .index(let base, let idx):
                scanExpr(base)
                scanExpr(idx)
            case .slice(let base, let start, let end, _):
                scanExpr(base)
                if let start { scanExpr(start) }
                if let end { scanExpr(end) }
            case .arrayLit(let elems):
                for e in elems { scanExpr(e) }
            case .dictLit(let entries):
                for entry in entries {
                    scanExpr(entry.key)
                    scanExpr(entry.value)
                }
            case .range(let lo, let hi, _):
                scanExpr(lo)
                scanExpr(hi)
            case .spread(let inner):
                scanExpr(inner)
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i),
                .tryExpr(let i), .tryPropagate(let i):
                scanExpr(i)
            case .binary(_, let l, let r):
                scanExpr(l)
                scanExpr(r)
            case .ifExpr(let c, let t, let e):
                scanExpr(c)
                scanBlock(t)
                if let e { scanBlock(e) }
            case .switchExpr(let s, let arms):
                scanExpr(s)
                for arm in arms { scanBlock(arm.body) }
            case .block(let b), .closure(_, let b): scanBlock(b)
            case .doCatch(let b, _, let c):
                scanBlock(b)
                scanBlock(c)
            default: break
        }
    }

    private mutating func scanBlock(_ block: BlockExpr) {
        for stmt in block.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                    .ghostBind(_, _, let v),
                    .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v), .throwStmt(let v):
                    scanExpr(v)
                case .indexAssign(_, let idx, let v):
                    scanExpr(idx)
                    scanExpr(v)
                case .returnStmt(let v): if let v { scanExpr(v) }
                case .forRange(let l):
                    scanExpr(l.start)
                    scanExpr(l.end)
                    scanBlock(l.body)
                case .forIn(let l):
                    scanExpr(l.collection)
                    scanBlock(l.body)
                case .forCond(let l):
                    scanExpr(l.cond)
                    scanBlock(l.body)
                case .deferStmt(_, let b): scanBlock(b)
                case .breakStmt, .continueStmt: break
            }
        }
        if let t = block.trailingExpr { scanExpr(t) }
    }
}

private struct GenericFnSubstitutor {
    let subst: [String: TypeExpr]
    let constMethods: [String: Expr]

    func specialize(_ fn: FunctionDecl, as specName: String) -> FunctionDecl {
        let params = fn.params.map {
            ParamDecl(
                externalLabel: $0.externalLabel,
                name: $0.name,
                mode: $0.mode,
                type: substTy($0.type),
                defaultValue: $0.defaultValue
            )
        }
        return FunctionDecl(
            visibility: fn.visibility,
            isPublic: fn.isPublic,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType.map(substTy),
            isolation: fn.isolation,
            target: fn.target,
            name: specName,
            genericParams: [],
            params: params,
            returnType: fn.returnType.map(substTy),
            spec: fn.spec,
            body: ComptimeFolder.foldBlock(substBlock(fn.body), constMethods: constMethods)
        )
    }

    private func substTy(_ ty: TypeExpr) -> TypeExpr {
        switch ty {
            case .named(let n, let args):
                if args.isEmpty, let rep = subst[n] { return rep }
                return .named(name: n, args: args.map(substTy))
            case .optional(let i): return .optional(substTy(i))
            case .secret(let i): return .secret(substTy(i))
            case .untrusted(let i): return .untrusted(substTy(i))
            case .linear(let i): return .linear(substTy(i))
            case .fnType(let iso, let a, let t, let ps, let r):
                return .fnType(isolation: iso, isAsync: a, isThrows: t, params: ps.map(substTy), result: substTy(r))
            default: return ty
        }
    }

    private func substExpr(_ expr: Expr) -> Expr {
        switch expr {
            case .ident(let n):
                if case .named(let rep, _) = subst[n] { return .ident(rep) }
                return expr
            case .member(let base, let name): return .member(base: substExpr(base), name: name)
            case .index(let base, let idx): return .index(base: substExpr(base), index: substExpr(idx))
            case .slice(let base, let start, let end, let inc):
                return .slice(
                    base: substExpr(base),
                    start: start.map(substExpr),
                    end: end.map(substExpr),
                    inclusive: inc
                )
            case .arrayLit(let elems):
                return .arrayLit(elems.map(substExpr))
            case .dictLit(let entries):
                return .dictLit(entries.map { DictEntry(key: substExpr($0.key), value: substExpr($0.value)) })
            case .range(let lo, let hi, let inc):
                return .range(start: substExpr(lo), end: substExpr(hi), inclusive: inc)
            case .spread(let inner):
                return .spread(substExpr(inner))
            case .call(let c, let g, let args):
                return .call(
                    callee: substExpr(c),
                    genericArgs: g.map(substTy),
                    args: args.map {
                        CallArg(label: $0.label, mode: $0.mode, value: substExpr($0.value), isSpread: $0.isSpread)
                    }
                )
            case .unary(let op, let i): return .unary(op, substExpr(i))
            case .binary(let op, let l, let r): return .binary(op, substExpr(l), substExpr(r))
            case .cast(let i, let t): return .cast(substExpr(i), substTy(t))
            case .ifExpr(let c, let t, let e):
                return .ifExpr(cond: substExpr(c), thenBranch: substBlock(t), elseBranch: e.map(substBlock))
            case .block(let b): return .block(substBlock(b))
            case .tryExpr(let i): return .tryExpr(substExpr(i))
            case .awaitExpr(let i): return .awaitExpr(substExpr(i))
            case .moveExpr(let i): return .moveExpr(substExpr(i))
            case .mutExpr(let i): return .mutExpr(substExpr(i))
            case .doCatch(let b, let bind, let c):
                return .doCatch(body: substBlock(b), errorBinding: bind, catchBody: substBlock(c))
            default: return expr
        }
    }

    private func substBlock(_ b: BlockExpr) -> BlockExpr {
        let stmts: [Stmt] = b.statements.map { stmt in
            switch stmt {
                case .letBind(let n, let t, let v): .letBind(name: n, type: t.map(substTy), value: substExpr(v))
                case .varBind(let n, let t, let v): .varBind(name: n, type: t.map(substTy), value: substExpr(v))
                case .assign(let t, let op, let v): .assign(target: t, op: op, value: substExpr(v))
                case .returnStmt(let v): .returnStmt(v.map(substExpr))
                case .throwStmt(let v): .throwStmt(substExpr(v))
                case .expr(let v): .expr(substExpr(v))
                case .forRange(let l):
                    .forRange(
                        ForRangeStmt(
                            binding: l.binding,
                            start: substExpr(l.start),
                            end: substExpr(l.end),
                            inclusive: l.inclusive,
                            invariant: l.invariant.map(substExpr),
                            limit: l.limit.map(substExpr),
                            body: substBlock(l.body)
                        )
                    )
                case .forIn(let l):
                    .forIn(
                        ForInStmt(
                            binding: l.binding,
                            collection: substExpr(l.collection),
                            invariant: l.invariant.map(substExpr),
                            limit: l.limit.map(substExpr),
                            body: substBlock(l.body)
                        )
                    )
                case .deferStmt(let onErr, let db): .deferStmt(onError: onErr, body: substBlock(db))
                default: stmt
            }
        }
        return BlockExpr(statements: stmts, trailingExpr: b.trailingExpr.map(substExpr))
    }
}

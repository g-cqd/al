public import AlParse

/// Monomorphizes generic protocol-constrained top-level functions (`fun run<D: ComputeDevice>(...)`)
/// at compile time and validates protocol conformance bounds on every type argument.
///
/// Instantiation runs to a fixpoint: a specialization's body can itself call generic functions (`grow<Wrap<T>>`
/// inside `grow<T>` becomes `grow<Wrap<u8>>` inside `grow__u8`), so each new body is scanned in turn. Every
/// generic call site is then rewritten to its specialization's name, and the templates leave the module: only
/// concrete instances are checked, verified and emitted, so a template is never verified without its protocol
/// contracts and never emitted as an undefined symbol. Polymorphic recursion is cut off with a diagnostic.
extension Checker {
    /// At most this many function specializations per module.
    static let maxFunctionSpecializations = 512
    /// At most this many nested generic type arguments in one specialization (`Wrap<Wrap<…<u8>>>`).
    static let maxGenericNestingDepth = 8

    static func collectSpecializedFunctions(
        from module: inout ModuleFile,
        typeConformances: [String: [TypeExpr]],
        protocols: [String: ProtocolDecl] = [:],
        typeAliasesByType: [String: [String: TypeExpr]] = [:],
        diagnostics: inout [CheckDiagnostic]
    ) -> [FunctionDecl] {
        var templates: [String: FunctionDecl] = [:]
        for decl in module.declarations {
            if case .function(let fn) = decl, !fn.genericParams.isEmpty {
                templates[fn.name] = fn
            }
        }
        guard !templates.isEmpty else { return [] }
        diagnostics += genericTemplateDiagnostics(module, templates: templates)

        let concrete = oneLetterTypeNames(in: module)
        var scanner = GenericFnScanner(
            templates: templates,
            concrete: concrete,
            typeConformances: typeConformances,
            protocols: protocols,
            typeAliasesByType: typeAliasesByType,
            instantiations: [:],
            diagnostics: diagnostics
        )
        scanner.scan(module: module)

        let constMethods = ComptimeFolder.inferConstMethods(in: module)
        var specialized: [String: FunctionDecl] = [:]
        var pending = scanner.instantiations.keys.sorted()
        while let specName = pending.first {
            pending.removeFirst()
            guard specialized[specName] == nil, let entry = scanner.instantiations[specName] else { continue }
            if specialized.count >= maxFunctionSpecializations
                || entry.args.contains(where: { genericNestingDepth($0) > maxGenericNestingDepth })
            {
                scanner.diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "generic instantiation limit exceeded while specializing '\(entry.template.name)' (more than \(maxFunctionSpecializations) specializations or type arguments nested more than \(maxGenericNestingDepth) deep); is it polymorphically recursive?",
                        functionName: entry.template.name,
                        code: "generic-instantiation-limit"
                    )
                )
                break
            }
            let subst = Dictionary(uniqueKeysWithValues: zip(entry.template.genericParams.map(\.name), entry.args))
            let fn = GenericFnSubstitutor(subst: subst, constMethods: constMethods)
                .specialize(entry.template, as: specName)
            specialized[specName] = fn
            let before = Set(scanner.instantiations.keys)
            scanner.scanFunctionBody(fn.body)
            pending += scanner.instantiations.keys.filter { !before.contains($0) }.sorted()
        }
        diagnostics = scanner.diagnostics

        let rewrite = ExprRewriter { expr in
            guard case .call(.ident(let name), let gArgs, let args) = expr, !gArgs.isEmpty, templates[name] != nil,
                let spec = functionSpecializationName(name, args: gArgs, concrete: concrete), specialized[spec] != nil
            else { return expr }
            return .call(callee: .ident(spec), genericArgs: [], args: args)
        }
        let concreteDecls = module.declarations.compactMap { decl -> Decl? in
            if case .function(let fn) = decl, !fn.genericParams.isEmpty { return nil }
            return rewrite.decl(decl)
        }
        let removedBeforeLocal = module.declarations[..<min(module.localDeclStartIndex, module.declarations.count)]
            .filter { if case .function(let fn) = $0 { !fn.genericParams.isEmpty } else { false } }.count
        module = ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: concreteDecls,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex - removedBeforeLocal,
            isTrustedStdlib: module.isTrustedStdlib
        )
        return specialized.keys.sorted().compactMap { specialized[$0].map(rewrite.function) }
    }

    private static func genericNestingDepth(_ ty: TypeExpr) -> Int {
        switch ty {
            case .named(_, let args): 1 + (args.map(genericNestingDepth).max() ?? 0)
            case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i): genericNestingDepth(i)
            default: 1
        }
    }
}

private struct GenericFnScanner {
    let templates: [String: FunctionDecl]
    /// One-letter type names of the module: concrete as a type argument, not a parameter to bind.
    let concrete: Set<String>
    let typeConformances: [String: [TypeExpr]]
    let protocols: [String: ProtocolDecl]
    let typeAliasesByType: [String: [String: TypeExpr]]
    var instantiations: [String: (template: FunctionDecl, args: [TypeExpr])]
    var diagnostics: [CheckDiagnostic]

    mutating func scanFunctionBody(_ body: BlockExpr) { scanBlock(body) }

    mutating func scan(module: ModuleFile) {
        for decl in module.declarations {
            switch decl {
                case .function(let f) where f.genericParams.isEmpty: scanBlock(f.body)
                case .function: break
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
            let specName = Checker.functionSpecializationName(name, args: args, concrete: concrete),
            instantiations[specName] == nil
        else { return }
        for (gp, arg) in zip(tmpl.genericParams, args) {
            if let proto = gp.constraint, case .named(let rawName, let inner) = arg {
                let argName = inner.isEmpty ? rawName : (Checker.specializedStructName(rawName, args: inner) ?? rawName)
                if proto == Checker.sendableBound {
                    diagnostics.append(Checker.pendingSendableBound(argName, parameter: gp.name, requiredBy: name))
                    continue
                }
                let protoName: String
                if case .named(let pn, _) = proto { protoName = pn } else { protoName = "\(proto)" }
                let ok = Checker.conformsTransitively(
                    typeName: argName,
                    to: protoName,
                    typeConformances: typeConformances,
                    protocols: protocols
                )
                if !ok {
                    diagnostics.append(
                        CheckDiagnostic(
                            message: "type '\(argName)' does not conform to protocol '\(proto)' required by '\(name)'",
                            functionName: name
                        )
                    )
                } else if let assocDiag = Checker.checkPrimaryAssociatedTypeBound(
                    argName: argName,
                    constraint: proto,
                    protocols: protocols,
                    typeAliasesByType: typeAliasesByType,
                    requiredBy: name
                ) {
                    diagnostics.append(assocDiag)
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
            case .tupleLit(let elems):
                for el in elems { scanExpr(el.value) }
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
                case .deferStmt(_, _, let b): scanBlock(b)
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
                defaultValue: $0.defaultValue,
                isGhost: $0.isGhost,
                isVariadic: $0.isVariadic,
                isSendable: $0.isSendable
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
            body: ComptimeFolder.foldBlock(substBlock(fn.body), constMethods: constMethods),
            isStatic: fn.isStatic,
            attributes: fn.attributes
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
            case .tuple(let es): return .tuple(es.map { TupleTypeElement(label: $0.label, type: substTy($0.type)) })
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
            case .tupleLit(let elems):
                return .tupleLit(elems.map { TupleExprElement(label: $0.label, value: substExpr($0.value)) })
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
                case .deferStmt(let onErr, let errB, let db):
                    .deferStmt(onError: onErr, errorBinding: errB, body: substBlock(db))
                default: stmt
            }
        }
        return BlockExpr(statements: stmts, trailingExpr: b.trailingExpr.map(substExpr))
    }
}

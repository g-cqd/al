public import AlParse

/// Compile-time generic & comptime-parameter struct monomorphization
/// (`Box<u32>` -> `Box__u32`, `Atomic<u64>` -> `Atomic__u64`, `Taquin<3>` -> `Taquin__3`, `Taquin<4>` -> `Taquin__4`)
/// — zero boxing, zero runtime dispatch, zero runtime division for power-of-two comptime constants!
extension Checker {
    static func specializedStructName(_ base: String, args: [TypeExpr]) -> String? {
        guard !args.isEmpty else { return nil }
        var parts: [String] = []
        for arg in args {
            guard let part = mangledGenericTypeArg(arg) else { return nil }
            parts.append(part)
        }
        return "\(base)__\(parts.joined(separator: "__"))"
    }

    private static func mangledGenericTypeArg(_ arg: TypeExpr) -> String? {
        switch arg {
            case .intConstant(let v):
                return "\(v)"
            case .named(let n, let inner):
                if inner.isEmpty {
                    if n.count == 1, n.first?.isUppercase == true { return nil }
                    return n
                }
                return specializedStructName(n, args: inner)
            default:
                return nil
        }
    }

    static func collectSpecializedStructs(from module: ModuleFile) -> [StructDecl] {
        var templates: [String: StructDecl] = [:]
        var importedTemplates: Set<String> = []
        for (idx, decl) in module.declarations.enumerated() {
            if case .structDecl(let s) = decl, !s.genericParams.isEmpty {
                templates[s.name] = s
                if idx < module.localDeclStartIndex { importedTemplates.insert(s.name) }
            }
        }
        guard !templates.isEmpty else { return [] }

        var scanner = GenericScanner(templates: templates)
        scanner.scan(module: module)
        let constMethods = ComptimeFolder.inferConstMethods(in: module)

        // Fixed-point transitive discovery: e.g. `TaquinEngine<Width4>` instantiates `Taquin<Width4>`!
        var built: [String: StructDecl] = [:]
        while built.count < scanner.instantiations.count {
            let pending = scanner.instantiations.keys.sorted().filter { built[$0] == nil }
            for specName in pending {
                guard let entry = scanner.instantiations[specName] else { continue }
                let specDecl = GenericInstantiator(
                    template: entry.template,
                    specName: specName,
                    args: entry.args,
                    constMethods: constMethods,
                    isImportedSpecialization: importedTemplates.contains(entry.template.name)
                )
                .build()
                built[specName] = specDecl
                for m in specDecl.methods { scanner.scanFn(m) }
            }
        }
        return built.keys.sorted().compactMap { built[$0] }
    }

    /// Returns `true` when `s` is a generic template whose methods depend on its generic parameters.
    public static func requiresSpecialization(_ s: StructDecl) -> Bool {
        if ComptimeFolder.requiresSpecialization(s) { return true }
        guard !s.genericParams.isEmpty else { return false }
        let gpNames = Set(s.genericParams.map(\.name))
        return s.methods.contains { m in
            (m.returnType.map { typeMentionsParam($0, names: gpNames) } ?? false)
                || m.params.contains { typeMentionsParam($0.type, names: gpNames) }
        }
    }

    private static func typeMentionsParam(_ ty: TypeExpr, names: Set<String>) -> Bool {
        switch ty {
            case .named(let n, let args):
                return names.contains(n) || args.contains { typeMentionsParam($0, names: names) }
            case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i):
                return typeMentionsParam(i, names: names)
            case .fnType(_, _, _, let ps, let r):
                return ps.contains { typeMentionsParam($0, names: names) } || typeMentionsParam(r, names: names)
            default:
                return false
        }
    }
}

private struct GenericScanner {
    let templates: [String: StructDecl]
    var instantiations: [String: (template: StructDecl, args: [TypeExpr])] = [:]

    var varTypes: [String: TypeExpr] = [:]

    private func inferGenericElemType(_ expr: Expr) -> TypeExpr {
        switch expr {
            case .stringLit:
                return .named(name: "u8", args: [])
            case .member(_, let m) where m == "utf8":
                return .named(name: "u8", args: [])
            case .ident(let n):
                if let t = varTypes[n] {
                    if case .named(let tn, let args) = t {
                        if tn == "String" || tn == "Str" { return .named(name: "u8", args: []) }
                        if tn == "Span" || tn == "Array", let first = args.first { return first }
                    }
                }
                return .named(name: "u8", args: [])
            case .slice(let base, _, _, _):
                return inferGenericElemType(base)
            default:
                return .named(name: "u8", args: [])
        }
    }

    mutating func note(name: String, args: [TypeExpr]) {
        guard let tmpl = templates[name],
            args.count == tmpl.genericParams.count,
            let specName = Checker.specializedStructName(name, args: args),
            instantiations[specName] == nil
        else { return }
        instantiations[specName] = (tmpl, args)
    }

    mutating func scan(module: ModuleFile) {
        for decl in module.declarations {
            switch decl {
                case .function(let fn): scanFn(fn)
                case .structDecl(let s): for m in s.methods { scanFn(m) }
                case .enumDecl(let e): for m in e.methods { scanFn(m) }
                case .actorDecl(let a): for m in a.methods { scanFn(m) }
                case .extendDecl(let ext): for m in ext.methods { scanFn(m) }
                case .testDecl(let td): scanBlock(td.body)
                case .suiteDecl(let sd): for td in sd.tests { scanBlock(td.body) }
                case .protocolDecl, .sessionDecl, .comptimeBlock, .typeAlias: break
            }
        }
    }

    mutating func scanFn(_ fn: FunctionDecl) {
        for p in fn.params {
            varTypes[p.name] = p.type
            scanType(p.type)
        }
        if let r = fn.returnType { scanType(r) }
        scanBlock(fn.body)
    }

    private mutating func scanType(_ ty: TypeExpr) {
        switch ty {
            case .named(let n, let args):
                note(name: n, args: args)
                for a in args { scanType(a) }
            case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i):
                scanType(i)
            case .comptimeFun(let ps, let r), .fnType(_, _, _, let ps, let r):
                for p in ps { scanType(p) }
                scanType(r)
            case .intConstant: break
        }
    }

    private mutating func scanBlock(_ block: BlockExpr) {
        for stmt in block.statements { scanStmt(stmt) }
        if let t = block.trailingExpr { scanExpr(t) }
    }

    private mutating func scanStmt(_ stmt: Stmt) {
        switch stmt {
            case .letBind(let name, let ty, let v), .asyncLetBind(let name, let ty, let v),
                .ghostBind(let name, let ty, let v), .varBind(let name, let ty, let v):
                if let ty {
                    varTypes[name] = ty
                    scanType(ty)
                }
                scanExpr(v)
            case .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v):
                scanExpr(v)
            case .indexAssign(_, let idx, let v):
                scanExpr(idx)
                scanExpr(v)
            case .returnStmt(let v):
                if let v { scanExpr(v) }
            case .forRange(let fr):
                scanExpr(fr.start)
                scanExpr(fr.end)
                scanBlock(fr.body)
            case .forIn(let fi):
                scanExpr(fi.collection)
                scanBlock(fi.body)
            case .forCond(let fc):
                scanExpr(fc.cond)
                scanBlock(fc.body)
            case .deferStmt(_, let b): scanBlock(b)
            case .throwStmt(let e): scanExpr(e)
            case .breakStmt, .continueStmt: break
        }
    }

    private mutating func scanExpr(_ expr: Expr) {
        switch expr {
            case .genericType(let n, let args):
                note(name: n, args: args)
                for a in args { scanType(a) }
            case .call(let callee, let gArgs, let args):
                if case .ident(let n) = callee {
                    if !gArgs.isEmpty {
                        note(name: n, args: gArgs)
                    } else if n == "Array", args.count == 1 {
                        note(name: "Array", args: [inferGenericElemType(args[0].value)])
                    }
                }
                scanExpr(callee)
                for a in gArgs { scanType(a) }
                for a in args { scanExpr(a.value) }
            case .member(let b, _): scanExpr(b)
            case .index(let b, let i):
                scanExpr(b)
                scanExpr(i)
            case .slice(let b, let s, let e, _):
                scanExpr(b)
                if let s { scanExpr(s) }
                if let e { scanExpr(e) }
            case .arrayLit(let elems):
                if let sp = elems.first(where: {
                    guard case .spread = $0 else { return false }
                    return true
                }),
                    case .spread(let inner) = sp
                {
                    note(name: "Array", args: [inferGenericElemType(inner)])
                }
                for e in elems { scanExpr(e) }
            case .dictLit(let entries):
                note(name: "Dictionary", args: [.named(name: "u64", args: []), .named(name: "u64", args: [])])
                for entry in entries {
                    scanExpr(entry.key)
                    scanExpr(entry.value)
                }
            case .range(let lo, let hi, _):
                scanExpr(lo)
                scanExpr(hi)
            case .spread(let inner):
                scanExpr(inner)
            case .binary(_, let l, let r):
                scanExpr(l)
                scanExpr(r)
            case .unary(_, let i), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i), .tryExpr(let i),
                .tryPropagate(let i):
                scanExpr(i)
            case .doCatch(let b, _, let c):
                scanBlock(b)
                scanBlock(c)
            case .cast(let i, let t):
                scanExpr(i)
                scanType(t)
            case .ifExpr(let c, let t, let e):
                scanExpr(c)
                scanBlock(t)
                if let e { scanBlock(e) }
            case .switchExpr(let s, let arms):
                scanExpr(s)
                for arm in arms { scanBlock(arm.body) }
            case .block(let b), .closure(_, let b): scanBlock(b)
            default: break
        }
    }
}

private struct GenericInstantiator {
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
                isPublic: $0.isPublic,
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
            isObservable: template.isObservable,
            isLocal: template.isLocal,
            isImportedSpecialization: isImportedSpecialization,
            isolation: template.isolation,
            name: specName,
            genericParams: [],
            conformances: template.conformances,
            typeAliases: template.typeAliases.mapValues(substType),
            fields: newFields,
            methods: template.methods.map(substMethod)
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
                isVariadic: $0.isVariadic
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
            body: ComptimeFolder.foldBlock(substBlock(m.body), constMethods: constMethods)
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
            case .deferStmt(let onErr, let b):
                return .deferStmt(onError: onErr, body: substBlock(b))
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

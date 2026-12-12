internal import AlParse

/// Compile-time generic & comptime-parameter struct monomorphization
/// (`Box<u32>` -> `Box__u32`, `Atomic<u64>` -> `Atomic__u64`, `Taquin<3>` -> `Taquin__3`, `Taquin<4>` -> `Taquin__4`)
/// — zero boxing, zero runtime dispatch, zero runtime division for power-of-two comptime constants!
extension Checker {
    static func specializedStructName(_ base: String, args: [TypeExpr]) -> String? {
        guard !args.isEmpty else { return nil }
        var parts: [String] = []
        for arg in args {
            switch arg {
                case .intConstant(let v):
                    parts.append("\(v)")
                case .named(let n, let inner) where inner.isEmpty:
                    if n.count == 1, n.first?.isUppercase == true { return nil }
                    parts.append(n)
                default:
                    return nil
            }
        }
        return "\(base)__\(parts.joined(separator: "__"))"
    }

    static func collectSpecializedStructs(from module: ModuleFile) -> [StructDecl] {
        var templates: [String: StructDecl] = [:]
        for decl in module.declarations {
            if case .structDecl(let s) = decl, !s.genericParams.isEmpty {
                templates[s.name] = s
            }
        }
        guard !templates.isEmpty else { return [] }

        var scanner = GenericScanner(templates: templates)
        scanner.scan(module: module)

        // Fixed-point transitive discovery: e.g. `TaquinSolver<4>` instantiates `Taquin<4>`!
        var built: [String: StructDecl] = [:]
        while built.count < scanner.instantiations.count {
            let pending = scanner.instantiations.keys.sorted().filter { built[$0] == nil }
            for specName in pending {
                guard let entry = scanner.instantiations[specName] else { continue }
                let specDecl = GenericInstantiator(template: entry.template, specName: specName, args: entry.args)
                    .build()
                built[specName] = specDecl
                for m in specDecl.methods { scanner.scanFn(m) }
            }
        }
        return built.keys.sorted().compactMap { built[$0] }
    }

    static func verifyProtocolConformances(
        typeConformances: [String: [TypeExpr]],
        protocols: [String: ProtocolDecl],
        fnSigs: [String: FunctionSignature],
        into diagnostics: inout [CheckDiagnostic]
    ) {
        func allRequirements(of protoName: String, visited: inout Set<String>) -> [(String, FunctionDecl)] {
            guard visited.insert(protoName).inserted, let proto = protocols[protoName] else { return [] }
            var out = proto.requirements.map { (protoName, $0) }
            for parent in proto.inheritedProtocols {
                if case .named(let parentName, _) = parent {
                    out.append(contentsOf: allRequirements(of: parentName, visited: &visited))
                }
            }
            return out
        }
        for (typeName, protos) in typeConformances.sorted(by: { $0.key < $1.key }) {
            for protoExpr in protos {
                guard case .named(let protoName, _) = protoExpr else { continue }
                var visited: Set<String> = []
                for (origin, req) in allRequirements(of: protoName, visited: &visited)
                where fnSigs["\(typeName).\(req.name)"] == nil {
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "type '\(typeName)' does not conform to protocol '\(origin)': missing method '\(req.name)'",
                            functionName: typeName
                        )
                    )
                }
            }
        }
    }

    static func resolveType(
        _ expr: TypeExpr,
        linearTypes: Set<String>,
        enumNames: Set<String> = [],
        fn: String,
        into diagnostics: inout [CheckDiagnostic]
    ) -> AlType {
        switch expr {
            case .secret(let inner):
                return .secret(
                    resolveType(inner, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                )
            case .linear(let inner):
                if case .named(let name, _) = inner { return .linear(name) }
                return .linear("Linear")
            case .optional(let inner):
                return resolveType(inner, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
            case .comptimeFun, .fnType:
                return .void
            case .intConstant:
                return .usize
            case .named(let name, let args):
                return resolveNamedType(
                    name,
                    args: args,
                    linearTypes: linearTypes,
                    enumNames: enumNames,
                    fn: fn,
                    into: &diagnostics
                )
        }
    }

    private static func resolveNamedType(
        _ name: String,
        args: [TypeExpr],
        linearTypes: Set<String>,
        enumNames: Set<String>,
        fn: String,
        into diagnostics: inout [CheckDiagnostic]
    ) -> AlType {
        if name == "Shared" || name == "Arena" {
            for arg in args {
                let resolved = resolveType(
                    arg,
                    linearTypes: linearTypes,
                    enumNames: enumNames,
                    fn: fn,
                    into: &diagnostics
                )
                if resolved.isLinear {
                    diagnostics.append(
                        CheckDiagnostic(
                            message: "cannot store linear type inside '\(name)' (requires 'Free' kind)",
                            functionName: fn
                        )
                    )
                }
            }
        }
        switch name {
            case "bool": return .bool
            case "u8": return .u8
            case "u16": return .u16
            case "u32": return .u32
            case "u64": return .u64
            case "usize": return .usize
            case "i32": return .i32
            case "i64": return .i64
            case "Span":
                let elem =
                    args.first.map {
                        resolveType($0, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                    } ?? .u8
                return .span(elem)
            default:
                if enumNames.contains(name) { return .enumType(name) }
                if let spec = specializedStructName(name, args: args) {
                    return linearTypes.contains(name) ? .linear(spec) : .structType(spec)
                }
                return linearTypes.contains(name) ? .linear(name) : .structType(name)
        }
    }
}

private struct GenericScanner {
    let templates: [String: StructDecl]
    var instantiations: [String: (template: StructDecl, args: [TypeExpr])] = [:]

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
                case .protocolDecl, .sessionDecl, .comptimeBlock: break
            }
        }
    }

    mutating func scanFn(_ fn: FunctionDecl) {
        for p in fn.params { scanType(p.type) }
        if let r = fn.returnType { scanType(r) }
        scanBlock(fn.body)
    }

    private mutating func scanType(_ ty: TypeExpr) {
        switch ty {
            case .named(let n, let args):
                note(name: n, args: args)
                for a in args { scanType(a) }
            case .optional(let i), .secret(let i), .linear(let i):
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
            case .letBind(_, let ty, let v), .asyncLetBind(_, let ty, let v), .varBind(_, let ty, let v):
                if let ty { scanType(ty) }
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
            case .forCond(let fc):
                scanExpr(fc.cond)
                scanBlock(fc.body)
            case .deferStmt(_, let b): scanBlock(b)
            case .breakStmt, .continueStmt: break
        }
    }

    private mutating func scanExpr(_ expr: Expr) {
        switch expr {
            case .genericType(let n, let args):
                note(name: n, args: args)
                for a in args { scanType(a) }
            case .call(let callee, let gArgs, let args):
                if case .ident(let n) = callee { note(name: n, args: gArgs) }
                scanExpr(callee)
                for a in gArgs { scanType(a) }
                for a in args { scanExpr(a.value) }
            case .member(let b, _): scanExpr(b)
            case .index(let b, let i):
                scanExpr(b)
                scanExpr(i)
            case .binary(_, let l, let r):
                scanExpr(l)
                scanExpr(r)
            case .unary(_, let i), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i), .tryPropagate(let i):
                scanExpr(i)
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
    let specType: TypeExpr

    init(template: StructDecl, specName: String, args: [TypeExpr]) {
        self.template = template
        self.specName = specName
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
            isPublic: template.isPublic,
            isLinear: template.isLinear,
            isPacked: template.isPacked,
            isolation: template.isolation,
            name: specName,
            genericParams: [],
            conformances: template.conformances,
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
                defaultValue: $0.defaultValue
            )
        }
        return FunctionDecl(
            isPublic: m.isPublic,
            isNative: m.isNative,
            nativeABI: m.nativeABI,
            isAsync: m.isAsync,
            isThrows: m.isThrows,
            isolation: m.isolation,
            target: m.target,
            name: m.name,
            genericParams: [],
            params: newParams,
            returnType: m.returnType.map(substType),
            spec: m.spec.map(substSpec),
            body: ComptimeFolder.foldBlock(substBlock(m.body))
        )
    }

    private func substSpec(_ spec: SpecBlock) -> SpecBlock {
        SpecBlock(
            effects: spec.effects,
            requires: spec.requires.map { ComptimeFolder.foldExpr(substExpr($0)) },
            ensures: spec.ensures.map { ComptimeFolder.foldExpr(substExpr($0)) },
            invariants: spec.invariants.map { ComptimeFolder.foldExpr(substExpr($0)) },
            limits: spec.limits.map { ComptimeFolder.foldExpr(substExpr($0)) },
            proves: spec.proves.map { ComptimeFolder.foldExpr(substExpr($0)) }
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
                let newArgs = callArgs.map { CallArg(label: $0.label, mode: $0.mode, value: substExpr($0.value)) }
                return .call(callee: newCallee, genericArgs: mappedG, args: newArgs)
            case .member(let b, let m): return .member(base: substExpr(b), name: m)
            case .index(let b, let i): return .index(base: substExpr(b), index: substExpr(i))
            case .binary(let op, let l, let r): return .binary(op, substExpr(l), substExpr(r))
            case .unary(let op, let i): return .unary(op, substExpr(i))
            case .moveExpr(let i): return .moveExpr(substExpr(i))
            case .mutExpr(let i): return .mutExpr(substExpr(i))
            case .awaitExpr(let i): return .awaitExpr(substExpr(i))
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

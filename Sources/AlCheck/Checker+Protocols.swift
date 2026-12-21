internal import AlParse
internal import Foundation

extension Checker {
    /// Applies protocol default method bodies (substituting `Self` and `associatedtype` bindings),
    /// resolves `associatedtype` references in struct methods, and monomorphizes generic struct methods
    /// (`shape.fill<LinearGradient>(grad)` or inferred `shape.fill(grad)`).
    static func normalizeProtocolsAndGenericMethods(
        _ module: ModuleFile,
        diagnostics: inout [CheckDiagnostic]
    ) -> ModuleFile {
        var protocols: [String: ProtocolDecl] = [:]
        var extendConformances: [String: [TypeExpr]] = [:]
        var structConformances: [String: [TypeExpr]] = [:]
        var structAliases: [String: [String: TypeExpr]] = [:]

        for decl in module.declarations {
            switch decl {
                case .protocolDecl(let p):
                    protocols[p.name] = p
                case .structDecl(let sd):
                    structConformances[sd.name, default: []].append(contentsOf: sd.conformances)
                    structAliases[sd.name] = sd.typeAliases
                case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                    extendConformances[ext.targetTypeName, default: []].append(contentsOf: ext.conformances)
                default:
                    break
            }
        }

        // Strip pure protocol extensions once their default methods are collected for synthesis.
        // Substitute `Self` inside `extend Proto { ... }` BEFORE `normalizeInitializers` rewrites `Self` to `Proto`!
        let protoExtMethodsMap = collectProtocolExtensionMethods(in: module.declarations, protocols: protocols)
        let protocolExtMethods = protoExtMethodsMap
        var allConf = mergeConformances(structConformances, extendConformances)
        registerBuiltInConformances(into: &allConf)
        let methodsByType = collectMethodsByType(in: module.declarations, protocols: protocols)

        var removedBeforeLocal = 0
        var decls: [Decl] = []
        decls.reserveCapacity(module.declarations.count)
        for (idx, decl) in module.declarations.enumerated() {
            if case .extendDecl(let ext) = decl, protocols[ext.targetTypeName] != nil {
                if idx < module.localDeclStartIndex { removedBeforeLocal += 1 }
                continue
            }
            guard case .structDecl(let sd) = decl, sd.genericParams.isEmpty else {
                decls.append(decl)
                continue
            }
            let allProtos = (structConformances[sd.name] ?? []) + (extendConformances[sd.name] ?? [])
            guard !allProtos.isEmpty else {
                decls.append(decl)
                continue
            }
            let expanded = synthesizeProtocolDefaults(
                for: sd,
                conformances: allProtos,
                protocols: protocols,
                protocolExtMethods: protocolExtMethods,
                allTypeConformances: allConf,
                diagnostics: &diagnostics
            )
            decls.append(.structDecl(expanded))
        }
        decls.append(
            contentsOf: synthesizeNonStructProtocolDefaults(
                extendConformances: extendConformances,
                structConformances: structConformances,
                methodsByType: methodsByType,
                protocols: protocols,
                protocolExtMethods: protocolExtMethods
            )
        )

        // 2. Collect & monomorphize generic methods on concrete structs (`fun fill<S: ShapeStyle>(self, _ s: S)`).
        decls = specializeGenericStructMethods(
            in: decls,
            typeConformances: allConf,
            diagnostics: &diagnostics
        )
        // 3. Monomorphize zero-boxing opaque return types (`-> some View`).
        let confNames: [String: Set<String>] = allConf.mapValues { list in
            Set(inheritedProtocolClosure(from: list, protocols: protocols))
        }
        decls = resolveOpaqueReturnTypes(in: decls, conformances: confNames, diagnostics: &diagnostics)

        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: decls,
            syntax: module.syntax,
            localDeclStartIndex: max(0, module.localDeclStartIndex - removedBeforeLocal),
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    /// Evaluates conditional `extend Box<T>: Proto where T: OtherProto` clauses against each
    /// specialized struct `Box__Concrete`, attaching conformances, methods & protocol extension defaults
    /// ONLY when all `where` constraints hold (including transitive protocol inheritance)!
    static func applyConditionalExtensions(
        module: ModuleFile,
        specializedStructs: inout [StructDecl],
        typeConformances: inout [String: [TypeExpr]],
        protocols: [String: ProtocolDecl] = [:],
        protocolExtMethods: [String: [FunctionDecl]] = [:]
    ) {
        let conditionalExts = module.declarations.compactMap { decl -> ExtendDecl? in
            guard case .extendDecl(let ext) = decl, !ext.genericParams.isEmpty || !ext.whereConstraints.isEmpty else {
                return nil
            }
            return ext
        }
        guard !conditionalExts.isEmpty else { return }

        var templateParams: [String: [String]] = [:]
        for decl in module.declarations {
            if case .structDecl(let s) = decl, !s.genericParams.isEmpty {
                templateParams[s.name] = s.genericParams.map(\.name)
            }
        }

        for idx in specializedStructs.indices {
            let spec = specializedStructs[idx]
            for ext in conditionalExts {
                guard spec.name.hasPrefix("\(ext.targetTypeName)__"),
                    let paramNames = templateParams[ext.targetTypeName]
                else { continue }
                let suffix = String(spec.name.dropFirst(ext.targetTypeName.count + 2))
                let argParts = suffix.components(separatedBy: "__")
                guard argParts.count == paramNames.count else { continue }
                let binding = Dictionary(uniqueKeysWithValues: zip(paramNames, argParts))
                let satisfied = ext.whereConstraints.allSatisfy { wc in
                    guard let concreteArg = binding[wc.typeParam] else { return false }
                    return conformsTransitively(
                        typeName: concreteArg,
                        to: wc.protocolName,
                        typeConformances: typeConformances,
                        protocols: protocols
                    )
                }
                guard satisfied else { continue }
                typeConformances[spec.name, default: []].append(contentsOf: ext.conformances)
                let substMap = Dictionary(
                    uniqueKeysWithValues: binding.map { ($0.key, TypeExpr.named(name: $0.value, args: [])) }
                )
                let extraMethods = ext.methods.map {
                    substituteTypesInFunction($0, selfName: spec.name, aliases: substMap)
                }
                var mergedMethods = spec.methods
                var existingNames = Set(mergedMethods.map(\.name))
                for m in extraMethods where !existingNames.contains(m.name) {
                    existingNames.insert(m.name)
                    mergedMethods.append(m)
                }
                let protoDefaults = synthesizeProtocolDefaultMethods(
                    for: spec.name,
                    existingMethodNames: existingNames,
                    conformances: spec.conformances + ext.conformances,
                    typeAliases: spec.typeAliases,
                    protocols: protocols,
                    protocolExtMethods: protocolExtMethods
                )
                mergedMethods.append(contentsOf: protoDefaults)
                specializedStructs[idx] = StructDecl(
                    visibility: spec.visibility,
                    isLinear: spec.isLinear,
                    isPacked: spec.isPacked,
                    isLocal: spec.isLocal,
                    isImportedSpecialization: spec.isImportedSpecialization,
                    isolation: spec.isolation,
                    name: spec.name,
                    genericParams: spec.genericParams,
                    conformances: spec.conformances + ext.conformances,
                    typeAliases: spec.typeAliases,
                    fields: spec.fields,
                    methods: mergedMethods,
                    invariants: spec.invariants
                )
            }
        }
    }

    private static func mergeConformances(
        _ a: [String: [TypeExpr]],
        _ b: [String: [TypeExpr]]
    ) -> [String: [TypeExpr]] {
        var out = a
        for (k, v) in b { out[k, default: []].append(contentsOf: v) }
        return out
    }

    private static func synthesizeProtocolDefaults(
        for sd: StructDecl,
        conformances: [TypeExpr],
        protocols: [String: ProtocolDecl],
        protocolExtMethods: [String: [FunctionDecl]],
        allTypeConformances: [String: [TypeExpr]],
        diagnostics: inout [CheckDiagnostic]
    ) -> StructDecl {
        var visited: Set<String> = []
        var assocReqs: [(proto: String, assoc: AssociatedTypeDecl)] = []

        func collect(_ protoName: String) {
            guard visited.insert(protoName).inserted, let proto = protocols[protoName] else { return }
            for parent in proto.inheritedProtocols {
                if case .named(let pn, _) = parent { collect(pn) }
            }
            for a in proto.associatedTypes { assocReqs.append((protoName, a)) }
        }
        for c in conformances {
            if case .named(let pn, _) = c { collect(pn) }
        }

        // Validate associated type bindings & constraints (transitively across protocol inheritance).
        for (protoName, assoc) in assocReqs {
            guard let bound = sd.typeAliases[assoc.name] else {
                diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "type '\(sd.name)' does not conform to protocol '\(protoName)': missing associated type '\(assoc.name)'",
                        functionName: sd.name
                    )
                )
                continue
            }
            if let constraint = assoc.constraint, case .named(let cProto, _) = constraint,
                case .named(let boundName, _) = bound
            {
                let ok = conformsTransitively(
                    typeName: boundName,
                    to: cProto,
                    typeConformances: allTypeConformances,
                    protocols: protocols
                )
                if !ok {
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "associated type '\(sd.name).\(assoc.name)' ('\(boundName)') does not conform to protocol '\(cProto)'",
                            functionName: sd.name
                        )
                    )
                }
            }
        }

        // Substitute Self & associated types in struct's own methods first.
        var methods = sd.methods.map { substituteTypesInFunction($0, selfName: sd.name, aliases: sd.typeAliases) }
        let existingNames = Set(methods.map(\.name))

        // Copy default protocol methods (both inline requirements with bodies & `extend Proto { ... }` defaults).
        methods.append(
            contentsOf: synthesizeProtocolDefaultMethods(
                for: sd.name,
                existingMethodNames: existingNames,
                conformances: conformances,
                typeAliases: sd.typeAliases,
                protocols: protocols,
                protocolExtMethods: protocolExtMethods
            )
        )

        return StructDecl(
            visibility: sd.visibility,
            isLinear: sd.isLinear,
            isPacked: sd.isPacked,
            isLocal: sd.isLocal,
            isolation: sd.isolation,
            name: sd.name,
            genericParams: sd.genericParams,
            conformances: sd.conformances,
            typeAliases: sd.typeAliases,
            fields: sd.fields,
            methods: methods,
            invariants: sd.invariants
        )
    }

    static func substituteTypesInFunction(
        _ fn: FunctionDecl,
        selfName: String,
        aliases: [String: TypeExpr]
    ) -> FunctionDecl {
        var map = aliases
        map["Self"] = .named(name: selfName, args: [])
        let newParams = fn.params.map { p in
            let pType: TypeExpr = p.name == "self" ? .named(name: selfName, args: []) : substTypeExpr(p.type, map: map)
            return ParamDecl(
                externalLabel: p.externalLabel,
                name: p.name,
                mode: p.mode,
                type: pType,
                defaultValue: p.defaultValue,
                isGhost: p.isGhost,
                isVariadic: p.isVariadic,
                isSendable: p.isSendable
            )
        }
        let newRet = fn.returnType.map { substTypeExpr($0, map: map) }
        let newBody = substBlockTypes(fn.body, map: map)
        return FunctionDecl(
            visibility: fn.visibility,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType.map { substTypeExpr($0, map: map) },
            isolation: fn.isolation,
            target: fn.target,
            name: fn.name,
            genericParams: fn.genericParams,
            params: newParams,
            returnType: newRet,
            spec: fn.spec,
            body: newBody,
            isStatic: fn.isStatic,
            attributes: fn.attributes
        )
    }

    static func substTypeExpr(_ ty: TypeExpr, map: [String: TypeExpr]) -> TypeExpr {
        switch ty {
            case .named(let n, let args):
                if args.isEmpty, let rep = map[n] { return rep }
                return .named(name: n, args: args.map { substTypeExpr($0, map: map) })
            case .optional(let i): return .optional(substTypeExpr(i, map: map))
            case .secret(let i): return .secret(substTypeExpr(i, map: map))
            case .untrusted(let i): return .untrusted(substTypeExpr(i, map: map))
            case .linear(let i): return .linear(substTypeExpr(i, map: map))
            case .tuple(let es):
                return .tuple(es.map { TupleTypeElement(label: $0.label, type: substTypeExpr($0.type, map: map)) })
            case .comptimeFun(let ps, let r):
                return .comptimeFun(
                    params: ps.map { substTypeExpr($0, map: map) },
                    result: substTypeExpr(r, map: map)
                )
            case .fnType(let i, let a, let t, let ps, let r):
                return .fnType(
                    isolation: i,
                    isAsync: a,
                    isThrows: t,
                    params: ps.map { substTypeExpr($0, map: map) },
                    result: substTypeExpr(r, map: map)
                )
            case .intConstant:
                return ty
        }
    }

    private static func substBlockTypes(_ block: BlockExpr, map: [String: TypeExpr]) -> BlockExpr {
        let stmts = block.statements.map { stmt -> Stmt in
            switch stmt {
                case .letBind(let n, let ty, let v):
                    return .letBind(
                        name: n,
                        type: ty.map { substTypeExpr($0, map: map) },
                        value: substExprTypes(v, map: map)
                    )
                case .varBind(let n, let ty, let v):
                    return .varBind(
                        name: n,
                        type: ty.map { substTypeExpr($0, map: map) },
                        value: substExprTypes(v, map: map)
                    )
                case .asyncLetBind(let n, let ty, let v):
                    return .asyncLetBind(
                        name: n,
                        type: ty.map { substTypeExpr($0, map: map) },
                        value: substExprTypes(v, map: map)
                    )
                case .ghostBind(let n, let ty, let v):
                    return .ghostBind(
                        name: n,
                        type: ty.map { substTypeExpr($0, map: map) },
                        value: substExprTypes(v, map: map)
                    )
                case .assign(let t, let op, let v):
                    return .assign(target: t, op: op, value: substExprTypes(v, map: map))
                case .memberAssign(let t, let f, let op, let v):
                    return .memberAssign(target: t, field: f, op: op, value: substExprTypes(v, map: map))
                case .returnStmt(let v): return .returnStmt(v.map { substExprTypes($0, map: map) })
                case .expr(let e): return .expr(substExprTypes(e, map: map))
                default: return stmt
            }
        }
        return BlockExpr(statements: stmts, trailingExpr: block.trailingExpr.map { substExprTypes($0, map: map) })
    }

    private static func substExprTypes(_ expr: Expr, map: [String: TypeExpr]) -> Expr {
        switch expr {
            case .ident(let n):
                if let rep = map[n], case .named(let rn, let inner) = rep, inner.isEmpty { return .ident(rn) }
                return expr
            case .call(let callee, let gArgs, let args):
                return .call(
                    callee: substExprTypes(callee, map: map),
                    genericArgs: gArgs.map { substTypeExpr($0, map: map) },
                    args: args.map {
                        CallArg(label: $0.label, mode: $0.mode, value: substExprTypes($0.value, map: map))
                    }
                )
            case .member(let base, let name): return .member(base: substExprTypes(base, map: map), name: name)
            case .binary(let op, let l, let r):
                return .binary(op, substExprTypes(l, map: map), substExprTypes(r, map: map))
            case .unary(let op, let i): return .unary(op, substExprTypes(i, map: map))
            case .cast(let i, let ty): return .cast(substExprTypes(i, map: map), substTypeExpr(ty, map: map))
            case .ifExpr(let c, let tb, let eb):
                return .ifExpr(
                    cond: substExprTypes(c, map: map),
                    thenBranch: substBlockTypes(tb, map: map),
                    elseBranch: eb.map { substBlockTypes($0, map: map) }
                )
            default: return expr
        }
    }
}

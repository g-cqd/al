internal import AlParse
internal import Foundation

extension Checker {
    static func checkFunctionBodies(
        _ checkableFns: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        module: ModuleFile,
        tables: ModuleTables,
        visibility: (localNames: Set<String>, hiddenFields: [String: Set<String>], privateFunctions: Set<String>),
        into diagnostics: inout [CheckDiagnostic]
    ) -> (
        callEdges: [String: Set<String>], unguardedCallEdges: [String: Set<String>],
        conditions: [String: ConditionValues]
    ) {
        var callEdges: [String: Set<String>] = [:]
        var unguardedCallEdges: [String: Set<String>] = [:]
        var conditions: [String: ConditionValues] = [:]
        let booleans = constantBooleans(checkableFns)
        for item in checkableFns where !item.fn.isNative {
            var ctx = makeContext(
                fn: item.fn,
                qualifiedName: item.qualified,
                enclosingType: item.enclosing,
                policy: module.policy,
                tables: tables
            )
            ctx.constantBooleans = booleans
            if isLocalFunction(item.qualified, localNames: visibility.localNames) {
                ctx.foreignHiddenFields = visibility.hiddenFields
                ctx.foreignPrivateFunctions = visibility.privateFunctions
            }
            checkFunctionHeader(item.fn, module: module, ctx: &ctx)
            if item.fn.genericParams.isEmpty {
                checkFunctionBodyAndLeaks(item.fn, ctx: &ctx)
            }
            diagnostics.append(contentsOf: ctx.diagnostics)
            callEdges[item.qualified, default: []].formUnion(ctx.resolvedCallees)
            unguardedCallEdges[item.qualified, default: []].formUnion(ctx.resolvedUnguardedCallees)
            if !ctx.conditionValues.isEmpty { conditions[item.qualified, default: []] += ctx.conditionValues }
        }
        return (callEdges, unguardedCallEdges, conditions)
    }

    static func collectDeclarationMetadata(_ decl: Decl, into meta: inout ModuleMetadata) {
        switch decl {
            case .structDecl(let s):
                if s.isLinear { meta.linearTypes.insert(s.name) }
                meta.registerStructLayout(
                    name: s.name,
                    fields: s.fields,
                    isPacked: s.isPacked,
                    isLocal: s.isLocal
                )
                meta.typeConformances[s.name, default: []].append(contentsOf: s.conformances)
                for m in s.methods { meta.registerFn(m, qualifiedName: "\(s.name).\(m.name)", enclosingType: s.name) }
            case .enumDecl(let e):
                if e.isLinear { meta.linearTypes.insert(e.name) }
                meta.registerEnumLayout(e)
                if !e.conformances.isEmpty {
                    meta.typeConformances[e.name, default: []].append(contentsOf: e.conformances)
                } else if let raw = e.rawType {
                    meta.typeConformances[e.name, default: []].append(raw)
                }
                for m in e.methods { meta.registerFn(m, qualifiedName: "\(e.name).\(m.name)", enclosingType: e.name) }
            case .actorDecl(let a):
                meta.actorTypes.insert(a.name)
                meta.registerStructLayout(name: a.name, fields: a.fields, isActor: true)
                meta.typeConformances[a.name, default: []].append(contentsOf: a.conformances)
                for m in a.methods { meta.registerFn(m, qualifiedName: "\(a.name).\(m.name)", enclosingType: a.name) }
            case .protocolDecl(let p):
                meta.protocols[p.name] = p
            case .extendDecl(let ext):
                guard ext.genericParams.isEmpty && ext.whereConstraints.isEmpty else { break }
                meta.typeConformances[ext.targetTypeName, default: []].append(contentsOf: ext.conformances)
                for m in ext.methods {
                    meta.registerFn(
                        m,
                        qualifiedName: "\(ext.targetTypeName).\(m.name)",
                        enclosingType: ext.targetTypeName
                    )
                }
            case .function(let f):
                meta.registerFn(f, qualifiedName: f.name)
            case .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias, .macroDecl:
                break
        }
    }

    static func collectCheckableFunctions(
        from declarations: [Decl],
        specialized: [StructDecl] = []
    ) -> [(qualified: String, enclosing: String?, fn: FunctionDecl)] {
        var out: [(String, String?, FunctionDecl)] = []
        for decl in declarations {
            switch decl {
                case .function(let fn): out.append((fn.name, nil, fn))
                case .structDecl(let s):
                    guard !requiresSpecialization(s) else { continue }
                    for m in s.methods { out.append(("\(s.name).\(m.name)", s.name, m)) }
                case .enumDecl(let e):
                    for m in e.methods { out.append(("\(e.name).\(m.name)", e.name, m)) }
                case .actorDecl(let a):
                    for m in a.methods { out.append(("\(a.name).\(m.name)", a.name, m)) }
                case .extendDecl(let ext):
                    guard ext.genericParams.isEmpty && ext.whereConstraints.isEmpty else { continue }
                    for m in ext.methods { out.append(("\(ext.targetTypeName).\(m.name)", ext.targetTypeName, m)) }
                case .protocolDecl, .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias, .macroDecl:
                    break
            }
        }
        for s in specialized {
            for m in s.methods { out.append(("\(s.name).\(m.name)", s.name, m)) }
        }
        return out
    }

    struct ModuleTables {
        let linearTypes: Set<String>
        let actorTypes: Set<String>
        let consumingMethods: Set<String>
        let ctFunctions: Set<String>
        let enumNames: Set<String>
        let fnSigs: [String: FunctionSignature]
        let fnIsolation: [String: ActorIsolation]
        let structLayouts: [String: StructLayout]
        let enumLayouts: [String: EnumLayout]
        let unsafeSendable: Set<String>
        let concurrency: ConcurrencyDeclarations
        let structInvariants: [String: [Expr]]
        let invariantFields: [String: Set<String>]
    }

    static func makeContext(
        fn: FunctionDecl,
        qualifiedName: String,
        enclosingType: String?,
        policy: SafetyPolicy,
        tables: ModuleTables
    ) -> FunctionContext {
        let effects = Set(fn.spec?.effects ?? [])
        let thrownTy = tables.fnSigs[qualifiedName]?.thrownType ?? (fn.isThrows ? .i32 : nil)
        let effectiveIsolation: ActorIsolation =
            if fn.isolation == .inherited, let enc = enclosingType, tables.actorTypes.contains(enc) {
                .actor(enc)
            } else {
                fn.isolation
            }
        var ctx = FunctionContext(
            policy: policy,
            isCT: effects.contains(.constantTime),
            isUnsafe: effects.contains(.unsafe),
            allowsDiv: effects.contains(.div),
            isAsync: fn.isAsync || effects.contains(.async),
            thrownType: thrownTy,
            isolation: effectiveIsolation,
            fnName: qualifiedName,
            enclosingType: enclosingType,
            linearTypes: tables.linearTypes,
            actorTypes: tables.actorTypes,
            consumingMethods: tables.consumingMethods,
            ctFunctions: tables.ctFunctions,
            fnSigs: tables.fnSigs,
            fnIsolation: tables.fnIsolation,
            structLayouts: tables.structLayouts,
            enumLayouts: tables.enumLayouts
        )
        ctx.unsafeSendable = tables.unsafeSendable
        ctx.declared = tables.concurrency
        ctx.structInvariants = tables.structInvariants
        ctx.invariantFields = tables.invariantFields
        for param in fn.params {
            let ty: AlType =
                if param.name == "self", let enc = enclosingType {
                    resolveEnclosingSelfType(enc, enumNames: tables.enumNames, linearTypes: tables.linearTypes)
                } else {
                    resolveType(
                        param.type,
                        linearTypes: tables.linearTypes,
                        enumNames: tables.enumNames,
                        fn: fn.name,
                        into: &ctx.diagnostics
                    )
                }
            ctx.env[param.name] = ty
            if param.isGhost {
                ctx.ghostBindings.insert(param.name)
            }
            if param.mode == .mut || param.mode == .out {
                ctx.mutParamNames.insert(param.name)
            } else if param.mode != .move {
                // An owned (`consuming` / `move`) parameter or receiver is the callee's own copy: like Swift's SE-0377
                // it may be written locally; the caller can't observe it and linear obligations still apply.
                ctx.immutableBindings.insert(param.name)
            }
            registerLinearParameter(param, type: ty, ctx: &ctx)
        }
        markPlainFunctionParameters(fn, ctx: &ctx)
        return ctx
    }
}

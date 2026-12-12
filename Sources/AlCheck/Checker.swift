public import AlParse

/// Static semantic, linearity (`Free`/`Linear`), secrecy (`secret` + `constant_time`),
/// safety-policy (`draft`/`safe`/`proven`/`sealed`), and loop-bound checker for `al`.
public enum Checker {
    struct FunctionContext {
        let policy: SafetyPolicy
        let isCT: Bool
        let allowsDiv: Bool
        let isAsync: Bool
        let isolation: ActorIsolation
        let fnName: String
        let enclosingType: String?
        let linearTypes: Set<String>
        let fnSigs: [String: FunctionSignature]
        let fnIsolation: [String: ActorIsolation]
        let structLayouts: [String: StructLayout]
        var inAwait: Bool = false
        var env: [String: AlType] = [:]
        var unconsumedLinear: Set<String> = []
        var consumedLinear: Set<String> = []
        var diagnostics: [CheckDiagnostic] = []

        mutating func error(_ message: String) {
            diagnostics.append(CheckDiagnostic(message: message, functionName: fnName))
        }
    }

    private struct ModuleMetadata {
        var linearTypes: Set<String> = [
            "Arena", "Socket", "SecretKey", "HandshakeProof", "VerifiedStream",
            "Lock", "ReadLock", "WriteLock", "Permit"
        ]
        var fnSigs: [String: FunctionSignature] = [:]
        var fnIsolation: [String: ActorIsolation] = [:]
        var structLayouts: [String: StructLayout] = [:]
        var protocols: [String: ProtocolDecl] = [:]
        var typeConformances: [String: [TypeExpr]] = [:]
        var diagnostics: [CheckDiagnostic] = []

        mutating func registerFn(_ f: FunctionDecl, qualifiedName: String, enclosingType: String? = nil) {
            let pTypes = f.params.map { param -> AlType in
                if param.name == "self", let enc = enclosingType {
                    return linearTypes.contains(enc) ? .linear(enc) : .structType(enc)
                }
                return Checker.resolveType(param.type, linearTypes: linearTypes, fn: qualifiedName, into: &diagnostics)
            }
            let rType =
                f.returnType.map {
                    Checker.resolveType($0, linearTypes: linearTypes, fn: qualifiedName, into: &diagnostics)
                }
                ?? .void
            fnSigs[qualifiedName] = FunctionSignature(params: pTypes, returnType: rType)
            fnIsolation[qualifiedName] = f.isolation
        }

        mutating func registerStructLayout(name: String, fields: [FieldDecl]) {
            let resolved = fields.map { field in
                StructFieldLayout(
                    name: field.name,
                    type: Checker.resolveType(field.type, linearTypes: linearTypes, fn: name, into: &diagnostics),
                    isMutable: field.isMutable
                )
            }
            structLayouts[name] = StructLayout(name: name, fields: resolved)
        }
    }

    public static func check(_ module: ModuleFile) -> CheckedModule {
        var meta = ModuleMetadata()
        let specializedStructs = collectSpecializedStructs(from: module)
        for decl in module.declarations {
            collectDeclarationMetadata(decl, into: &meta)
        }
        for specStruct in specializedStructs {
            collectDeclarationMetadata(.structDecl(specStruct), into: &meta)
        }
        verifyProtocolConformances(
            typeConformances: meta.typeConformances,
            protocols: meta.protocols,
            fnSigs: meta.fnSigs,
            into: &meta.diagnostics
        )

        let tables = ModuleTables(
            linearTypes: meta.linearTypes,
            fnSigs: meta.fnSigs,
            fnIsolation: meta.fnIsolation,
            structLayouts: meta.structLayouts
        )
        for item in collectCheckableFunctions(from: module.declarations) where !item.fn.isNative {
            var ctx = makeContext(
                fn: item.fn,
                qualifiedName: item.qualified,
                enclosingType: item.enclosing,
                policy: module.policy,
                tables: tables
            )
            checkFunctionHeader(item.fn, module: module, ctx: &ctx)
            _ = checkBlock(item.fn.body, ctx: &ctx)
            for leaked in ctx.unconsumedLinear.sorted() {
                ctx.error("linear value '\(leaked)' is never consumed before function exit")
            }
            meta.diagnostics.append(contentsOf: ctx.diagnostics)
        }

        return CheckedModule(
            module: module,
            diagnostics: meta.diagnostics,
            functionTypes: meta.fnSigs,
            structLayouts: meta.structLayouts,
            specializedStructs: specializedStructs
        )
    }

    private static func collectDeclarationMetadata(_ decl: Decl, into meta: inout ModuleMetadata) {
        switch decl {
            case .structDecl(let s):
                if s.isLinear { meta.linearTypes.insert(s.name) }
                meta.registerStructLayout(name: s.name, fields: s.fields)
                meta.typeConformances[s.name, default: []].append(contentsOf: s.conformances)
                for m in s.methods { meta.registerFn(m, qualifiedName: "\(s.name).\(m.name)", enclosingType: s.name) }
            case .enumDecl(let e):
                if e.isLinear { meta.linearTypes.insert(e.name) }
                for m in e.methods { meta.registerFn(m, qualifiedName: "\(e.name).\(m.name)", enclosingType: e.name) }
            case .actorDecl(let a):
                meta.registerStructLayout(name: a.name, fields: a.fields)
                meta.typeConformances[a.name, default: []].append(contentsOf: a.conformances)
                for m in a.methods { meta.registerFn(m, qualifiedName: "\(a.name).\(m.name)", enclosingType: a.name) }
            case .protocolDecl(let p):
                meta.protocols[p.name] = p
            case .extendDecl(let ext):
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
            case .comptimeBlock, .testDecl, .suiteDecl:
                break
        }
    }

    private static func verifyProtocolConformances(
        typeConformances: [String: [TypeExpr]],
        protocols: [String: ProtocolDecl],
        fnSigs: [String: FunctionSignature],
        into diagnostics: inout [CheckDiagnostic]
    ) {
        for (typeName, protos) in typeConformances.sorted(by: { $0.key < $1.key }) {
            for protoExpr in protos {
                guard case .named(let protoName, _) = protoExpr, let proto = protocols[protoName] else { continue }
                for req in proto.requirements where fnSigs["\(typeName).\(req.name)"] == nil {
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "type '\(typeName)' does not conform to protocol '\(protoName)': missing method '\(req.name)'",
                            functionName: typeName
                        )
                    )
                }
            }
        }
    }

    private static func collectCheckableFunctions(
        from declarations: [Decl]
    ) -> [(qualified: String, enclosing: String?, fn: FunctionDecl)] {
        var out: [(String, String?, FunctionDecl)] = []
        for decl in declarations {
            switch decl {
                case .function(let fn): out.append((fn.name, nil, fn))
                case .structDecl(let s):
                    for m in s.methods { out.append(("\(s.name).\(m.name)", s.name, m)) }
                case .enumDecl(let e):
                    for m in e.methods { out.append(("\(e.name).\(m.name)", e.name, m)) }
                case .actorDecl(let a):
                    for m in a.methods { out.append(("\(a.name).\(m.name)", a.name, m)) }
                case .extendDecl(let ext):
                    for m in ext.methods { out.append(("\(ext.targetTypeName).\(m.name)", ext.targetTypeName, m)) }
                case .protocolDecl, .comptimeBlock, .testDecl, .suiteDecl:
                    break
            }
        }
        return out
    }

    private struct ModuleTables {
        let linearTypes: Set<String>
        let fnSigs: [String: FunctionSignature]
        let fnIsolation: [String: ActorIsolation]
        let structLayouts: [String: StructLayout]
    }

    private static func makeContext(
        fn: FunctionDecl,
        qualifiedName: String,
        enclosingType: String?,
        policy: SafetyPolicy,
        tables: ModuleTables
    ) -> FunctionContext {
        let effects = Set(fn.spec?.effects ?? [])
        var ctx = FunctionContext(
            policy: policy,
            isCT: effects.contains(.constantTime),
            allowsDiv: effects.contains(.div),
            isAsync: fn.isAsync || effects.contains(.async),
            isolation: fn.isolation,
            fnName: qualifiedName,
            enclosingType: enclosingType,
            linearTypes: tables.linearTypes,
            fnSigs: tables.fnSigs,
            fnIsolation: tables.fnIsolation,
            structLayouts: tables.structLayouts
        )
        for param in fn.params {
            let ty: AlType =
                if param.name == "self", let enc = enclosingType {
                    tables.linearTypes.contains(enc) ? .linear(enc) : .structType(enc)
                } else {
                    resolveType(param.type, linearTypes: tables.linearTypes, fn: fn.name, into: &ctx.diagnostics)
                }
            ctx.env[param.name] = ty
            if ty.isLinear, param.mode == .move {
                ctx.unconsumedLinear.insert(param.name)
            }
        }
        return ctx
    }

    private static func checkFunctionHeader(_ fn: FunctionDecl, module: ModuleFile, ctx: inout FunctionContext) {
        // Note: `effects total` is the IMPLICIT DEFAULT of every function in `al` —
        // functions only declare `effects ...` inside `spec` when opting into non-total effects
        // (`alloc`, `io<Cap>`, `throws(E)`, `constant_time`, `div`, `async`, `unsafe`).
        let effects = Set(fn.spec?.effects ?? [])
        if module.policy >= .proven, fn.isPublic, fn.spec == nil {
            ctx.error("'\(module.policy)' module requires a 'spec { ... }' contract on public function '\(fn.name)'")
        }
        if module.policy == .sealed, effects.contains(.unsafe) {
            ctx.error("'sealed' module forbids 'unsafe' effect in '\(fn.name)'")
        }
        if module.isSeam, fn.isPublic, !fn.genericParams.isEmpty {
            ctx.error(
                "public function '\(fn.name)' exported across a 'seam' boundary cannot have open generic parameters"
            )
        }
    }

    static func resolveType(
        _ expr: TypeExpr,
        linearTypes: Set<String>,
        fn: String,
        into diagnostics: inout [CheckDiagnostic]
    ) -> AlType {
        switch expr {
            case .secret(let inner):
                return .secret(resolveType(inner, linearTypes: linearTypes, fn: fn, into: &diagnostics))
            case .linear(let inner):
                if case .named(let name, _) = inner { return .linear(name) }
                return .linear("Linear")
            case .optional(let inner):
                return resolveType(inner, linearTypes: linearTypes, fn: fn, into: &diagnostics)
            case .comptimeFun, .fnType:
                return .void
            case .intConstant:
                return .usize
            case .named(let name, let args):
                return resolveNamedType(name, args: args, linearTypes: linearTypes, fn: fn, into: &diagnostics)
        }
    }

    private static func resolveNamedType(
        _ name: String,
        args: [TypeExpr],
        linearTypes: Set<String>,
        fn: String,
        into diagnostics: inout [CheckDiagnostic]
    ) -> AlType {
        if name == "Shared" || name == "Arena" {
            for arg in args {
                let resolved = resolveType(arg, linearTypes: linearTypes, fn: fn, into: &diagnostics)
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
                    args.first.map { resolveType($0, linearTypes: linearTypes, fn: fn, into: &diagnostics) } ?? .u8
                return .span(elem)
            default:
                if let spec = specializedStructName(name, args: args) {
                    return linearTypes.contains(name) ? .linear(spec) : .structType(spec)
                }
                return linearTypes.contains(name) ? .linear(name) : .structType(name)
        }
    }
}

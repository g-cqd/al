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
        var inAwait: Bool = false
        var env: [String: AlType] = [:]
        var unconsumedLinear: Set<String> = []
        var consumedLinear: Set<String> = []
        var diagnostics: [CheckDiagnostic] = []

        mutating func error(_ message: String) {
            diagnostics.append(CheckDiagnostic(message: message, functionName: fnName))
        }
    }

    public static func check(_ module: ModuleFile) -> CheckedModule {
        var diagnostics: [CheckDiagnostic] = []
        var linearTypes: Set<String> = [
            "Arena", "Socket", "SecretKey", "HandshakeProof", "VerifiedStream",
            "Lock", "ReadLock", "WriteLock", "Permit"
        ]
        var fnSigs: [String: FunctionSignature] = [:]
        var fnIsolation: [String: ActorIsolation] = [:]

        func registerFn(_ f: FunctionDecl, qualifiedName: String) {
            let pTypes = f.params.map {
                resolveType($0.type, linearTypes: linearTypes, fn: qualifiedName, into: &diagnostics)
            }
            let rType =
                f.returnType.map { resolveType($0, linearTypes: linearTypes, fn: qualifiedName, into: &diagnostics) }
                ?? .void
            fnSigs[qualifiedName] = FunctionSignature(params: pTypes, returnType: rType)
            fnIsolation[qualifiedName] = f.isolation
        }

        for decl in module.declarations {
            switch decl {
                case .structDecl(let s):
                    if s.isLinear { linearTypes.insert(s.name) }
                    for m in s.methods { registerFn(m, qualifiedName: "\(s.name).\(m.name)") }
                case .enumDecl(let e):
                    if e.isLinear { linearTypes.insert(e.name) }
                    for m in e.methods { registerFn(m, qualifiedName: "\(e.name).\(m.name)") }
                case .actorDecl(let a):
                    for m in a.methods { registerFn(m, qualifiedName: "\(a.name).\(m.name)") }
                case .function(let f):
                    registerFn(f, qualifiedName: f.name)
                case .comptimeBlock, .testDecl, .suiteDecl:
                    break
            }
        }

        func checkFn(_ fn: FunctionDecl, qualifiedName: String, enclosingType: String?) {
            guard !fn.isNative else { return }
            var ctx = makeContext(
                fn: fn,
                qualifiedName: qualifiedName,
                enclosingType: enclosingType,
                policy: module.policy,
                tables: ModuleTables(linearTypes: linearTypes, fnSigs: fnSigs, fnIsolation: fnIsolation)
            )
            checkFunctionHeader(fn, module: module, ctx: &ctx)
            _ = checkBlock(fn.body, ctx: &ctx)
            for leaked in ctx.unconsumedLinear.sorted() {
                ctx.error("linear value '\(leaked)' is never consumed before function exit")
            }
            diagnostics.append(contentsOf: ctx.diagnostics)
        }

        for decl in module.declarations {
            switch decl {
                case .function(let fn):
                    checkFn(fn, qualifiedName: fn.name, enclosingType: nil)
                case .structDecl(let s):
                    for m in s.methods { checkFn(m, qualifiedName: "\(s.name).\(m.name)", enclosingType: s.name) }
                case .enumDecl(let e):
                    for m in e.methods { checkFn(m, qualifiedName: "\(e.name).\(m.name)", enclosingType: e.name) }
                case .actorDecl(let a):
                    for m in a.methods { checkFn(m, qualifiedName: "\(a.name).\(m.name)", enclosingType: a.name) }
                case .comptimeBlock, .testDecl, .suiteDecl:
                    break
            }
        }

        return CheckedModule(module: module, diagnostics: diagnostics, functionTypes: fnSigs)
    }

    private struct ModuleTables {
        let linearTypes: Set<String>
        let fnSigs: [String: FunctionSignature]
        let fnIsolation: [String: ActorIsolation]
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
            fnIsolation: tables.fnIsolation
        )
        for param in fn.params {
            let ty = resolveType(param.type, linearTypes: tables.linearTypes, fn: fn.name, into: &ctx.diagnostics)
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
                return linearTypes.contains(name) ? .linear(name) : .structType(name)
        }
    }
}

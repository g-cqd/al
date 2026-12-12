public import AlParse

/// Static semantic, linearity (`Free`/`Linear`), secrecy (`secret` + `constant_time`),
/// safety-policy (`draft`/`safe`/`proven`/`sealed`), and loop-bound checker for `al`.
public enum Checker {
    struct FunctionContext {
        let policy: SafetyPolicy
        let isCT: Bool
        let allowsDiv: Bool
        let fnName: String
        let linearTypes: Set<String>
        let fnSigs: [String: FunctionSignature]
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
        var linearTypes: Set<String> = ["Arena", "Socket", "SecretKey", "HandshakeProof", "VerifiedStream"]
        var fnSigs: [String: FunctionSignature] = [:]

        for decl in module.declarations {
            switch decl {
                case .structDecl(let s):
                    if s.isLinear { linearTypes.insert(s.name) }
                case .enumDecl(let e):
                    if e.isLinear { linearTypes.insert(e.name) }
                case .function(let f):
                    let pTypes = f.params.map {
                        resolveType($0.type, linearTypes: linearTypes, fn: f.name, into: &diagnostics)
                    }
                    let rType =
                        f.returnType.map { resolveType($0, linearTypes: linearTypes, fn: f.name, into: &diagnostics) }
                        ?? .void
                    fnSigs[f.name] = FunctionSignature(params: pTypes, returnType: rType)
                case .comptimeBlock, .testDecl:
                    break
            }
        }

        for decl in module.declarations {
            guard case .function(let fn) = decl, !fn.isExtern else { continue }
            var ctx = makeContext(fn: fn, module: module, linearTypes: linearTypes, fnSigs: fnSigs)
            checkFunctionHeader(fn, module: module, ctx: &ctx)
            _ = checkBlock(fn.body, ctx: &ctx)
            for leaked in ctx.unconsumedLinear.sorted() {
                ctx.error("linear value '\(leaked)' is never consumed before function exit")
            }
            diagnostics.append(contentsOf: ctx.diagnostics)
        }

        return CheckedModule(module: module, diagnostics: diagnostics, functionTypes: fnSigs)
    }

    private static func makeContext(
        fn: FunctionDecl,
        module: ModuleFile,
        linearTypes: Set<String>,
        fnSigs: [String: FunctionSignature]
    ) -> FunctionContext {
        let effects = Set(fn.spec?.effects ?? [])
        var ctx = FunctionContext(
            policy: module.policy,
            isCT: effects.contains(.constantTime),
            allowsDiv: effects.contains(.div),
            fnName: fn.name,
            linearTypes: linearTypes,
            fnSigs: fnSigs
        )
        for param in fn.params {
            let ty = resolveType(param.type, linearTypes: linearTypes, fn: fn.name, into: &ctx.diagnostics)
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
            case .comptimeFun:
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

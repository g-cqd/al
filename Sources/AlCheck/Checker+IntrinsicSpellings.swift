internal import AlParse

/// Swift-style spellings of compiler intrinsics. Source code writes `ConstantTime.beginTimingSafe()`,
/// `UnsafeRawBuffer.stride<T>()` or `ConstantTime.select(c, a, b)`; the code generators and the verifier know the
/// intrinsics by their internal names (`begin_timing_safe`, `elem_size`, `select_u32`), which old code may still
/// use. The mapping runs before type checking, so every later stage sees exactly one name per intrinsic.
extension Checker {
    /// `Namespace.spelling` -> internal intrinsic name.
    static let intrinsicSpellings: [String: [String: String]] = [
        "ConstantTime": [
            "beginTimingSafe": "begin_timing_safe",
            "endTimingSafe": "end_timing_safe",
            "isDITEnabled": "is_dit_enabled"
        ],
        "UnsafeRawBuffer": [
            "stringByte": "str_byte",
            "stride": "elem_size",
            "atomicLoad": "atomic_load_u64",
            "atomicStore": "atomic_store_u64",
            "loadSIMD16": "load_simd16"
        ],
        "ObjC": [
            "dispatch1D": "dispatch_1d",
            "dispatch2D": "dispatch_2d",
            "compileLibrary": "compile_library",
            "setBytes": "set_bytes_u32",
            "metalDevice": "metal_device"
        ]
    ]

    /// `ObjC.load<T>` / `ObjC.store<T>` -> the typed internal accessor.
    private static let objcTypedAccessors: [String: [String: String]] = [
        "load": ["u32": "load_u32", "f32": "load_f32"],
        "store": ["u32": "store_u32", "f32": "store_f32"]
    ]

    static func canonicalizeIntrinsicSpellings(_ module: ModuleFile) -> ModuleFile {
        ExprRewriter { expr in
            guard case .call(.member(.ident(let ns), let name), let gArgs, let args) = expr else { return expr }
            if let internalName = intrinsicSpellings[ns]?[name] {
                return .call(callee: .member(base: .ident(ns), name: internalName), genericArgs: gArgs, args: args)
            }
            if ns == "ObjC", case .named(let t, [])? = gArgs.first, let internalName = objcTypedAccessors[name]?[t] {
                return .call(callee: .member(base: .ident(ns), name: internalName), genericArgs: [], args: args)
            }
            return expr
        }
        .module(module)
    }

    /// `ConstantTime.select(condition, a, b)` (or `select<T>`) -> `select_u32` / `select_u64`, chosen by the
    /// operand type. Only 32- and 64-bit unsigned selects exist; anything else is left for the checker to reject.
    static func rewriteConstantTimeSelect(
        genArgs: [TypeExpr],
        args: [CallArg],
        env: [String: AlType],
        ctx: SugarRewriteContext
    ) -> Expr? {
        guard args.count == 3 else { return nil }
        let operand: AlType? =
            if case .named(let t, [])? = genArgs.first {
                t == "u32" ? .u32 : (t == "u64" ? .u64 : nil)
            } else {
                selectOperandType(args[1].value, env: env, ctx: ctx)
                    ?? selectOperandType(args[2].value, env: env, ctx: ctx)
            }
        let internalName: String
        switch operand {
            case .u32?: internalName = "select_u32"
            case .u64?, .usize?: internalName = "select_u64"
            default: return nil
        }
        return .call(callee: .member(base: .ident("ConstantTime"), name: internalName), genericArgs: [], args: args)
    }

    /// The width of a select operand, from the first operand with a definite unsigned type: a typed name, field,
    /// index, call or cast, looking through arithmetic (`a -% b`). Literals give no evidence.
    private static func selectOperandType(_ expr: Expr, env: [String: AlType], ctx: SugarRewriteContext) -> AlType? {
        switch expr {
            case .intLit, .bigIntLit: return nil
            case .binary(let op, let lhs, let rhs):
                if op == .shl || op == .shr { return selectOperandType(lhs, env: env, ctx: ctx) }
                return selectOperandType(lhs, env: env, ctx: ctx) ?? selectOperandType(rhs, env: env, ctx: ctx)
            case .unary(_, let inner): return selectOperandType(inner, env: env, ctx: ctx)
            default:
                guard let t = inferSugarType(expr, env: env, ctx: ctx)?.unwrappedSecret else { return nil }
                return t == .u32 || t == .u64 || t == .usize ? t : nil
        }
    }
}

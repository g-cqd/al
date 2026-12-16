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
            if ns == "ConstantTime", name == "select", case .named(let t, [])? = gArgs.first, t == "u32" || t == "u64" {
                return .call(callee: .member(base: .ident(ns), name: "select_\(t)"), genericArgs: [], args: args)
            }
            return expr
        }
        .module(module)
    }

    /// Spec clauses are not desugared, so a select there must name its width (`select<u32>`).
    static func untypedSelectsInSpecs(_ module: ModuleFile) -> [CheckDiagnostic] {
        let found = SpecSelectCollector()
        for decl in module.declarations {
            let functions: [FunctionDecl] =
                switch decl {
                    case .function(let f): [f]
                    case .structDecl(let s): s.methods
                    case .enumDecl(let e): e.methods
                    case .actorDecl(let a): a.methods
                    case .extendDecl(let x): x.methods
                    case .protocolDecl(let p): p.requirements
                    default: []
                }
            for fn in functions {
                guard let spec = fn.spec else { continue }
                found.owner = fn.name
                _ = spec.mappingExpressions(
                    ExprRewriter { expr in
                        if case .call(.member(.ident("ConstantTime"), "select"), _, _) = expr {
                            found.owners.append(found.owner)
                        }
                        return expr
                    }
                    .expr
                )
            }
        }
        return found.owners.map {
            CheckDiagnostic(
                message:
                    "a 'ConstantTime.select' in a spec clause must name its width: write 'select<u32>' or 'select<u64>'",
                functionName: $0
            )
        }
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
        // Both operands decide: the select is 64-bit if either one is (never narrow a 64-bit operand).
        let operand: AlType? =
            if case .named(let t, [])? = genArgs.first {
                t == "u32" ? .u32 : (t == "u64" ? .u64 : nil)
            } else {
                [args[1].value, args[2].value].compactMap { selectOperandType($0, env: env, ctx: ctx) }
                    .max { ($0.portableBitWidth ?? 64) < ($1.portableBitWidth ?? 64) }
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
                // Signed or other widths get the 64-bit select; its operand checks then reject what does not fit.
                return t == .u32 ? .u32 : (t.isInt ? .u64 : nil)
        }
    }
}

extension Checker {
    /// The Objective-C bridge intrinsics the code generator implements.
    static let objcIntrinsics: Set<String> = [
        "attach_resize_delegate", "autorelease_pop", "autorelease_push", "cls", "compile_library", "dispatch_1d",
        "dispatch_2d", "load_f32", "load_u32", "metal_device", "msg0", "msg1", "msg2", "msg3", "msg4", "msg_f64_0",
        "msg_f64_1", "msg_point0", "msg_rect0", "msg_rect3", "nsstring", "send_event_with_resize", "set_bytes_u32",
        "store_f32", "store_u32", "void0", "void1", "void2", "void3", "void_f64_1", "void_f64_2", "void_f64_4"
    ]

    /// `select_u32(c, a, b)` / `select_u64(c, a, b)`: the condition is a `bool` and both operands fit the select's
    /// width; a wider operand would be truncated silently by the code generator and the verifier.
    static func checkSelectOperands(method: String, args: [CallArg], ctx: inout FunctionContext) {
        guard args.count == 3 else {
            ctx.error("'ConstantTime.\(method)' takes a condition and two values, got \(args.count) argument(s)")
            return
        }
        let width = method == "select_u32" ? 32 : 64
        let target: AlType = width == 32 ? .u32 : .u64
        let conditionType = checkExpr(args[0].value, ctx: &ctx).unwrappedSecret
        if conditionType != .bool {
            ctx.error("the condition of 'ConstantTime.select' must be 'bool', got '\(conditionType)'")
        }
        for arg in args[1...] {
            let t = checkExpr(arg.value, ctx: &ctx).unwrappedSecret
            if constantIntegerValue(arg.value) != nil {
                checkLiteralFits(arg.value, as: target, what: "an operand of 'ConstantTime.select'", ctx: &ctx)
            } else if let w = t.portableBitWidth, t.isInt, w > width || t.isSignedInt {
                ctx.error(
                    "operand of type '\(t)' does not fit a \(width)-bit unsigned 'ConstantTime.select'; convert it explicitly with 'as \(target)'"
                )
            } else if !t.isInt, t != .i32 {
                ctx.error("'ConstantTime.select' selects unsigned integers, got '\(t)'")
            }
        }
    }
}

private final class SpecSelectCollector {
    var owner = ""
    var owners: [String] = []
}

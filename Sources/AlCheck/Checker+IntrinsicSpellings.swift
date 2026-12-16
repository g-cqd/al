internal import AlParse

/// The spellings of compiler intrinsics. Source code writes `ConstantTime.beginTimingSafe()`,
/// `UnsafeRawBuffer.load<u8>(p, i)`, `Span<u64>.allocate(count: n)` or `ConstantTime.select(c, a, b)`; the code
/// generators and the verifier know the intrinsics by internal names (`begin_timing_safe`, `load_u8`,
/// `HeapBuf.alloc_u64`, `select_u32`). The mapping runs before type checking, so every later stage sees exactly
/// one name per intrinsic. The internal names are not source spellings: writing one is an error that names its
/// replacement.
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
            "metalDevice": "metal_device",
            "autoreleasePush": "autorelease_push",
            "autoreleasePop": "autorelease_pop",
            "attachResizeDelegate": "attach_resize_delegate",
            "sendEventWithResize": "send_event_with_resize",
            "msgFloat0": "msg_f64_0",
            "msgWithFloat1": "msg_f64_1",
            "msgPoint0": "msg_point0",
            "msgRect0": "msg_rect0",
            "msgRect3": "msg_rect3",
            "voidFloat1": "void_f64_1",
            "voidFloat2": "void_f64_2",
            "voidFloat4": "void_f64_4"
        ]
    ]

    /// Generic spellings selected by their type argument: `ObjC.load<u32>`, `UnsafeRawBuffer.makeSpan<u64>`.
    private static let typedSpellings: [String: [String: [String: String]]] = [
        "ObjC": [
            "load": ["u32": "load_u32", "f32": "load_f32"],
            "store": ["u32": "store_u32", "f32": "store_f32"]
        ],
        "UnsafeRawBuffer": [
            "makeSpan": ["u8": "makeSpan", "u32": "makeSpanU32", "u64": "makeSpanU64"]
        ],
        "ConstantTime": [
            "select": ["u32": "select_u32", "u64": "select_u64"]
        ]
    ]

    /// Internal names that have no place in source, with what to write instead.
    private static let obsoleteSpellings: [String: [String: String]] = {
        var table: [String: [String: String]] = [
            "UnsafeRawBuffer": [
                "load_u8": "UnsafeRawBuffer.load<u8>", "load_u64": "UnsafeRawBuffer.load<u64>",
                "store_u8": "UnsafeRawBuffer.store<u8>", "store_u64": "UnsafeRawBuffer.store<u64>",
                "makeSpanU32": "UnsafeRawBuffer.makeSpan<u32>", "makeSpanU64": "UnsafeRawBuffer.makeSpan<u64>"
            ],
            "ConstantTime": ["select_u32": "ConstantTime.select", "select_u64": "ConstantTime.select"],
            "ObjC": [
                "load_u32": "ObjC.load<u32>", "load_f32": "ObjC.load<f32>", "store_u32": "ObjC.store<u32>",
                "store_f32": "ObjC.store<f32>"
            ]
        ]
        for (namespace, spellings) in intrinsicSpellings {
            for (current, internalName) in spellings {
                table[namespace, default: [:]][internalName] = "\(namespace).\(current)"
            }
        }
        return table
    }()

    /// The heap allocation intrinsic for an element type (`Span<u64>.allocate(count:)` -> `HeapBuf.alloc_u64`).
    private static func heapAllocationIntrinsic(_ element: TypeExpr) -> String? {
        guard case .named(let name, []) = element else { return nil }
        return [
            "u8": "alloc", "u32": "alloc_u32", "u64": "alloc_u64", "usize": "alloc_u64", "i64": "alloc_i64",
            "f32": "alloc_f32", "f64": "alloc_f64"
        ][name]
    }

    /// What to write instead of an obsolete buffer-namespace call.
    private static func bufferReplacement(namespace: String, method: String) -> String {
        if namespace == "StackBuf" { return "'Span<T>(stack: count)'" }
        if method.hasPrefix("alloc") {
            return "'Span<T>(heap: count)' (released with its scope) or 'Span<T>.allocate(count:)'"
        }
        if method.hasPrefix("mmap") { return "'Span<T>(mapped: count)' (unmapped with its scope)" }
        if method.hasPrefix("munmap") { return "'Span<T>(mapped: count)', which is unmapped with its scope" }
        return "'span.deallocate()'"
    }

    /// Maps source spellings to internal intrinsic names and reports obsolete spellings. The pure-al bootstrap
    /// compiler (modules `bootstrap.*`) is exempt from the report until its own front end accepts the current
    /// spellings: it must be able to compile itself.
    static func canonicalizeIntrinsicSpellings(_ module: ModuleFile, diagnostics: inout [CheckDiagnostic]) -> ModuleFile
    {
        let found = SpellingDiagnostics()
        // Only the module being compiled is reported (imported modules are reported when they are compiled).
        let isBootstrap = module.name.first == "bootstrap" || module.name.prefix(2) == ["al", "bootstrap"]
        let localStart = min(module.localDeclStartIndex, module.declarations.count)
        func obsolete(_ written: String, _ replacement: String) {
            guard found.reports else { return }
            let text = "'\(written)' is not a source spelling: write \(replacement)"
            if found.seen.insert("\(found.owner ?? "")|\(text)").inserted { found.messages.append((found.owner, text)) }
        }
        let rewriter = ExprRewriter { expr in
            guard case .call(let callee, let gArgs, let args) = expr else { return expr }
            // `Span<T>.allocate(count: n)`: a heap span released with `deallocate()`.
            if case .member(.genericType("Span", let typeArgs), "allocate") = callee, typeArgs.count == 1,
                args.count == 1, args[0].label == "count", let intrinsic = heapAllocationIntrinsic(typeArgs[0])
            {
                let count = CallArg(label: nil, mode: .borrow, value: args[0].value)
                return .call(callee: .member(base: .ident("HeapBuf"), name: intrinsic), genericArgs: [], args: [count])
            }
            if case .ident("Span") = callee, args.first?.label == "mmap" {
                obsolete("Span<T>(mmap:)", "'Span<T>(mapped: count)'")
            }
            guard case .member(.ident(let ns), let name) = callee else { return expr }
            if ns == "RawBuf" { obsolete("RawBuf", "'UnsafeRawBuffer'") }
            if ns == "StackBuf" || ns == "HeapBuf" {
                obsolete("\(ns).\(name)", bufferReplacement(namespace: ns, method: name))
                return expr
            }
            if let replacement = obsoleteSpellings[ns]?[name] {
                obsolete("\(ns).\(name)", "'\(replacement)'")
                return expr
            }
            if let internalName = intrinsicSpellings[ns]?[name] {
                return .call(callee: .member(base: .ident(ns), name: internalName), genericArgs: gArgs, args: args)
            }
            if case .named(let t, [])? = gArgs.first, let internalName = typedSpellings[ns]?[name]?[t] {
                return .call(callee: .member(base: .ident(ns), name: internalName), genericArgs: [], args: args)
            }
            return expr
        }
        // Declaration by declaration, so each report names the function it is in.
        let declarations = module.declarations.enumerated()
            .map { index, decl -> Decl in
                found.reports = !isBootstrap && index >= localStart
                return rewriteDeclaration(decl, with: rewriter, found: found)
            }
        diagnostics += found.messages.map {
            CheckDiagnostic(message: $0.text, functionName: $0.owner, code: "obsolete-spelling")
        }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: declarations,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex
        )
    }

    private static func rewriteDeclaration(_ decl: Decl, with rewriter: ExprRewriter, found: SpellingDiagnostics)
        -> Decl
    {
        func methods(_ owner: String, _ list: [FunctionDecl]) -> [FunctionDecl] {
            list.map {
                found.owner = "\(owner).\($0.name)"
                return rewriter.function($0)
            }
        }
        switch decl {
            case .function(let f):
                found.owner = f.name
                return .function(rewriter.function(f))
            case .structDecl(let d):
                found.owner = d.name
                let fields = d.fields.map {
                    FieldDecl(
                        visibility: $0.visibility,
                        isMutable: $0.isMutable,
                        name: $0.name,
                        type: $0.type,
                        defaultValue: $0.defaultValue.map(rewriter.expr)
                    )
                }
                return .structDecl(d.withMembers(fields: fields, methods: methods(d.name, d.methods)))
            case .extendDecl(let d): return .extendDecl(d.withMethods(methods(d.targetTypeName, d.methods)))
            case .enumDecl(let d): return .enumDecl(d.withMethods(methods(d.name, d.methods)))
            case .testDecl(let d):
                found.owner = "test \(d.name)"
                return rewriter.decl(decl)
            default:
                found.owner = nil
                return rewriter.decl(decl)
        }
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

private final class SpellingDiagnostics {
    var reports = true
    var owner: String?
    var seen: Set<String> = []
    var messages: [(owner: String?, text: String)] = []
}

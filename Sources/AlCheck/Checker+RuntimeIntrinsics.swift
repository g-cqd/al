internal import AlParse

/// Calls on a struct value to a method the struct does not declare. The only legitimate ones are the runtime
/// intrinsics of `Atomic<T>`, `Mutex<T>`, `Semaphore` and `TaskGroup`, and calling a field that holds a function;
/// anything else used to type-check silently and fail (or be dropped) at code generation.
extension Checker {
    /// Atomic operations: argument count and result (`nil` result means the atomic's value type).
    private static let atomicOperations: [String: (arity: Int, result: AlType?)] = [
        "load": (0, nil), "load_seq_cst": (0, nil), "store": (1, .void), "store_seq_cst": (1, .void),
        "fence_seq_cst": (0, .void), "fetch_add": (1, nil), "fetch_sub": (1, nil), "compare_exchange": (2, .bool)
    ]

    /// Intrinsic methods the code generator implements on the other runtime types.
    private static let runtimeMethods: [String: Set<String>] = [
        "Mutex": ["withLock", "with_lock"],
        "Semaphore": ["signal", "wait", "try_wait", "destroy"],
        "TaskGroup": ["run"]
    ]

    /// Prefix of the placeholder method name that stands for an obsolete spelling (`old:new` follows).
    static let obsoleteMethodMarker = "__obsolete:"

    /// Internal method names of the runtime types, with their source spellings.
    private static let obsoleteRuntimeMethods: [String: [String: String]] = [
        "Atomic": [
            "fetch_add": "fetchAdd", "fetch_sub": "fetchSubtract", "compare_exchange": "compareExchange",
            "load_seq_cst": "load(ordering: .sequentiallyConsistent)",
            "store_seq_cst": "store(_:ordering: .sequentiallyConsistent)", "fence_seq_cst": "fence()"
        ],
        "Mutex": ["with_lock": "withLock"],
        "Semaphore": ["try_wait": "tryWait"]
    ]

    /// Reports a call whose method name is the placeholder for an obsolete spelling. Returns whether it was one.
    static func reportObsoleteMethod(_ method: String, ctx: inout FunctionContext) -> Bool {
        guard method.hasPrefix(obsoleteMethodMarker) else { return false }
        let parts = method.dropFirst(obsoleteMethodMarker.count).split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2 { ctx.error("'\(parts[0])' is not a source spelling: write '\(parts[1])'") }
        return true
    }

    /// Returns the call's type when it is an atomic operation or an error was reported; `nil` to let the regular
    /// resolution continue (other runtime intrinsics, function-typed fields, synthesized members).
    static func checkUndeclaredMethodCall(owner: String, method: String, args: [CallArg], ctx: inout FunctionContext)
        -> AlType?
    {
        if reportObsoleteMethod(method, ctx: &ctx) { return .void }
        guard let layout = ctx.structLayouts[owner], !method.hasPrefix("__al_") else { return nil }
        if layout.field(method) != nil || ctx.fnSigs["\(owner).__get_\(method)"] != nil { return nil }
        let base = unspecializedName(owner)
        if base == "Atomic", let valueType = layout.field("value")?.type {
            guard let operation = atomicOperations[method] else {
                ctx.error("'Atomic' has no operation named '\(method)'")
                return .void
            }
            if args.count != operation.arity {
                ctx.error(
                    "atomic '\(method)' takes \(operation.arity) argument(s), got \(args.count); memory orderings are chosen by the operation ('load(ordering: .sequentiallyConsistent)' selects the sequentially consistent form)"
                )
            }
            return operation.result ?? valueType
        }
        if runtimeMethods[base]?.contains(method) == true { return nil }
        ctx.error("type '\(base)' has no method '\(method)'")
        return .void
    }

    /// Swift-style spellings of the runtime methods, mapped to the names the code generator implements:
    /// `fetchAdd`, `fetchSubtract`, `compareExchange(expected:desired:)`, `fence()`, and an `ordering:` argument on
    /// `load`/`store` (`.sequentiallyConsistent`, or the default `.acquiring` / `.releasing`) on `Atomic<T>`;
    /// `tryWait()` on `Semaphore`. `nil` when the call is not one of them (or already uses the internal name).
    static func runtimeMethodSpelling(
        callee: Expr,
        args: [CallArg],
        env: [String: AlType],
        ctx: SugarRewriteContext
    ) -> (Expr, [CallArg])? {
        guard case .member(let receiver, let method) = callee else { return nil }
        let receiverType = inferSugarType(receiver, env: env, ctx: ctx)?.unwrappedSecret
        // `span.deallocate()` releases a span obtained from `Span<T>.allocate(count:)`.
        if case .span? = receiverType, method == "deallocate", args.isEmpty {
            return (
                .member(base: .ident("HeapBuf"), name: "free"), [CallArg(label: nil, mode: .borrow, value: receiver)]
            )
        }
        guard case .structType(let owner)? = receiverType else { return nil }
        func renamed(_ name: String, _ newArgs: [CallArg]) -> (Expr, [CallArg]) {
            (.member(base: receiver, name: name), newArgs)
        }
        if let replacement = obsoleteRuntimeMethods[unspecializedName(owner)]?[method] {
            return renamed("\(obsoleteMethodMarker)\(method):\(replacement)", args)
        }
        switch unspecializedName(owner) {
            case "Semaphore":
                return method == "tryWait" ? renamed("try_wait", args) : nil
            case "Atomic":
                switch method {
                    case "fetchAdd": return renamed("fetch_add", args)
                    case "fetchSubtract": return renamed("fetch_sub", args)
                    case "compareExchange": return renamed("compare_exchange", args)
                    case "fence" where args.isEmpty: return renamed("fence_seq_cst", args)
                    case "load", "store":
                        guard let last = args.last, last.label == "ordering",
                            case .contextualMember(let ordering, nil) = last.value
                        else { return nil }
                        let rest = Array(args.dropLast())
                        if ordering == "sequentiallyConsistent" { return renamed("\(method)_seq_cst", rest) }
                        // The default orderings: an acquiring load, a releasing store.
                        if ordering == (method == "load" ? "acquiring" : "releasing") { return renamed(method, rest) }
                        return nil  // any other ordering is not implemented: the checker rejects the extra argument
                    default: return nil
                }
            default:
                return nil
        }
    }

    /// `local.method(…)` on a struct-typed local: a declared method (with the borrow/mutability effects of its
    /// `self` mode), an atomic operation, or an error. `nil` lets the generic resolution continue.
    static func resolveMethodOnLocal(
        _ baseName: String,
        owner ownerType: String,
        method methodName: String,
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> (directType: AlType?, name: String?)? {
        if let mSig = ctx.fnSigs["\(ownerType).\(methodName)"] {
            if let firstMode = mSig.paramModes.first, firstMode == .mut || firstMode == .move {
                invalidateBorrows(of: baseName, ctx: &ctx)
                if firstMode == .mut, !ctx.actorTypes.contains(ownerType) {
                    checkWritableBacking(baseName, what: "call mutating method '\(methodName)' on", ctx: &ctx)
                }
            }
            return (nil, "\(ownerType).\(methodName)")
        }
        if ctx.structLayouts[ownerType] == nil, ownerType.contains("__") {
            ctx.error(
                "cannot call '\(methodName)' on undeclared generic type '\(ownerType)': declare or import its struct definition"
            )
        }
        if let result = checkUndeclaredMethodCall(owner: ownerType, method: methodName, args: args, ctx: &ctx) {
            return (result, nil)
        }
        return nil
    }
}

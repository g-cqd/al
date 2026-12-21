internal import AlParse

/// Borrow-generation tracking, `local struct` / `.utf8` invalidation, and single-input `Span` return provenance.
extension Checker {
    /// Validates and returns the result type of built-in hardware `Bits.*` and `Math.fma*` intrinsics.
    public static func checkBitsOrMathIntrinsic(base: String, method: String) -> AlType? {
        if base == "Bits" {
            switch method {
                case "trailingZeros32", "leadingZeros32", "popcount32", "byteSwap32", "rotateLeft32", "rotateRight32":
                    return .u32
                case "trailingZeros64", "leadingZeros64", "popcount64", "byteSwap64", "rotateLeft64", "rotateRight64":
                    return .u64
                default: return nil
            }
        }
        if base == "Math" {
            switch method {
                case "fma32", "sqrt32": return .f32
                case "fma64", "sqrt64": return .f64
                default: return nil
            }
        }
        return nil
    }

    static func validateBitsOrMathIntrinsic(
        base: String,
        method: String,
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> AlType? {
        guard let retTy = checkBitsOrMathIntrinsic(base: base, method: method) else { return nil }
        let expectedParams: [AlType]
        if base == "Bits" {
            let isRotate = method.hasPrefix("rotate")
            expectedParams = isRotate ? [retTy, retTy] : [retTy]
        } else if method.hasPrefix("sqrt") {
            expectedParams = [retTy]
        } else {
            expectedParams = [retTy, retTy, retTy]
        }
        if args.count != expectedParams.count {
            ctx.error("\(base).\(method) expects \(expectedParams.count) argument(s), got \(args.count)")
            return retTy
        }
        for (idx, (arg, expTy)) in zip(args, expectedParams).enumerated() {
            let argTy = checkExpr(arg.value, ctx: &ctx)
            let actual = argTy.unwrappedSecret
            if base == "Bits" {
                if !actual.isInt {
                    ctx.error(
                        "\(base).\(method) argument \(idx + 1) requires integer type '\(expTy)', got '\(actual)'"
                    )
                }
            } else {
                if actual != .f32 && actual != .f64 {
                    ctx.error(
                        "\(base).\(method) argument \(idx + 1) requires floating-point type '\(expTy)', got '\(actual)'"
                    )
                }
            }
        }
        return retTy
    }

    static func checkBuiltinStaticType(
        baseName: String,
        methodName: String,
        genericArgs: [TypeExpr],
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> AlType? {
        if let bitMathTy = validateBitsOrMathIntrinsic(base: baseName, method: methodName, args: args, ctx: &ctx) {
            return bitMathTy
        }
        if baseName == "ConstantTime" {
            return checkConstantTimeIntrinsic(method: methodName, args: args, ctx: &ctx)
        }
        if baseName == "UnsafeRawBuffer" {
            switch methodName {
                case "load":
                    let loadedTy =
                        genericArgs.first.map {
                            resolveType(
                                $0,
                                linearTypes: ctx.linearTypes,
                                enumNames: Set(ctx.enumLayouts.keys),
                                fn: ctx.fnName,
                                into: &ctx.diagnostics
                            )
                        } ?? .u64
                    if ctx.policy >= .safe, let tn = structTypeName(loadedTy),
                        let invs = ctx.structInvariants[tn], !invs.isEmpty
                    {
                        ctx.error(
                            "cannot 'UnsafeRawBuffer.load<\(tn)>' in '\(ctx.policy)' module because '\(tn)' has a representation 'invariant' block"
                        )
                    }
                    return loadedTy
                case "load_u8", "str_byte": return .u8
                case "load_simd16": return .simd(lanes: 16, elem: .u8)
                case "argvAt", "u64ToPointer": return .structType("Str")
                case "makeSpan": return .span(.u8)
                case "makeSpanU32": return .span(.u32)
                case "makeSpanU64": return .span(.u64)
                case "atomic_load_u64", "atomic_store_u64":
                    if let first = args.first?.value {
                        let firstTy = checkExpr(first, ctx: &ctx).unwrappedSecret
                        if firstTy != .span(.u64) {
                            ctx.error(
                                "'UnsafeRawBuffer.\(methodName)' requires a 'Span<u64>' buffer (8-byte aligned), got '\(firstTy)'"
                            )
                        }
                    }
                    return methodName == "atomic_store_u64" ? .void : .u64
                case "free", "store", "store_u8", "store_u64", "trap", "tlsSet": return .void
                case "alloc", "realloc", "load_u64", "elem_size", "pointerToU64", "tlsGet", "call0", "call1", "call2",
                    "call3", "call4", "call5", "call6", "call7":
                    return .u64
                default:
                    ctx.error("'UnsafeRawBuffer' has no intrinsic named '\(methodName)'")
                    return .u64
            }
        }
        if baseName == "StackBuf" {
            checkStackBufCap(methodName: methodName, args: args, ctx: &ctx)
            return nil
        }
        if baseName == "ObjC" {
            if !objcIntrinsics.contains(methodName) {
                ctx.error("'ObjC' has no intrinsic named '\(methodName)'")
            }
            switch methodName {
                case "load_u32": return .u32
                case "load_f32": return .f32
                case "msg_f64_0": return .f64
                case "void0", "void1", "void2", "void3", "void_f64_1", "void_f64_2", "void_f64_4",
                    "msg_point0", "msg_rect0", "autorelease_pop", "send_event_with_resize",
                    "set_bytes_u32", "dispatch_1d", "dispatch_2d", "store_u32", "store_f32":
                    return .void
                default: return .u64
            }
        }
        return nil
    }

    static func checkConstantTimeIntrinsic(
        method: String,
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> AlType? {
        switch method {
            case "begin_timing_safe": return .u64
            case "is_dit_enabled": return .bool
            case "select_u64", "select_u32":
                checkSelectOperands(method: method, args: args, ctx: &ctx)
                return method == "select_u32" ? .u32 : .u64
            case "select":
                ctx.error(
                    "cannot tell whether 'ConstantTime.select' selects 32- or 64-bit values from its operands; write 'ConstantTime.select<u32>(...)' or 'select<u64>(...)'"
                )
                return .u64
            case "wipe", "end_timing_safe": return .void
            case "barrier":
                if let first = args.first?.value { return checkExpr(first, ctx: &ctx) }
                return .u64
            default: return nil
        }
    }

    struct SimdReceiver {
        let lanes: Int
        let elem: AlType
        let isSecret: Bool
    }

    static func checkSimdInstanceType(
        receiver: SimdReceiver,
        method: String,
        args: [CallArg] = [],
        argTypes: [AlType] = [],
        ctx: inout FunctionContext
    ) -> AlType {
        let lanes = receiver.lanes
        let elem = receiver.elem
        let isReceiverSecret = receiver.isSecret
        let anySecret = isReceiverSecret || argTypes.contains(where: \.isSecret)
        let wrap: (AlType) -> AlType = { ty in anySecret ? .secret(ty) : ty }
        switch method {
            case "store":
                validateSimdStoreCall(
                    args: args,
                    argTypes: argTypes,
                    isReceiverSecret: isReceiverSecret,
                    ctx: &ctx
                )
                return .void
            case "lane", "reduce_add", "reduce_or", "reduce_xor": return wrap(elem)
            case "any_nonzero", "all_zero": return wrap(.bool)
            case "movemask":
                if !(lanes == 16 && elem.unwrappedSecret == .u8) {
                    ctx.error("'movemask()' is only supported on 'Simd16<u8>' (not 'Simd\(lanes)<\(elem)>')")
                }
                return wrap(.u32)
            case "tbl":
                if !(lanes == 16 && elem.unwrappedSecret == .u8) {
                    ctx.error("'tbl()' is only supported on 'Simd16<u8>' (not 'Simd\(lanes)<\(elem)>')")
                } else if argTypes.count != 1 || argTypes[0].unwrappedSecret != .simd(lanes: 16, elem: .u8) {
                    let got = argTypes.first.map { "\($0.unwrappedSecret)" } ?? "none"
                    ctx.error("'Simd16<u8>.tbl()' requires 1 'Simd16<u8>' argument, got '\(got)'")
                }
                return wrap(.simd(lanes: 16, elem: .u8))
            case "rotate_lanes":
                if lanes != 4 {
                    ctx.error("'rotate_lanes()' is only supported on 'Simd4<T>' (not 'Simd\(lanes)<\(elem)>')")
                } else if argTypes.count != 1 || !argTypes[0].unwrappedSecret.isInt {
                    let got = argTypes.first.map { "\($0.unwrappedSecret)" } ?? "none"
                    ctx.error("'rotate_lanes()' requires 1 integer shift argument, got '\(got)'")
                }
                return wrap(.simd(lanes: lanes, elem: elem))
            case "bswap", "sha256su0", "sha256h", "sha256h2", "sha256su1", "aese", "aesd", "aesmc", "aesimc",
                "pmull", "pmull_hi":
                return validateSimdCryptoInstanceMethod(
                    lanes: lanes,
                    elem: elem,
                    method: method,
                    argTypes: argTypes,
                    wrap: wrap,
                    ctx: &ctx
                )
            default: return wrap(.simd(lanes: lanes, elem: elem))
        }
    }

    static func validateSimdStoreCall(
        args: [CallArg],
        argTypes: [AlType],
        isReceiverSecret: Bool,
        ctx: inout FunctionContext
    ) {
        guard args.count >= 2 else {
            ctx.error("'Simd.store()' requires a destination 'mut' span and an element offset")
            return
        }
        let isMutArg: Bool
        if args[0].mode == .mut {
            isMutArg = true
        } else if case .mutExpr = args[0].value {
            isMutArg = true
        } else {
            isMutArg = false
        }
        if !isMutArg {
            ctx.error("'Simd.store()' requires a 'mut' destination span argument (use 'mut <span_var>')")
        }
        if let root = simdStoreRootBinding(args[0].value) {
            checkWritableBacking(root, what: "write through via 'Simd.store()'", ctx: &ctx)
        } else {
            ctx.error("'Simd.store()' requires a mutable span variable or field (cannot store into a non-lvalue)")
        }
        if argTypes.count >= 2, argTypes[1].isSecret {
            ctx.error("secret value cannot be used as a SIMD store index (cache timing side-channel)")
        }
        if isReceiverSecret, let destTy = argTypes.first, !destTy.isSecret {
            ctx.error("cannot write 'secret' SIMD value into public span")
        }
    }

    static func simdStoreRootBinding(_ expr: Expr) -> String? {
        switch expr {
            case .ident(let n): return n
            case .mutExpr(let inner), .moveExpr(let inner): return simdStoreRootBinding(inner)
            case .slice(let base, _, _, _): return simdStoreRootBinding(base)
            case .member(let base, _): return simdStoreRootBinding(base)
            default: return nil
        }
    }

    static func validateSimdCryptoInstanceMethod(
        lanes: Int,
        elem: AlType,
        method: String,
        argTypes: [AlType],
        wrap: (AlType) -> AlType,
        ctx: inout FunctionContext
    ) -> AlType {
        switch method {
            case "bswap":
                let ok = (lanes == 4 && elem.unwrappedSecret == .u32) || (lanes == 2 && elem.unwrappedSecret == .u64)
                if !ok {
                    ctx.error(
                        "'bswap()' is only supported on 'Simd4<u32>' or 'Simd2<u64>' (not 'Simd\(lanes)<\(elem)>')"
                    )
                } else if !argTypes.isEmpty {
                    ctx.error("'bswap()' takes 0 arguments, got \(argTypes.count)")
                }
                return wrap(.simd(lanes: lanes, elem: elem))
            case "sha256su0":
                return checkFixedSimdCrypto(
                    req: (4, .u32, 1),
                    got: (lanes, elem, argTypes),
                    method: method,
                    wrap: wrap,
                    ctx: &ctx
                )
            case "sha256h", "sha256h2", "sha256su1":
                return checkFixedSimdCrypto(
                    req: (4, .u32, 2),
                    got: (lanes, elem, argTypes),
                    method: method,
                    wrap: wrap,
                    ctx: &ctx
                )
            case "aese", "aesd":
                return checkFixedSimdCrypto(
                    req: (16, .u8, 1),
                    got: (lanes, elem, argTypes),
                    method: method,
                    wrap: wrap,
                    ctx: &ctx
                )
            case "pmull", "pmull_hi":
                return checkFixedSimdCrypto(
                    req: (2, .u64, 1),
                    got: (lanes, elem, argTypes),
                    method: method,
                    wrap: wrap,
                    ctx: &ctx
                )
            default:
                return checkFixedSimdCrypto(
                    req: (16, .u8, 0),
                    got: (lanes, elem, argTypes),
                    method: method,
                    wrap: wrap,
                    ctx: &ctx
                )
        }
    }

    static func checkFixedSimdCrypto(
        req: (lanes: Int, elem: AlType, arity: Int),
        got: (lanes: Int, elem: AlType, argTypes: [AlType]),
        method: String,
        wrap: (AlType) -> AlType,
        ctx: inout FunctionContext
    ) -> AlType {
        let targetTy = AlType.simd(lanes: req.lanes, elem: req.elem)
        if !(got.lanes == req.lanes && got.elem.unwrappedSecret == req.elem) {
            ctx.error(
                "'\(method)()' is only supported on 'Simd\(req.lanes)<\(req.elem)>' (not 'Simd\(got.lanes)<\(got.elem)>')"
            )
            return wrap(targetTy)
        }
        if got.argTypes.count != req.arity {
            ctx.error(
                "'Simd\(req.lanes)<\(req.elem)>.\(method)()' requires \(req.arity) 'Simd\(req.lanes)<\(req.elem)>' argument(s), got \(got.argTypes.count)"
            )
            return wrap(targetTy)
        }
        for (idx, aTy) in got.argTypes.enumerated() where aTy.unwrappedSecret != targetTy {
            ctx.error(
                "'Simd\(req.lanes)<\(req.elem)>.\(method)()' argument \(idx + 1) requires 'Simd\(req.lanes)<\(req.elem)>', got '\(aTy.unwrappedSecret)'"
            )
        }
        return wrap(targetTy)
    }
}

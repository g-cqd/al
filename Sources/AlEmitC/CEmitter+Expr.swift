internal import AlCheck
internal import AlParse

/// C11 type-mapping and expression rendering helpers for `CEmitter`.
extension CEmitter {
    static func cType(_ type: AlType) -> String {
        switch type {
            case .u8: return "uint8_t"
            case .u16: return "uint16_t"
            case .u32: return "uint32_t"
            case .u64: return "uint64_t"
            case .i32: return "int32_t"
            case .i64: return "int64_t"
            case .u128: return "unsigned __int128"
            case .i128: return "__int128"
            case .f32: return "float"
            case .f64: return "double"
            case .usize: return "size_t"
            case .bool: return "bool"
            case .void: return "void"
            case .span(.u8): return "al_span_u8"
            case .span(.u16): return "al_span_u16"
            case .span(.u32): return "al_span_u32"
            case .span(.u64): return "al_span_u64"
            case .span(.i32): return "al_span_i32"
            case .span(.i64): return "al_span_i64"
            case .span(.usize): return "al_span_usize"
            case .span(.bool): return "al_span_bool"
            case .span(.f32): return "al_span_f32"
            case .span(.f64): return "al_span_f64"
            case .span: return "al_span_u8"
            case .secret(let inner), .untrusted(let inner): return cType(inner)
            case .linear(let name), .structType(let name), .enumType(let name): return name
            case .simd, .fnType: return "uint64_t"
        }
    }

    static func resolveCTypeExpr(_ ty: TypeExpr) -> AlType {
        switch ty {
            case .secret(let i), .untrusted(let i): return resolveCTypeExpr(i)
            case .named(let n, let args):
                switch n {
                    case "u8": return .u8
                    case "u16": return .u16
                    case "u32": return .u32
                    case "u64": return .u64
                    case "u128": return .u128
                    case "i8", "i16", "i32": return .i32
                    case "i64": return .i64
                    case "i128": return .i128
                    case "usize": return .usize
                    case "isize": return .i64
                    case "bool": return .bool
                    case "f32": return .f32
                    case "f64": return .f64
                    case "Span": return .span(args.first.map(resolveCTypeExpr) ?? .u8)
                    default: return .structType(n)
                }
            default: return .i32
        }
    }

    /// Exact C11 `(spanType, elemType)` pair for primitive `Span<T>` element types; returns `nil`
    /// for unsupported element types so `CEmitter` never silently truncates elements into `uint8_t`.
    static func cSpanSpec(_ elemType: TypeExpr?) -> (spanType: String, elemType: String)? {
        guard let elemType else { return nil }
        switch elemType {
            case .secret(let inner), .untrusted(let inner):
                return cSpanSpec(inner)
            case .named(let elemName, _):
                switch elemName {
                    case "u8": return ("al_span_u8", "uint8_t")
                    case "u16": return ("al_span_u16", "uint16_t")
                    case "u32": return ("al_span_u32", "uint32_t")
                    case "u64": return ("al_span_u64", "uint64_t")
                    case "i8": return ("al_span_i8", "int8_t")
                    case "i16": return ("al_span_i16", "int16_t")
                    case "i32": return ("al_span_i32", "int32_t")
                    case "i64": return ("al_span_i64", "int64_t")
                    case "usize": return ("al_span_usize", "size_t")
                    case "bool": return ("al_span_bool", "bool")
                    case "f32": return ("al_span_f32", "float")
                    case "f64": return ("al_span_f64", "double")
                    default: return nil
                }
            default:
                return nil
        }
    }

    static func cSpanTypeName(_ elemType: TypeExpr?) -> String? {
        cSpanSpec(elemType)?.spanType
    }

    static func cTypeFromExpr(_ ty: TypeExpr) -> String {
        switch ty {
            case .secret(let inner), .untrusted(let inner):
                return cTypeFromExpr(inner)
            case .named(let name, let args):
                switch name {
                    case "bool": return "bool"
                    case "usize": return "size_t"
                    case "isize": return "ptrdiff_t"
                    case "u8": return "uint8_t"
                    case "u16": return "uint16_t"
                    case "u32": return "uint32_t"
                    case "u64": return "uint64_t"
                    case "u128": return "unsigned __int128"
                    case "i8": return "int8_t"
                    case "i16": return "int16_t"
                    case "i32": return "int32_t"
                    case "i64": return "int64_t"
                    case "i128": return "__int128"
                    case "Span":
                        return cSpanTypeName(args.first) ?? "al_span_u8"
                    default: return name
                }
            default:
                return "int32_t"
        }
    }

    static func encodeCStringBytes(_ bytes: [UInt8]) -> String {
        var out = "\""
        for b in bytes {
            switch b {
                case 0x22: out += "\\\""
                case 0x5C: out += "\\\\"
                case 0x0A: out += "\\n"
                case 0x0D: out += "\\r"
                case 0x09: out += "\\t"
                case 0x20 ... 0x7E: out.append(Character(UnicodeScalar(b)))
                default:
                    let hi = b >> 4
                    let lo = b & 0xF
                    let hex: [Character] = Array("0123456789abcdef")
                    out += "\\x\(hex[Int(hi)])\(hex[Int(lo)])\"\""
            }
        }
        out += "\""
        return out
    }

    static func emitExpr(
        _ expr: Expr,
        isCT: Bool,
        structNames: Set<String> = [],
        varTypes: [String: AlType] = [:]
    ) -> String {
        switch expr {
            case .bigIntLit(let val):
                return Self.cBigLiteral(val)
            case .intLit(let val):
                // Values above Int64.max are `.bigIntLit`; any negative `.intLit` is a true folded negative integer.
                if val == Int64.min { return "(-9223372036854775807LL - 1)" }
                if val < 0 { return "(\(val)LL)" }
                return val > 0x7FFF_FFFF ? "\(UInt64(bitPattern: val))ULL" : "\(val)"
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return "\(c)u"
            case .stringLit(let s): return encodeCStringBytes(StringLiteral.bytes(s))
            case .ident(let n): return n
            case .member(.ident(let base), let name) where structNames.contains(base):
                return "\(base)__\(name)"
            case .member(let base, let name):
                return "\(emitExpr(base, isCT: isCT, structNames: structNames, varTypes: varTypes)).\(name)"
            case .index(let base, let idx):
                let b = emitExpr(base, isCT: isCT, structNames: structNames, varTypes: varTypes)
                let i = emitExpr(idx, isCT: isCT, structNames: structNames, varTypes: varTypes)
                return "\(b).ptr[\(i)]"
            case .slice(let base, let start, let end, let inc):
                let b = emitExpr(base, isCT: isCT, structNames: structNames, varTypes: varTypes)
                let lo = start.map { emitExpr($0, isCT: isCT, structNames: structNames, varTypes: varTypes) } ?? "0"
                let hiRaw =
                    end.map { emitExpr($0, isCT: isCT, structNames: structNames, varTypes: varTypes) } ?? "(\(b).count)"
                let hi = inc ? "((\(hiRaw)) + 1)" : "(\(hiRaw))"
                return "(__typeof__(\(b))){ .ptr = (\(b).ptr + (\(lo))), .count = ((\(hi)) - (\(lo))) }"
            case .range(let lo, let hi, let inc):
                let l = emitExpr(lo, isCT: isCT, structNames: structNames, varTypes: varTypes)
                let h = emitExpr(hi, isCT: isCT, structNames: structNames, varTypes: varTypes)
                return inc ? "(((\(h)) + 1) - (\(l)))" : "((\(h)) - (\(l)))"
            case .arrayLit, .dictLit, .tupleLit, .spread:
                return "0"
            case .unary(let op, let inner):
                return emitUnary(op, inner: inner, isCT: isCT, structNames: structNames, varTypes: varTypes)
            case .binary(let op, let lhs, let rhs):
                return emitBinary(op, lhs: lhs, rhs: rhs, isCT: isCT, structNames: structNames, varTypes: varTypes)
            case .cast(let inner, let ty):
                return
                    "((\(cTypeFromExpr(ty)))(\(emitExpr(inner, isCT: isCT, structNames: structNames, varTypes: varTypes))))"
            case .ifExpr(let cond, let thenB, let elseB):
                let cStr = emitExpr(cond, isCT: isCT, structNames: structNames, varTypes: varTypes)
                let tStr =
                    thenB.trailingExpr.map { emitExpr($0, isCT: isCT, structNames: structNames, varTypes: varTypes) }
                    ?? "0"
                let eStr =
                    elseB?.trailingExpr.map { emitExpr($0, isCT: isCT, structNames: structNames, varTypes: varTypes) }
                    ?? "0"
                return "((\(cStr)) ? (\(tStr)) : (\(eStr)))"
            case .call(let callee, _, let args):
                return emitCCallExpr(
                    callee: callee,
                    args: args,
                    isCT: isCT,
                    structNames: structNames,
                    varTypes: varTypes
                )
            case .moveExpr(let i), .mutExpr(let i), .tryExpr(let i), .tryPropagate(let i):
                return emitExpr(i, isCT: isCT, structNames: structNames, varTypes: varTypes)
            default:
                return "0"
        }
    }

    private static func emitCCallExpr(
        callee: Expr,
        args: [CallArg],
        isCT: Bool,
        structNames: Set<String>,
        varTypes: [String: AlType]
    ) -> String {
        if case .member(.ident("HeapBuf"), let m) = callee, let first = args.first {
            let a0 = emitExpr(first.value, isCT: isCT, structNames: structNames, varTypes: varTypes)
            switch m {
                case "alloc": return "al_heap_alloc_u8((size_t)(\(a0)))"
                case "alloc_u32": return "al_heap_alloc_u32((size_t)(\(a0)))"
                case "alloc_u64": return "al_heap_alloc_u64((size_t)(\(a0)))"
                case "alloc_usize": return "al_heap_alloc_usize((size_t)(\(a0)))"
                case "free", "free_u32", "free_u64", "free_usize":
                    return "free((\(a0)).ptr)"
                default: break
            }
        }
        if case .member(.ident("Bits"), let m) = callee {
            return emitCBitsIntrinsic(method: m, args: args, isCT: isCT, structNames: structNames, varTypes: varTypes)
        }
        if case .member(.ident("UnsafeRawBuffer"), let m) = callee, m == "tlsGet" || m == "tlsSet" {
            if m == "tlsGet" { return "(__al_tls_context_slot)" }
            let v = args.first.map { emitExpr($0.value, isCT: isCT, structNames: structNames, varTypes: varTypes) }
            return "((void)(__al_tls_context_slot = (uint64_t)(\(v ?? "0"))))"
        }
        if case .member(.ident("Math"), let m) = callee,
            m == "fma32" || m == "fma64" || m == "sqrt32" || m == "sqrt64"
        {
            return emitCMathIntrinsic(method: m, args: args, isCT: isCT, structNames: structNames, varTypes: varTypes)
        }
        if case .ident(let structName) = callee, structNames.contains(structName) {
            return emitCStructLiteral(
                structName: structName,
                args: args,
                isCT: isCT,
                structNames: structNames,
                varTypes: varTypes
            )
        }
        let calleeStr = emitExpr(callee, isCT: isCT, structNames: structNames, varTypes: varTypes)
        let argStr =
            args.map { arg -> String in
                if case .stringLit(let raw) = arg.value {
                    let bytes = StringLiteral.bytes(raw)
                    return "(al_span_u8){ .ptr = (uint8_t *)\(encodeCStringBytes(bytes)), .count = \(bytes.count)u }"
                }
                return emitExpr(arg.value, isCT: isCT, structNames: structNames, varTypes: varTypes)
            }
            .joined(separator: ", ")
        return "\(calleeStr)(\(argStr))"
    }

    private static func emitCStructLiteral(
        structName: String,
        args: [CallArg],
        isCT: Bool,
        structNames: Set<String>,
        varTypes: [String: AlType]
    ) -> String {
        let inits =
            args.map { a -> String in
                let v = emitExpr(a.value, isCT: isCT, structNames: structNames, varTypes: varTypes)
                return a.label.map { ".\($0) = \(v)" } ?? v
            }
            .joined(separator: ", ")
        return "((\(structName)){ \(inits) })"
    }

    private static func emitCMathIntrinsic(
        method: String,
        args: [CallArg],
        isCT: Bool,
        structNames: Set<String>,
        varTypes: [String: AlType]
    ) -> String {
        if method == "sqrt32" || method == "sqrt64" {
            guard let first = args.first else { return "0" }
            let a = emitExpr(first.value, isCT: isCT, structNames: structNames, varTypes: varTypes)
            return method == "sqrt32" ? "__builtin_sqrtf((\(a)))" : "__builtin_sqrt((\(a)))"
        }
        guard args.count >= 3 else { return "0" }
        let a = emitExpr(args[0].value, isCT: isCT, structNames: structNames, varTypes: varTypes)
        let b = emitExpr(args[1].value, isCT: isCT, structNames: structNames, varTypes: varTypes)
        let c = emitExpr(args[2].value, isCT: isCT, structNames: structNames, varTypes: varTypes)
        return method == "fma32" ? "__builtin_fmaf((\(a)), (\(b)), (\(c)))" : "__builtin_fma((\(a)), (\(b)), (\(c)))"
    }

    private static func emitCBitsIntrinsic(
        method: String,
        args: [CallArg],
        isCT: Bool,
        structNames: Set<String>,
        varTypes: [String: AlType]
    ) -> String {
        guard let a0Expr = args.first?.value else { return "0" }
        let a0 = emitExpr(a0Expr, isCT: isCT, structNames: structNames, varTypes: varTypes)
        let a1 =
            args.count >= 2 ? emitExpr(args[1].value, isCT: isCT, structNames: structNames, varTypes: varTypes) : "0"
        switch method {
            case "trailingZeros32": return "al_ctz32((uint32_t)(\(a0)))"
            case "trailingZeros64": return "al_ctz64((uint64_t)(\(a0)))"
            case "leadingZeros32": return "al_clz32((uint32_t)(\(a0)))"
            case "leadingZeros64": return "al_clz64((uint64_t)(\(a0)))"
            case "popcount32": return "((uint32_t)__builtin_popcount((uint32_t)(\(a0))))"
            case "popcount64": return "((uint64_t)__builtin_popcountll((uint64_t)(\(a0))))"
            case "byteSwap32": return "((uint32_t)__builtin_bswap32((uint32_t)(\(a0))))"
            case "byteSwap64": return "((uint64_t)__builtin_bswap64((uint64_t)(\(a0))))"
            case "rotateLeft32": return "al_rotl32((uint32_t)(\(a0)), (uint32_t)(\(a1)))"
            case "rotateLeft64": return "al_rotl64((uint64_t)(\(a0)), (uint64_t)(\(a1)))"
            case "rotateRight32": return "al_rotr32((uint32_t)(\(a0)), (uint32_t)(\(a1)))"
            case "rotateRight64": return "al_rotr64((uint64_t)(\(a0)), (uint64_t)(\(a1)))"
            default: return "0"
        }
    }

    private static func inferCExprType(_ expr: Expr, varTypes: [String: AlType]) -> AlType? {
        switch expr {
            case .ident(let n): return varTypes[n]
            case .cast(_, let ty): return resolveCTypeExpr(ty)
            case .unary(_, let i), .moveExpr(let i), .mutExpr(let i): return inferCExprType(i, varTypes: varTypes)
            case .binary(_, let l, let r):
                return inferCExprType(l, varTypes: varTypes) ?? inferCExprType(r, varTypes: varTypes)
            default: return nil
        }
    }

    private static func emitUnary(
        _ op: UnaryOp,
        inner: Expr,
        isCT: Bool,
        structNames: Set<String>,
        varTypes: [String: AlType]
    ) -> String {
        let val = emitExpr(inner, isCT: isCT, structNames: structNames, varTypes: varTypes)
        switch op {
            case .neg: return "(-\(val))"
            case .not: return "(!(\(val)))"
            case .bitNot: return "(~(\(val)))"
        }
    }

    private static func emitSaturatingOp(
        kind: String,
        lStr: String,
        rStr: String,
        ty: AlType?
    ) -> String {
        switch ty?.unwrappedSecret {
            case .u8: return "al_u8_\(kind)_sat((uint8_t)(\(lStr)), (uint8_t)(\(rStr)))"
            case .u16: return "al_u16_\(kind)_sat((uint16_t)(\(lStr)), (uint16_t)(\(rStr)))"
            case .u64, .usize: return "al_u64_\(kind)_sat((uint64_t)(\(lStr)), (uint64_t)(\(rStr)))"
            case .i32: return "al_i32_\(kind)_sat((int32_t)(\(lStr)), (int32_t)(\(rStr)))"
            case .i64: return "al_i64_\(kind)_sat((int64_t)(\(lStr)), (int64_t)(\(rStr)))"
            case .u128: return emitSaturating128(kind: kind, signed: false, lStr: lStr, rStr: rStr)
            case .i128: return emitSaturating128(kind: kind, signed: true, lStr: lStr, rStr: rStr)
            default: return "al_u32_\(kind)_sat((uint32_t)(\(lStr)), (uint32_t)(\(rStr)))"
        }
    }

    private static func emitSaturating128(kind: String, signed: Bool, lStr: String, rStr: String) -> String {
        if !signed {
            if kind == "sub" {
                return "({ unsigned __int128 _a = (unsigned __int128)(\(lStr)), _b = (unsigned __int128)(\(rStr)); "
                    + "_a < _b ? (unsigned __int128)0 : (_a - _b); })"
            }
            return "({ unsigned __int128 _a = (unsigned __int128)(\(lStr)), _b = (unsigned __int128)(\(rStr)), _r; "
                + "__builtin_\(kind)_overflow(_a, _b, &_r) ? ~(unsigned __int128)0 : _r; })"
        }
        let min128 = "((__int128)((unsigned __int128)1 << 127))"
        let max128 = "((__int128)(~(unsigned __int128)0 >> 1))"
        let negCond = kind == "add" ? "_b < 0" : (kind == "sub" ? "_b > 0" : "((_a < 0) != (_b < 0))")
        return "({ __int128 _a = (__int128)(\(lStr)), _b = (__int128)(\(rStr)), _r; "
            + "__builtin_\(kind)_overflow(_a, _b, &_r) ? (\(negCond) ? \(min128) : \(max128)) : _r; })"
    }

    private static func emitWrappingOp(
        symbol: String,
        lStr: String,
        rStr: String,
        ty: AlType?
    ) -> String {
        switch ty?.unwrappedSecret {
            case .i32: return "((int32_t)((uint32_t)(\(lStr)) \(symbol) (uint32_t)(\(rStr))))"
            case .i64: return "((int64_t)((uint64_t)(\(lStr)) \(symbol) (uint64_t)(\(rStr))))"
            case .i128: return "((__int128)((unsigned __int128)(\(lStr)) \(symbol) (unsigned __int128)(\(rStr))))"
            default: return "(\(lStr) \(symbol) \(rStr))"
        }
    }

    private static func emitBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        isCT: Bool,
        structNames: Set<String>,
        varTypes: [String: AlType]
    ) -> String {
        let lStr = emitExpr(lhs, isCT: isCT, structNames: structNames, varTypes: varTypes)
        let rStr = emitExpr(rhs, isCT: isCT, structNames: structNames, varTypes: varTypes)
        let opTy = inferCExprType(lhs, varTypes: varTypes) ?? inferCExprType(rhs, varTypes: varTypes)
        switch op {
            case .add: return "(\(lStr) + \(rStr))"
            case .sub: return "(\(lStr) - \(rStr))"
            case .mul: return "(\(lStr) * \(rStr))"
            case .addWrap: return emitWrappingOp(symbol: "+", lStr: lStr, rStr: rStr, ty: opTy)
            case .subWrap: return emitWrappingOp(symbol: "-", lStr: lStr, rStr: rStr, ty: opTy)
            case .mulWrap: return emitWrappingOp(symbol: "*", lStr: lStr, rStr: rStr, ty: opTy)
            case .addSat: return emitSaturatingOp(kind: "add", lStr: lStr, rStr: rStr, ty: opTy)
            case .subSat: return emitSaturatingOp(kind: "sub", lStr: lStr, rStr: rStr, ty: opTy)
            case .mulSat: return emitSaturatingOp(kind: "mul", lStr: lStr, rStr: rStr, ty: opTy)
            case .div: return "(\(lStr) / \(rStr))"
            case .mod: return "(\(lStr) % \(rStr))"
            case .shl: return "(\(lStr) << \(rStr))"
            case .shr: return "(\(lStr) >> \(rStr))"
            case .bitAnd: return "(\(lStr) & \(rStr))"
            case .bitOr: return "(\(lStr) | \(rStr))"
            case .bitXor: return "(\(lStr) ^ \(rStr))"
            case .eq, .equiv: return "(\(lStr) == \(rStr))"
            case .ne: return "(\(lStr) != \(rStr))"
            case .lt: return "(\(lStr) < \(rStr))"
            case .le: return "(\(lStr) <= \(rStr))"
            case .gt: return "(\(lStr) > \(rStr))"
            case .ge: return "(\(lStr) >= \(rStr))"
            case .and: return "(\(lStr) && \(rStr))"
            case .or: return "(\(lStr) || \(rStr))"
            case .imply: return "(!(\(lStr)) || (\(rStr)))"
            case .coalesce: return "((\(lStr)) ? (\(lStr)) : (\(rStr)))"
        }
    }
}

extension CEmitter {
    /// C has no integer literal wider than 64 bits: a larger value is built from two 64-bit halves of its 128-bit
    /// two's complement (the checker guarantees every literal fits its 128-bit or smaller type).
    static func cBigLiteral(_ value: LiteralInt) -> String {
        // Int64.max < value < 2^64 (a u64): spelled as the 64-bit path always has, so emitted C is unchanged.
        if value.fits(width: 64, signed: false) {
            return value.description == "9223372036854775808" ? "((uint64_t)0x8000000000000000ULL)" : "\(value)ULL"
        }
        let halves = value.twosComplement(width: 128)
        let hex = { (v: UInt64) in "0x" + String(v, radix: 16) + "ULL" }
        let unsigned = "(((unsigned __int128)\(hex(halves[1])) << 64) | (unsigned __int128)\(hex(halves[0])))"
        return value.isNegative ? "((__int128)\(unsigned))" : unsigned
    }
}

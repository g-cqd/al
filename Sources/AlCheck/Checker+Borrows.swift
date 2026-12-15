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
            return method == "fma32" ? .f32 : (method == "fma64" ? .f64 : nil)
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

    static func checkConstantTimeIntrinsic(
        method: String,
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> AlType? {
        switch method {
            case "begin_timing_safe": return .u64
            case "is_dit_enabled": return .bool
            case "select_u64": return .u64
            case "select_u32": return .u32
            case "wipe", "end_timing_safe": return .void
            case "barrier":
                if let first = args.first?.value { return checkExpr(first, ctx: &ctx) }
                return .u64
            default: return nil
        }
    }

    static func checkSimdInstanceType(
        lanes: Int,
        elem: AlType,
        method: String,
        argTypes: [AlType] = [],
        ctx: inout FunctionContext
    ) -> AlType {
        switch method {
            case "store": return .void
            case "lane", "reduce_add", "reduce_or", "reduce_xor": return elem
            case "any_nonzero", "all_zero": return .bool
            case "movemask":
                if !(lanes == 16 && elem.unwrappedSecret == .u8) {
                    ctx.error("'movemask()' is only supported on 'Simd16<u8>' (not 'Simd\(lanes)<\(elem)>')")
                }
                return .u32
            case "tbl":
                if !(lanes == 16 && elem.unwrappedSecret == .u8) {
                    ctx.error("'tbl()' is only supported on 'Simd16<u8>' (not 'Simd\(lanes)<\(elem)>')")
                } else if argTypes.count != 1 || argTypes[0].unwrappedSecret != .simd(lanes: 16, elem: .u8) {
                    let got = argTypes.first.map { "\($0.unwrappedSecret)" } ?? "none"
                    ctx.error("'Simd16<u8>.tbl()' requires 1 'Simd16<u8>' argument, got '\(got)'")
                }
                return .simd(lanes: 16, elem: .u8)
            case "rotate_lanes":
                if lanes != 4 {
                    ctx.error("'rotate_lanes()' is only supported on 'Simd4<T>' (not 'Simd\(lanes)<\(elem)>')")
                } else if argTypes.count != 1 || !argTypes[0].unwrappedSecret.isInt {
                    let got = argTypes.first.map { "\($0.unwrappedSecret)" } ?? "none"
                    ctx.error("'rotate_lanes()' requires 1 integer shift argument, got '\(got)'")
                }
                return .simd(lanes: lanes, elem: elem)
            default: return .simd(lanes: lanes, elem: elem)
        }
    }

    static func isNonEscapingType(_ ty: AlType, ctx: FunctionContext) -> Bool {
        if case .span = ty.unwrappedSecret { return true }
        if let sName = structTypeName(ty), ctx.structLayouts[sName]?.isLocal == true { return true }
        return false
    }

    static func invalidateBorrows(of owner: String, ctx: inout FunctionContext) {
        ctx.borrowOwnerGen[owner, default: 0] += 1
    }

    static func recordBorrowRef(binding name: String, from expr: Expr, ctx: inout FunctionContext) {
        let refs = resolveBorrowRefs(expr, ctx: ctx)
        if !refs.isEmpty {
            ctx.borrowRefs[name] = refs
        } else {
            ctx.borrowRefs.removeValue(forKey: name)
        }
    }

    static func appendBorrowRefs(binding name: String, from expr: Expr, ctx: inout FunctionContext) {
        let refs = resolveBorrowRefs(expr, ctx: ctx)
        if !refs.isEmpty {
            ctx.borrowRefs[name, default: []].append(contentsOf: refs)
        }
    }

    private static func rootIdentName(_ expr: Expr) -> String? {
        switch expr {
            case .ident(let name): return name
            case .member(let base, _), .index(let base, _), .slice(let base, _, _, _):
                return rootIdentName(base)
            default: return nil
        }
    }

    static func resolveBorrowRefs(_ expr: Expr, ctx: FunctionContext) -> [(owner: String, gen: Int)] {
        switch expr {
            case .member(let base, "utf8"):
                var refs = resolveBorrowRefs(base, ctx: ctx)
                if let owner = rootIdentName(base) {
                    refs.append((owner, ctx.borrowOwnerGen[owner, default: 0]))
                }
                return refs
            case .member(let base, _):
                return resolveBorrowRefs(base, ctx: ctx)
            case .ident(let existing):
                return ctx.borrowRefs[existing] ?? []
            case .slice(let base, _, _, _):
                return resolveBorrowRefs(base, ctx: ctx)
            case .block(let b):
                return b.trailingExpr.map { resolveBorrowRefs($0, ctx: ctx) } ?? []
            case .ifExpr(_, let thenB, let elseB):
                var all = thenB.trailingExpr.map { resolveBorrowRefs($0, ctx: ctx) } ?? []
                if let eExpr = elseB?.trailingExpr {
                    all.append(contentsOf: resolveBorrowRefs(eExpr, ctx: ctx))
                }
                return all
            case .switchExpr(_, let arms):
                var all: [(owner: String, gen: Int)] = []
                for arm in arms {
                    if let t = arm.body.trailingExpr {
                        all.append(contentsOf: resolveBorrowRefs(t, ctx: ctx))
                    }
                }
                return all
            case .call(.ident(let sName), _, let args) where ctx.structLayouts[sName]?.isLocal == true:
                var all: [(owner: String, gen: Int)] = []
                for arg in args {
                    all.append(contentsOf: resolveBorrowRefs(arg.value, ctx: ctx))
                }
                return all
            case .call(let callee, _, let args):
                if callReturnsSpan(callee, ctx: ctx) {
                    var all: [(owner: String, gen: Int)] = []
                    for arg in args {
                        all.append(contentsOf: resolveBorrowRefs(arg.value, ctx: ctx))
                    }
                    return all
                }
                return []
            default:
                return []
        }
    }

    static func seedSingleSpanReturnParam(_ fn: FunctionDecl, ctx: inout FunctionContext) {
        let spanParamNames = fn.params.compactMap { p -> String? in
            if let ty = ctx.env[p.name], case .span = ty.unwrappedSecret { return p.name }
            return nil
        }
        if spanParamNames.count == 1, let only = spanParamNames.first {
            ctx.spanDerivedFromInputParam.insert(only)
        }
    }

    static func updateInputSpanDerived(binding: String, from val: Expr, ctx: inout FunctionContext) {
        if exprDerivesFromInputSpan(val, ctx: ctx) {
            ctx.spanDerivedFromInputParam.insert(binding)
        } else {
            ctx.spanDerivedFromInputParam.remove(binding)
        }
    }

    static func callReturnsSpan(_ callee: Expr, ctx: FunctionContext) -> Bool {
        let sig: FunctionSignature? =
            switch callee {
                case .ident(let n):
                    ctx.enclosingType.flatMap { ctx.fnSigs["\($0).\(n)"] } ?? ctx.fnSigs[n]
                case .member(.ident(let base), let m):
                    if let baseTy = ctx.env[base], let owner = structTypeName(baseTy) {
                        ctx.fnSigs["\(owner).\(m)"] ?? ctx.fnSigs["\(base).\(m)"]
                    } else {
                        ctx.fnSigs["\(base).\(m)"]
                    }
                default:
                    nil
            }
        if let ret = sig?.returnType, case .span = ret.unwrappedSecret { return true }
        return false
    }

    static func exprDerivesFromInputSpan(_ expr: Expr, ctx: FunctionContext) -> Bool {
        switch expr {
            case .ident(let name):
                return ctx.spanDerivedFromInputParam.contains(name)
            case .slice(let base, _, _, _):
                return exprDerivesFromInputSpan(base, ctx: ctx)
            case .ifExpr(_, let thenB, let elseB):
                let tOk = thenB.trailingExpr.map { exprDerivesFromInputSpan($0, ctx: ctx) } ?? true
                let eOk = elseB?.trailingExpr.map { exprDerivesFromInputSpan($0, ctx: ctx) } ?? false
                return tOk && eOk
            case .switchExpr(_, let arms):
                return !arms.isEmpty
                    && arms.allSatisfy { arm in
                        arm.body.trailingExpr.map { exprDerivesFromInputSpan($0, ctx: ctx) } ?? true
                    }
            case .block(let b):
                return b.trailingExpr.map { exprDerivesFromInputSpan($0, ctx: ctx) } ?? false
            case .call(let callee, _, let args) where callReturnsSpan(callee, ctx: ctx):
                let spanArgs = args.filter {
                    if case .ident(let n) = $0.value, let t = ctx.env[n], case .span = t.unwrappedSecret {
                        return true
                    }
                    return exprDerivesFromInputSpan($0.value, ctx: ctx)
                }
                return !spanArgs.isEmpty && spanArgs.allSatisfy { exprDerivesFromInputSpan($0.value, ctx: ctx) }
            default:
                return false
        }
    }
}

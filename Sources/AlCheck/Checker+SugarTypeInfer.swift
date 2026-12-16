internal import AlParse

extension Checker {
    static func inferSugarType(_ expr: Expr, env: [String: AlType], ctx: SugarRewriteContext) -> AlType? {
        switch expr {
            case .ident(let name): return env[name] ?? ctx.fnSigs[constantPrefix + name]?.returnType
            case .intLit, .bigIntLit: return .i64
            case .floatLit: return .f64
            case .boolLit: return .bool
            case .charLit: return .u8
            case .stringLit: return .span(.u8)
            case .arrayLit(let elems):
                if let first = elems.first, let et = inferSugarType(first, env: env, ctx: ctx) { return .span(et) }
                return .span(.u64)
            case .dictLit: return .linear("Dictionary__u64__u64")
            case .range: return .usize
            case .member(let base, let field): return inferMemberSugarType(base: base, field: field, env: env, ctx: ctx)
            case .index(let base, _):
                guard let bt = inferSugarType(base, env: env, ctx: ctx) else { return nil }
                if case .span(let elem) = bt.unwrappedSecret { return elem }
                if let tn = nominalTypeName(bt) { return ctx.fnSigs["\(tn).op_subscript"]?.returnType }
                return nil
            case .slice(let base, _, _, _):
                guard let bt = inferSugarType(base, env: env, ctx: ctx) else { return nil }
                if case .span(let elem) = bt.unwrappedSecret { return .span(elem) }
                if let tn = nominalTypeName(bt) { return ctx.fnSigs["\(tn).slice"]?.returnType }
                return nil
            case .call(let callee, let genArgs, _):
                return inferCallSugarType(callee: callee, genericArgs: genArgs, env: env, ctx: ctx)
            case .cast(_, let ty):
                var d: [CheckDiagnostic] = []
                return resolveType(ty, linearTypes: ctx.linearTypes, enumNames: ctx.enumNames, fn: "", into: &d)
            case .tryExpr(let inner), .tryPropagate(let inner), .moveExpr(let inner), .mutExpr(let inner),
                .awaitExpr(let inner):
                return inferSugarType(inner, env: env, ctx: ctx)
            default:
                return nil
        }
    }

    private static func inferMemberSugarType(
        base: Expr,
        field: String,
        env: [String: AlType],
        ctx: SugarRewriteContext
    ) -> AlType? {
        if field == "utf8" { return .span(.u8) }
        // `Mode.off`, `Mode.fallback`: an enum case or a constant of the type, unless a local hides the type.
        if case .ident(let owner) = base, env[owner] == nil {
            if ctx.enumLayouts[owner]?.case(field) != nil { return .enumType(owner) }
            if let constant = ctx.fnSigs["\(owner).\(constantPrefix)\(field)"] { return constant.returnType }
        }
        if case .genericType(let baseName, let gArgs) = base,
            let spec = specializedStructName(baseName, args: gArgs),
            let sig = ctx.fnSigs["\(spec).__get_\(field)"] ?? ctx.fnSigs["\(spec).\(field)"]
        {
            return sig.returnType
        }
        if case .ident(let tn) = base, ctx.structLayouts[tn] != nil || ctx.enumLayouts[tn] != nil,
            let sig = ctx.fnSigs["\(tn).__get_\(field)"] ?? ctx.fnSigs["\(tn).\(field)"]
        {
            return sig.returnType
        }
        guard let bt = inferSugarType(base, env: env, ctx: ctx) else { return nil }
        if field == "count" { return .usize }
        if let tn = nominalTypeName(bt) {
            if let layout = ctx.structLayouts[tn],
                let f = layout.fields.first(where: { $0.name == field })
            {
                return f.type
            }
            if let sig = ctx.fnSigs["\(tn).__get_\(field)"] ?? ctx.fnSigs["\(tn).\(field)"], sig.params.count == 1 {
                return sig.returnType
            }
        }
        return nil
    }

    private static func inferCallSugarType(
        callee: Expr,
        genericArgs: [TypeExpr],
        env: [String: AlType],
        ctx: SugarRewriteContext
    ) -> AlType? {
        switch callee {
            case .ident(let fnName):
                if ctx.structLayouts[fnName] != nil {
                    return ctx.linearTypes.contains(fnName) ? .linear(fnName) : .structType(fnName)
                }
                return ctx.fnSigs[fnName]?.returnType
            case .member(.ident(let base), let method):
                if base == "StackBuf" || base == "HeapBuf" { return inferStackBufType(method) }
                if (base == "RawBuf" || base == "UnsafeRawBuffer") && method == "load", let elemExpr = genericArgs.first
                {
                    var d: [CheckDiagnostic] = []
                    return resolveType(
                        elemExpr,
                        linearTypes: ctx.linearTypes,
                        enumNames: ctx.enumNames,
                        fn: "",
                        into: &d
                    )
                }
                if let bt = env[base], let tn = nominalTypeName(bt), let sig = ctx.fnSigs["\(tn).\(method)"] {
                    return sig.returnType
                }
                return ctx.fnSigs["\(base).\(method)"]?.returnType
            case .member(.genericType(let baseName, let gArgs), let method):
                if let spec = specializedStructName(baseName, args: gArgs),
                    let sig = ctx.fnSigs["\(spec).\(method)"]
                {
                    return sig.returnType
                }
                return ctx.fnSigs["\(baseName).\(method)"]?.returnType
            case .member(let base, let method):
                if let bt = inferSugarType(base, env: env, ctx: ctx), let tn = nominalTypeName(bt) {
                    return ctx.fnSigs["\(tn).\(method)"]?.returnType
                }
                return nil
            default:
                return nil
        }
    }

    private static func inferStackBufType(_ method: String) -> AlType {
        switch method {
            case "alloc_u32": .span(.u32)
            case "alloc_u64", "mmap_u64": .span(.u64)
            case "alloc_i64": .span(.i64)
            case "alloc_f32": .span(.f32)
            case "alloc_f64": .span(.f64)
            default: .span(.u8)
        }
    }

    static func evalConstInt(_ expr: Expr) -> Int64? {
        switch expr {
            case .intLit(let v): return v
            case .unary(.neg, let inner): return evalConstInt(inner).map { -$0 }
            case .binary(let op, let lhs, let rhs):
                guard let a = evalConstInt(lhs), let b = evalConstInt(rhs) else { return nil }
                switch op {
                    case .add, .addWrap: return a &+ b
                    case .sub, .subWrap: return a &- b
                    case .mul, .mulWrap: return a &* b
                    case .div where b != 0: return a / b
                    default: return nil
                }
            default: return nil
        }
    }

    static func evalConstSpanLen(_ expr: Expr, ctx: FunctionContext) -> Int64? {
        switch expr {
            case .ident(let n): return ctx.constSpanLengths[n]
            case .stringLit(let raw):
                return Int64(StringLiteral.byteCount(raw))
            case .arrayLit(let elems): return Int64(elems.count)
            case .call(.member(.ident("StackBuf"), _), _, let args):
                return args.first.flatMap { evalConstInt($0.value) }
            case .slice(let base, let start, let end, let inc):
                let baseLen = evalConstSpanLen(base, ctx: ctx)
                let lo = start.flatMap(evalConstInt) ?? (start == nil ? 0 : nil)
                let rawHi = end.flatMap(evalConstInt) ?? (end == nil ? baseLen : nil)
                guard let lo, let rawHi else { return nil }
                let effHi = inc ? (rawHi &+ 1) : rawHi
                return effHi >= lo ? (effHi - lo) : nil
            default: return nil
        }
    }

    static func checkSlice(
        base: Expr,
        start: Expr?,
        end: Expr?,
        inclusive: Bool,
        ctx: inout FunctionContext
    ) -> AlType {
        let baseTy = checkExpr(base, ctx: &ctx)
        if let start, checkExpr(start, ctx: &ctx).isSecret {
            ctx.error("secret value cannot be used as a slice start bound (cache timing side-channel)")
        }
        if let end, checkExpr(end, ctx: &ctx).isSecret {
            ctx.error("secret value cannot be used as a slice end bound (cache timing side-channel)")
        }
        let baseLen = evalConstSpanLen(base, ctx: ctx)
        let loOpt: Int64? = start == nil ? 0 : start.flatMap(evalConstInt)
        let rawHiOpt: Int64? = end == nil ? baseLen : end.flatMap(evalConstInt)
        if let lo = loOpt, lo < 0 { ctx.error("compile-time slice invariant violated: negative start bound \(lo)") }
        if let rawHi = rawHiOpt, rawHi < 0 {
            ctx.error("compile-time slice invariant violated: negative end bound \(rawHi)")
        }
        if let lo = loOpt, let rawHi = rawHiOpt, lo > rawHi {
            ctx.error("compile-time slice invariant violated: start (\(lo)) > end (\(rawHi))")
        }
        if let baseLen, let rawHi = rawHiOpt, inclusive ? (rawHi >= baseLen) : (rawHi > baseLen) {
            ctx.error(
                "compile-time slice out of bounds: \(inclusive ? "inclusive " : "")end (\(rawHi)) exceeds span length (\(baseLen))"
            )
        }
        if case .span(let elem) = baseTy.unwrappedSecret { return .span(elem) }
        return baseTy
    }
}

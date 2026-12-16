internal import AlParse

extension Checker {
    /// Broad value categories. An argument in a different category from its parameter cannot be converted (an
    /// integer is not a span or a function), so the call is rejected instead of being emitted as a type pun.
    enum ValueCategory: String {
        case integer
        case float
        case bool
        case span
        case function

        init?(_ ty: AlType) {
            switch ty.unwrappedSecret {
                case .u8, .u16, .u32, .u64, .usize, .u128, .i32, .i64, .i128: self = .integer
                case .f32, .f64: self = .float
                case .bool: self = .bool
                case .span: self = .span
                case .fnType: self = .function
                default: return nil  // named, generic, SIMD and unknown types are left to their own rules
            }
        }

        var description: String {
            switch self {
                case .integer: "an integer"
                case .float: "a floating-point value"
                case .bool: "a bool"
                case .span: "a span"
                case .function: "a function"
            }
        }
    }

    /// Compares each argument's category with its parameter's; an instance call's signature lists `self` first.
    static func checkArgumentCategories(name: String, args: [CallArg], argTypes: [AlType], ctx: inout FunctionContext) {
        guard let sig = ctx.fnSigs[name] else { return }
        rejectLentLinearTemporaries(name: name, args: args, argTypes: argTypes, ctx: &ctx)
        let params: ArraySlice<AlType>
        if sig.params.count == argTypes.count {
            params = sig.params[...]
        } else if sig.params.count == argTypes.count + 1 {
            params = sig.params.dropFirst()
        } else {
            return  // arity errors are reported separately
        }
        checkArgumentCategories(name: name, params: params, args: args, argTypes: argTypes, ctx: &ctx)
    }

    /// The same check against explicit parameter types (a call through a function-typed local).
    static func checkArgumentCategories(
        name: String,
        params: ArraySlice<AlType>,
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) {
        for (index, (argTy, paramTy)) in zip(argTypes, params).enumerated() {
            let site = (index: index, name: name)
            if index < args.count,
                checkBlockClosureArgument(args[index].value, type: argTy, param: paramTy, at: site, ctx: &ctx)
            {
                continue
            }
            if index < args.count, case .closure(let cParams, let cBody) = args[index].value,
                case .fnType(let expParams, let expRet) = paramTy.unwrappedSecret
            {
                if cParams.count != expParams.count {
                    ctx.error(
                        "closure argument \(index + 1) of '\(name)' expects \(expParams.count) parameter(s), got \(cParams.count)"
                    )
                }
                let retyped = checkClosureWithExpected(
                    params: cParams,
                    body: cBody,
                    expectedParams: expParams,
                    expectedReturn: expRet,
                    ctx: &ctx
                )
                if case .fnType(_, let gotRet) = retyped.unwrappedSecret {
                    checkConcreteTypeCompatibility(
                        expected: expRet,
                        actual: gotRet,
                        what: "closure argument \(index + 1) of '\(name)'",
                        ctx: &ctx
                    )
                }
                continue
            }
            if index < args.count, isNamedFunctionValue(args[index].value, ctx: ctx) {
                checkNamedFunctionArgument(args[index].value, index: index, name: name, paramTy: paramTy, ctx: &ctx)
                continue
            }
            if index < args.count, case .arrayLit = args[index].value, case .span = paramTy.unwrappedSecret {
                continue
            }
            if case .span(let aElem) = argTy.unwrappedSecret, case .span(let pElem) = paramTy.unwrappedSecret,
                aElem.unwrappedSecret != pElem.unwrappedSecret
            {
                ctx.error(
                    "argument \(index + 1) of '\(name)' is 'Span<\(aElem)>' but the parameter expects 'Span<\(pElem)>'"
                )
                continue
            }
            if case .structType("Str") = argTy.unwrappedSecret,
                let pOwner = structTypeName(paramTy), pOwner != "Str"
            {
                ctx.error(
                    "argument \(index + 1) of '\(name)' is string literal 'Str' but the parameter expects '\(pOwner)'"
                )
                continue
            }
            if checkNamedTypeMismatch(index: index, name: name, argTy: argTy, paramTy: paramTy, ctx: &ctx) { continue }
            if checkSimdMismatch(index: index, name: name, argTy: argTy, paramTy: paramTy, ctx: &ctx) { continue }
            guard let argCat = ValueCategory(argTy), let paramCat = ValueCategory(paramTy) else {
                continue
            }
            if argCat != paramCat {
                ctx.error(
                    "argument \(index + 1) of '\(name)' is \(argCat.description) but the parameter expects \(paramCat.description)"
                )
            } else {
                let argExpr = index < args.count ? args[index].value : nil
                checkConcreteTypeCompatibility(
                    expected: paramTy,
                    actual: argTy,
                    actualExpr: argExpr,
                    what: "argument \(index + 1) of '\(name)'",
                    ctx: &ctx
                )
            }
        }
    }

    /// A `{ … }` block passed where a zero-parameter function is expected is that function's body
    /// (`stack(spacing: 12) { leaf(5) }`): its value is checked against the function's return type. Returns
    /// whether the argument was such a block.
    private static func checkBlockClosureArgument(
        _ arg: Expr,
        type argTy: AlType,
        param paramTy: AlType,
        at site: (index: Int, name: String),
        ctx: inout FunctionContext
    ) -> Bool {
        let (index, name) = site
        guard case .block(let body) = arg, case .fnType(let expParams, let expRet) = paramTy.unwrappedSecret,
            expParams.isEmpty
        else {
            // Any other argument: a constant must fit the parameter's type.
            checkLiteralFits(arg, as: paramTy, what: "argument \(index + 1) of '\(name)'", ctx: &ctx)
            return false
        }
        guard expRet != .void else { return true }
        let what = "closure argument \(index + 1) of '\(name)'"
        // An integer literal result adopts the function's return type; its range is checked instead.
        let literalResult = body.trailingExpr.map(isPureIntegerLiteral) ?? false
        if !(literalResult && expRet.unwrappedSecret.isInt) {
            checkConcreteTypeCompatibility(expected: expRet, actual: argTy, what: what, ctx: &ctx)
        }
        checkLiteralFits(arg, as: expRet, what: what, ctx: &ctx)
        return true
    }

    /// A struct or enum value where an integer, float, bool, span or function is expected, or the reverse. Returns
    /// whether an error was reported. Generic parameters and `Str` (string literals) are left to other rules.
    private static func checkNamedTypeMismatch(
        index: Int,
        name: String,
        argTy: AlType,
        paramTy: AlType,
        ctx: inout FunctionContext
    ) -> Bool {
        let argNamed = namedValueTypeName(argTy, ctx: ctx)
        let paramNamed = namedValueTypeName(paramTy, ctx: ctx)
        if let argNamed, let paramNamed, argNamed != paramNamed {
            ctx.error(
                "argument \(index + 1) of '\(name)' is a '\(argNamed)' but the parameter expects a '\(paramNamed)'"
            )
            return true
        }
        if let argNamed, let paramCat = ValueCategory(paramTy) {
            ctx.error(
                "argument \(index + 1) of '\(name)' is a '\(argNamed)' but the parameter expects \(paramCat.description)"
            )
            return true
        }
        if let paramNamed, let argCat = ValueCategory(argTy) {
            ctx.error(
                "argument \(index + 1) of '\(name)' is \(argCat.description) but the parameter expects a '\(paramNamed)'"
            )
            return true
        }
        return false
    }

    /// The name of a declared struct or enum type (not `Str`, not a generic parameter).
    private static func namedValueTypeName(_ ty: AlType, ctx: FunctionContext) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n):
                return n != "Str" && (ctx.structLayouts[n] != nil || ctx.enumLayouts[n] != nil) ? n : nil
            case .enumType(let n):
                return n
            default:
                return nil
        }
    }

    /// A named function passed as a value: the parameter must be a function type of the same shape (arity,
    /// parameter and result types). Anywhere else, a function is the wrong kind of value.
    private static func checkNamedFunctionArgument(
        _ value: Expr,
        index: Int,
        name: String,
        paramTy: AlType,
        ctx: inout FunctionContext
    ) {
        guard case .fnType(let expParams, let expRet) = paramTy.unwrappedSecret else {
            // Only a generic parameter can stand for a function; every concrete non-function type is a mismatch.
            if !isGenericParameter(paramTy, ctx: ctx) {
                ctx.error(
                    "argument \(index + 1) of '\(name)' is a function but the parameter expects "
                        + valueDescription(paramTy, ctx: ctx)
                )
            }
            return
        }
        let key: String? =
            switch value {
                case .ident(let n): n
                case .member(.ident(let owner), let m): "\(owner).\(m)"
                default: nil
            }
        guard let key, let sig = ctx.fnSigs[key] else { return }
        // A bare name was already checked where the identifier was read.
        if case .member = value { rejectIsolatedFunctionValue(key, ctx: &ctx) }
        checkConcreteTypeCompatibility(
            expected: .fnType(params: expParams, returnType: expRet),
            actual: .fnType(params: sig.params, returnType: sig.returnType),
            what: "function argument \(index + 1) of '\(name)'",
            ctx: &ctx
        )
    }

    /// A SIMD vector where another kind of value is expected, or a vector of a different shape.
    private static func checkSimdMismatch(
        index: Int,
        name: String,
        argTy: AlType,
        paramTy: AlType,
        ctx: inout FunctionContext
    ) -> Bool {
        let arg = argTy.unwrappedSecret
        let param = paramTy.unwrappedSecret
        switch (arg, param) {
            case (.simd(let aLanes, let aElem), .simd(let pLanes, let pElem)):
                guard aLanes != pLanes || aElem.unwrappedSecret != pElem.unwrappedSecret else { return false }
            case (.simd, _):
                guard ValueCategory(param) != nil || namedValueTypeName(param, ctx: ctx) != nil else { return false }
            case (_, .simd):
                guard ValueCategory(arg) != nil || namedValueTypeName(arg, ctx: ctx) != nil else { return false }
            default:
                return false
        }
        ctx.error(
            "argument \(index + 1) of '\(name)' is \(valueDescription(arg, ctx: ctx)) "
                + "but the parameter expects \(valueDescription(param, ctx: ctx))"
        )
        return true
    }

    /// How a value's type reads in a diagnostic: `a 'Simd16<u8>'`, `an integer`, `a 'Pair'`.
    private static func valueDescription(_ ty: AlType, ctx: FunctionContext) -> String {
        if case .simd(let lanes, let elem) = ty.unwrappedSecret {
            let elemName = ValueCategory(elem) == .float ? (elem == .f32 ? "f32" : "f64") : "\(elem)"
            return "a 'Simd\(lanes)<\(elemName)>'"
        }
        if let named = namedValueTypeName(ty, ctx: ctx) { return "a '\(named)'" }
        return ValueCategory(ty)?.description ?? "a value of another type"
    }

    /// A type with no layout of its own: a generic parameter of the callee (checked after specialization).
    private static func isGenericParameter(_ ty: AlType, ctx: FunctionContext) -> Bool {
        guard case .structType(let n) = ty.unwrappedSecret else { return false }
        return ctx.structLayouts[n] == nil && ctx.enumLayouts[n] == nil && n != "Str"
    }

    private static func isNamedFunctionValue(_ expr: Expr, ctx: FunctionContext) -> Bool {
        switch expr {
            case .ident(let n): return ctx.env[n] == nil && ctx.fnSigs[n] != nil
            case .member(.ident(let owner), let m): return ctx.env[owner] == nil && ctx.fnSigs["\(owner).\(m)"] != nil
            default: return false
        }
    }
}

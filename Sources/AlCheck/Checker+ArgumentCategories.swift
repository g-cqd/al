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
                case .u8, .u16, .u32, .u64, .usize, .i32, .i64: self = .integer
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
        let params: ArraySlice<AlType>
        if sig.params.count == argTypes.count {
            params = sig.params[...]
        } else if sig.params.count == argTypes.count + 1 {
            params = sig.params.dropFirst()
        } else {
            return  // arity errors are reported separately
        }
        for (index, (argTy, paramTy)) in zip(argTypes, params).enumerated() {
            // Closure literals and named functions passed as values are typed by their result, not as functions.
            if index < args.count, isFunctionValue(args[index].value, ctx: ctx) { continue }
            guard let argCat = ValueCategory(argTy), let paramCat = ValueCategory(paramTy), argCat != paramCat else {
                continue
            }
            ctx.error(
                "argument \(index + 1) of '\(name)' is \(argCat.description) but the parameter expects \(paramCat.description)"
            )
        }
    }

    private static func isFunctionValue(_ expr: Expr, ctx: FunctionContext) -> Bool {
        switch expr {
            case .closure: return true
            case .ident(let n): return ctx.env[n] == nil && ctx.fnSigs[n] != nil
            case .member(.ident(let owner), let m): return ctx.env[owner] == nil && ctx.fnSigs["\(owner).\(m)"] != nil
            default: return false
        }
    }
}

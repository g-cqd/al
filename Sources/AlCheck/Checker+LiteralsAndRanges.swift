internal import AlParse

extension Checker {
    struct BindingRewriteSpec {
        let name: String
        let ty: TypeExpr?
        let val: Expr
        let isVar: Bool
    }

    private static func targetBaseExpr(from ty: TypeExpr) -> (typeName: String, baseExpr: Expr)? {
        guard case .named(let name, let args) = ty else { return nil }
        if args.isEmpty {
            return (name, .ident(name))
        }
        guard let specName = specializedStructName(name, args: args) else { return nil }
        return (specName, .genericType(name: name, args: args))
    }

    /// Rewrites scalar or span-based `ExpressibleBy*Literal` expressions (`Integer`, `Float`, `Boolean`,
    /// `String`, or `from_array_literal` value structs) when the expected target type implements the protocol.
    static func rewriteScalarOrSpanLiteralForTarget(
        _ expr: Expr,
        targetType: AlType,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        guard let tn = nominalTypeName(targetType) else { return nil }
        return rewriteScalarOrSpanLiteralForTypeName(expr, typeName: tn, baseExpr: .ident(tn), env: env, ctx: &ctx)
    }

    private static func rewriteContextualExprForTypeName(
        _ expr: Expr,
        typeName: String,
        baseExpr: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        switch expr {
            case .contextualMember(let name, nil):
                let isCase = ctx.enumLayouts[typeName]?.case(name) != nil
                if ctx.hasMethod(typeName, "__get_\(name)") {
                    return .call(callee: .member(base: baseExpr, name: "__get_\(name)"), genericArgs: [], args: [])
                }
                guard isCase || ctx.hasMethod(typeName, constantPrefix + name) else { return nil }
                return .member(base: baseExpr, name: name)
            case .contextualMember(let name, let args?):
                guard ctx.isStaticMethod(typeName, name) || ctx.enumLayouts[typeName]?.case(name) != nil else {
                    return nil
                }
                let rArgs = args.map {
                    CallArg(
                        label: $0.label,
                        mode: $0.mode,
                        value: rewriteExprSugar($0.value, env: env, ctx: &ctx),
                        isSpread: $0.isSpread
                    )
                }
                return .call(callee: .member(base: baseExpr, name: name), genericArgs: [], args: rArgs)
            case .ifExpr(let cond, let tb, let eb):
                var tEnv = env
                var eEnv = env
                let prevRet = ctx.currentReturnType
                ctx.currentReturnType =
                    ctx.linearTypes.contains(typeName)
                    ? .linear(typeName)
                    : (ctx.enumLayouts[typeName] != nil ? .enumType(typeName) : .structType(typeName))
                defer { ctx.currentReturnType = prevRet }
                return .ifExpr(
                    cond: rewriteExprSugar(cond, env: env, ctx: &ctx),
                    thenBranch: rewriteBlockSugar(tb, env: &tEnv, ctx: &ctx),
                    elseBranch: eb.map { rewriteBlockSugar($0, env: &eEnv, ctx: &ctx) }
                )
            default:
                return nil
        }
    }

    private static func rewriteScalarOrSpanLiteralForTypeName(
        _ expr: Expr,
        typeName: String,
        baseExpr: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        if let contextual = rewriteContextualExprForTypeName(
            expr,
            typeName: typeName,
            baseExpr: baseExpr,
            env: env,
            ctx: &ctx
        ) {
            return contextual
        }
        switch expr {
            case .contextualInit(let args):
                if let initName = contextualInitializerName(typeName: typeName, args: args, ctx: ctx) {
                    let rArgs = args.map {
                        CallArg(
                            label: $0.label,
                            mode: $0.mode,
                            value: rewriteExprSugar($0.value, env: env, ctx: &ctx),
                            isSpread: $0.isSpread
                        )
                    }
                    return .call(callee: .member(base: baseExpr, name: initName), genericArgs: [], args: rArgs)
                }
                if args.isEmpty, ctx.hasMethod(typeName, "empty") {
                    return .call(callee: .member(base: baseExpr, name: "empty"), genericArgs: [], args: [])
                }
                if !args.isEmpty, ctx.hasMethod(typeName, "create") {
                    let rArgs = args.map {
                        CallArg(
                            label: $0.label,
                            mode: $0.mode,
                            value: rewriteExprSugar($0.value, env: env, ctx: &ctx),
                            isSpread: $0.isSpread
                        )
                    }
                    return .call(callee: .member(base: baseExpr, name: "create"), genericArgs: [], args: rArgs)
                }
                return nil
            case .intLit, .bigIntLit, .unary(.neg, .intLit), .unary(.neg, .bigIntLit), .floatLit,
                .unary(.neg, .floatLit),
                .boolLit:
                let kind: String =
                    switch expr {
                        case .boolLit: "Boolean"
                        case .floatLit, .unary(.neg, .floatLit): "Float"
                        default: "Integer"
                    }
                return literalConstruction(kind: kind, typeName: typeName, base: baseExpr, value: expr, ctx: ctx)
            case .stringLit:
                // A string literal builds the value from its exact bytes (embedded NULs included): `init(bytes:)`.
                if let fromBytes = ctx.constructorName(typeName, labels: ["bytes"], legacy: "fromBytes") {
                    let label: String? = fromBytes == "fromBytes" ? nil : "bytes"
                    return .call(
                        callee: .member(base: baseExpr, name: fromBytes),
                        genericArgs: [],
                        args: [CallArg(label: label, mode: .borrow, value: expr)]
                    )
                }
                return literalConstruction(kind: "String", typeName: typeName, base: baseExpr, value: expr, ctx: ctx)
            case .arrayLit(let elems):
                if elems.contains(where: {
                    guard case .spread = $0 else { return false }
                    return true
                }) {
                    return nil
                }
                guard ctx.constructorName(typeName, labels: ["arrayLiteral"], legacy: "fromArrayLiteral") != nil else {
                    return nil
                }
                let spanExpr = lowerArrayLitToStackSpan(elems, env: env, ctx: &ctx)
                return literalConstruction(kind: "Array", typeName: typeName, base: baseExpr, value: spanExpr, ctx: ctx)
            default:
                return nil
        }
    }

    /// A literal of `kind` (`Integer`, `Float`, `Boolean`, `String`, `Array`) converted to `typeName`: through
    /// `init(integerLiteral:)` (…`floatLiteral`, `booleanLiteral`, `stringLiteral`, `arrayLiteral`), or the legacy
    /// `fromIntegerLiteral(_:)` family while a type still declares it. `nil` when the type accepts no such literal.
    private static func literalConstruction(
        kind: String,
        typeName: String,
        base: Expr,
        value: Expr,
        ctx: SugarRewriteContext
    ) -> Expr? {
        let label = kind.prefix(1).lowercased() + kind.dropFirst() + "Literal"
        guard let name = ctx.constructorName(typeName, labels: [label], legacy: "from\(kind)Literal") else {
            return nil
        }
        let argLabel: String? = name.hasPrefix("init") ? label : nil
        return .call(
            callee: .member(base: base, name: name),
            genericArgs: [],
            args: [CallArg(label: argLabel, mode: .borrow, value: value)]
        )
    }

    static func rewriteBindingWithLiteralSugar(
        _ spec: BindingRewriteSpec,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let makeBind: (TypeExpr?, Expr) -> Stmt = { ty, expr in
            spec.isVar
                ? .varBind(name: spec.name, type: ty, value: expr)
                : .letBind(name: spec.name, type: ty, value: expr)
        }
        if case .range(let lo, let hi, let inc) = spec.val {
            let rLo = rewriteExprSugar(lo, env: env, ctx: &ctx)
            let rHi = rewriteExprSugar(hi, env: env, ctx: &ctx)
            ctx.flushPreStmts(into: &out)
            ctx.rangeBindings[spec.name] = RangeBinding(start: rLo, end: rHi, inclusive: inc)
            env[spec.name] = .usize
            out.append(makeBind(spec.ty, .range(start: rLo, end: rHi, inclusive: inc)))
            return
        }
        if tryEmitSpanConstructorBinding(spec, env: &env, ctx: &ctx, into: &out) {
            return
        }
        if tryEmitTypedSpanArrayLiteral(spec, env: &env, ctx: &ctx, into: &out) {
            return
        }
        if let ty = spec.ty, let target = targetBaseExpr(from: ty) {
            if let litCall = rewriteScalarOrSpanLiteralForTypeName(
                spec.val,
                typeName: target.typeName,
                baseExpr: target.baseExpr,
                env: env,
                ctx: &ctx
            ) {
                ctx.flushPreStmts(into: &out)
                bindInferred(name: spec.name, type: ty, value: litCall, env: &env, ctx: ctx)
                out.append(makeBind(ty, litCall))
                return
            }
            if case .arrayLit(let elems) = spec.val,
                ctx.constructorName(target.typeName, labels: [], legacy: "empty") != nil,
                ctx.hasMethod(target.typeName, "append")
            {
                emitArrayLiteralBuilder(spec, target: target, elems: elems, env: &env, ctx: &ctx, into: &out)
                return
            }
            if case .dictLit(let entries) = spec.val,
                ctx.constructorName(target.typeName, labels: [], legacy: "empty") != nil,
                ctx.hasMethod(target.typeName, "set")
            {
                emitDictLiteralBuilder(
                    spec,
                    target: (ty, target.baseExpr),
                    entries: entries,
                    env: &env,
                    ctx: &ctx,
                    into: &out
                )
                return
            }
        }
        if tryRewriteCollectionConversionOrSpread(spec, env: &env, ctx: &ctx, into: &out) { return }
        if case .dictLit(let entries) = spec.val {
            let u64Ty = TypeExpr.named(name: "u64", args: [])
            let defaultTy = TypeExpr.named(name: "Dictionary", args: [u64Ty, u64Ty])
            let baseExpr = Expr.genericType(name: "Dictionary", args: [u64Ty, u64Ty])
            emitDictLiteralBuilder(
                spec,
                target: (spec.ty ?? defaultTy, baseExpr),
                entries: entries,
                env: &env,
                ctx: &ctx,
                into: &out
            )
            return
        }
        let rv = rewriteExprSugar(spec.val, env: env, ctx: &ctx)
        ctx.flushPreStmts(into: &out)
        bindInferred(name: spec.name, type: spec.ty, value: rv, env: &env, ctx: ctx)
        out.append(makeBind(spec.ty, rv))
    }

    private static func tryRewriteCollectionConversionOrSpread(
        _ spec: BindingRewriteSpec,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) -> Bool {
        if case .call(.ident("Array"), let gArgs, let args) = spec.val, gArgs.isEmpty, args.count == 1,
            args[0].label == nil
        {
            let srcExpr = args[0].value
            let elemTyExpr = inferElementTypeExpr(of: srcExpr, env: env, ctx: ctx)
            let targetTy: TypeExpr = spec.ty ?? .named(name: "Array", args: [elemTyExpr])
            emitArrayLiteralBuilder(
                BindingRewriteSpec(name: spec.name, ty: targetTy, val: spec.val, isVar: true),
                target: ("Array", .genericType(name: "Array", args: [elemTyExpr])),
                elems: [.spread(srcExpr)],
                env: &env,
                ctx: &ctx,
                into: &out
            )
            return true
        }
        if case .call(.ident("String"), let gArgs, let args) = spec.val, gArgs.isEmpty, args.count == 1,
            args[0].label == nil,
            ctx.constructorName("String", labels: [], legacy: "empty") != nil, ctx.hasMethod("String", "append")
        {
            let targetTy: TypeExpr = spec.ty ?? .named(name: "String", args: [])
            emitArrayLiteralBuilder(
                BindingRewriteSpec(name: spec.name, ty: targetTy, val: spec.val, isVar: true),
                target: ("String", .ident("String")),
                elems: [.spread(args[0].value)],
                env: &env,
                ctx: &ctx,
                into: &out
            )
            return true
        }
        if case .arrayLit(let elems) = spec.val, spec.ty == nil,
            let sp = elems.first(where: {
                guard case .spread = $0 else { return false }
                return true
            }),
            case .spread(let inner) = sp
        {
            let elemTyExpr = inferElementTypeExpr(of: inner, env: env, ctx: ctx)
            emitArrayLiteralBuilder(
                BindingRewriteSpec(
                    name: spec.name,
                    ty: .named(name: "Array", args: [elemTyExpr]),
                    val: spec.val,
                    isVar: true
                ),
                target: ("Array", .genericType(name: "Array", args: [elemTyExpr])),
                elems: elems,
                env: &env,
                ctx: &ctx,
                into: &out
            )
            return true
        }
        return false
    }

    /// Returns `true` when `elems` is a non-empty list of compile-time integer/char/bool constants
    /// whose element type can be placed directly in read-only `.rodata` (`private unnamed_addr constant`).
    static func isConstScalarArrayLit(_ elems: [Expr], elemType: AlType) -> Bool {
        guard !elems.isEmpty else { return false }
        switch elemType.unwrappedSecret {
            case .u8, .u16, .u32, .u64, .usize, .i32, .i64, .bool:
                break
            default:
                return false
        }
        return elems.allSatisfy { expr in
            switch expr {
                case .intLit, .bigIntLit, .charLit, .boolLit: true
                case .unary(.neg, .intLit): true
                default: false
            }
        }
    }

    private static func unwrapSpanElemTypeExpr(_ ty: TypeExpr) -> TypeExpr? {
        switch ty {
            case .secret(let inner), .untrusted(let inner):
                return unwrapSpanElemTypeExpr(inner)
            case .named("Span", let args):
                return args.first
            default:
                return nil
        }
    }

    private static func tryEmitTypedSpanArrayLiteral(
        _ spec: BindingRewriteSpec,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) -> Bool {
        guard let ty = spec.ty, let elemTyExpr = unwrapSpanElemTypeExpr(ty)
        else { return false }
        var unusedDiags: [CheckDiagnostic] = []
        let elemAlTy = resolveType(
            elemTyExpr,
            linearTypes: ctx.linearTypes,
            enumNames: ctx.enumNames,
            fn: "",
            into: &unusedDiags
        )
        let rewrittenElems: [Expr]
        switch spec.val {
            case .arrayLit(let elems) where !elems.isEmpty:
                rewrittenElems = elems.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
                // Non-scalar elements (`Span<Struct>`, `Span<Enum>`) or immutable constant scalar literals
                // stay as `.arrayLit` so LLVM emits an exact typed `[N x %struct.T]` alloca or `.rodata` global!
                let isAggregateElem = elemAlTy.portableBitWidth == nil
                if isAggregateElem || (!spec.isVar && isConstScalarArrayLit(rewrittenElems, elemType: elemAlTy)) {
                    ctx.flushPreStmts(into: &out)
                    env[spec.name] = resolveType(
                        ty,
                        linearTypes: ctx.linearTypes,
                        enumNames: ctx.enumNames,
                        fn: "",
                        into: &unusedDiags
                    )
                    if spec.isVar {
                        out.append(.varBind(name: spec.name, type: ty, value: .arrayLit(rewrittenElems)))
                    } else {
                        out.append(.letBind(name: spec.name, type: ty, value: .arrayLit(rewrittenElems)))
                    }
                    return true
                }
            case .stringLit(let raw) where spec.isVar && elemAlTy == .u8:
                let bytes = decodeStringLiteralBytes(raw)
                guard !bytes.isEmpty else { return false }
                rewrittenElems = bytes.map { Expr.intLit(Int64($0)) }
            default:
                return false
        }
        let allocCall = Expr.call(
            callee: .member(base: .ident("StackBuf"), name: stackBufAllocMethod(for: elemAlTy)),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: .intLit(Int64(rewrittenElems.count)))]
        )
        ctx.flushPreStmts(into: &out)
        env[spec.name] = .span(elemAlTy)
        let targetName = spec.isVar ? spec.name : ctx.freshTemp("span")
        out.append(.varBind(name: targetName, type: ty, value: allocCall))
        for (idx, val) in rewrittenElems.enumerated() {
            out.append(.indexAssign(target: targetName, index: .intLit(Int64(idx)), value: val))
        }
        if !spec.isVar {
            out.append(.letBind(name: spec.name, type: ty, value: .ident(targetName)))
        }
        return true
    }

    private static func decodeStringLiteralBytes(_ raw: String) -> [UInt8] {
        StringLiteral.bytes(raw)
    }

    static func typeExpr(from alType: AlType) -> TypeExpr {
        switch alType.unwrappedSecret {
            case .u8: .named(name: "u8", args: [])
            case .u16: .named(name: "u16", args: [])
            case .u32: .named(name: "u32", args: [])
            case .u64: .named(name: "u64", args: [])
            case .u128: .named(name: "u128", args: [])
            case .i128: .named(name: "i128", args: [])
            case .i32: .named(name: "i32", args: [])
            case .i64: .named(name: "i64", args: [])
            case .usize: .named(name: "usize", args: [])
            case .f32: .named(name: "f32", args: [])
            case .f64: .named(name: "f64", args: [])
            case .bool: .named(name: "bool", args: [])
            default: .named(name: "u64", args: [])
        }
    }

    static func inferElementTypeExpr(of expr: Expr, env: [String: AlType], ctx: SugarRewriteContext) -> TypeExpr {
        if case .stringLit = expr { return .named(name: "u8", args: []) }
        if case .member(_, let m) = expr, m == "utf8" { return .named(name: "u8", args: []) }
        if let ty = inferSugarType(expr, env: env, ctx: ctx) {
            if case .span(let elem) = ty.unwrappedSecret { return typeExpr(from: elem) }
            if let tn = nominalTypeName(ty) {
                if tn == "String" || tn == "Str" { return .named(name: "u8", args: []) }
                if let sig = ctx.fnSigs["\(tn).op_subscript"] { return typeExpr(from: sig.returnType) }
                if let sig = ctx.fnSigs["\(tn).elem_at"] { return typeExpr(from: sig.returnType) }
            }
        }
        return .named(name: "u8", args: [])
    }
}

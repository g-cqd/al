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

    private static func rewriteScalarOrSpanLiteralForTypeName(
        _ expr: Expr,
        typeName: String,
        baseExpr: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        switch expr {
            case .contextualInit(let args):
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
            case .intLit, .unary(.neg, .intLit):
                guard ctx.hasMethod(typeName, "fromIntegerLiteral") else { return nil }
                return .call(
                    callee: .member(base: baseExpr, name: "fromIntegerLiteral"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: expr)]
                )
            case .floatLit, .unary(.neg, .floatLit):
                guard ctx.hasMethod(typeName, "fromFloatLiteral") else { return nil }
                return .call(
                    callee: .member(base: baseExpr, name: "fromFloatLiteral"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: expr)]
                )
            case .boolLit:
                guard ctx.hasMethod(typeName, "fromBooleanLiteral") else { return nil }
                return .call(
                    callee: .member(base: baseExpr, name: "fromBooleanLiteral"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: expr)]
                )
            case .stringLit:
                guard ctx.hasMethod(typeName, "fromStringLiteral") else { return nil }
                return .call(
                    callee: .member(base: baseExpr, name: "fromStringLiteral"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: expr)]
                )
            case .arrayLit(let elems):
                if elems.contains(where: {
                    guard case .spread = $0 else { return false }
                    return true
                }) {
                    return nil
                }
                guard ctx.hasMethod(typeName, "fromArrayLiteral") else { return nil }
                let spanExpr = lowerArrayLitToStackSpan(elems, env: env, ctx: &ctx)
                return .call(
                    callee: .member(base: baseExpr, name: "fromArrayLiteral"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: spanExpr)]
                )
            default:
                return nil
        }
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
                ctx.hasMethod(target.typeName, "empty"),
                ctx.hasMethod(target.typeName, "append")
            {
                emitArrayLiteralBuilder(spec, target: target, elems: elems, env: &env, ctx: &ctx, into: &out)
                return
            }
            if case .dictLit(let entries) = spec.val,
                ctx.hasMethod(target.typeName, "empty"),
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
            ctx.hasMethod("String", "empty"), ctx.hasMethod("String", "append")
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
                case .intLit, .charLit, .boolLit: true
                case .unary(.neg, .intLit): true
                default: false
            }
        }
    }

    private static func tryEmitTypedSpanArrayLiteral(
        _ spec: BindingRewriteSpec,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) -> Bool {
        guard let ty = spec.ty, case .named(let typeName, let args) = ty,
            typeName == "Span", let elemTyExpr = args.first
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
                // Immutable constant `let buf: Span<T> = [c0, c1, ...]` stays as `.arrayLit`
                // so Lane-2 LLVM emits a zero-cost `.rodata` global constant with zero stack stores!
                if !spec.isVar, isConstScalarArrayLit(rewrittenElems, elemType: elemAlTy) {
                    ctx.flushPreStmts(into: &out)
                    env[spec.name] = .span(elemAlTy)
                    out.append(.letBind(name: spec.name, type: ty, value: .arrayLit(rewrittenElems)))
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
        var s = raw
        if s.hasPrefix("b\"") { s.removeFirst() }
        if s.hasPrefix("\""), s.hasSuffix("\""), s.count >= 2 {
            s.removeFirst()
            s.removeLast()
        }
        var out: [UInt8] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count {
                switch chars[i + 1] {
                    case "n": out.append(0x0A)
                    case "r": out.append(0x0D)
                    case "t": out.append(0x09)
                    case "\\": out.append(0x5C)
                    case "\"": out.append(0x22)
                    case "'": out.append(0x27)
                    case "0": out.append(0x00)
                    default: out.append(contentsOf: String(chars[i + 1]).utf8)
                }
                i += 2
            } else {
                out.append(contentsOf: String(chars[i]).utf8)
                i += 1
            }
        }
        return out
    }

    static func typeExpr(from alType: AlType) -> TypeExpr {
        switch alType.unwrappedSecret {
            case .u8: .named(name: "u8", args: [])
            case .u16: .named(name: "u16", args: [])
            case .u32: .named(name: "u32", args: [])
            case .u64: .named(name: "u64", args: [])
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

    private static func emitArrayLiteralBuilder(
        _ spec: BindingRewriteSpec,
        target: (typeName: String, baseExpr: Expr),
        elems: [Expr],
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let hasSpread = elems.contains {
            if case .spread = $0 { return true }
            return false
        }
        let canPresize =
            !elems.isEmpty && !hasSpread && ctx.hasMethod(target.typeName, "create")
            && !(ctx.fnSigs["\(target.typeName).create"]?.isThrows ?? false)
        let arrInit: Expr =
            if canPresize {
                .call(
                    callee: .member(base: target.baseExpr, name: "create"),
                    genericArgs: [],
                    args: [CallArg(label: "capacity", mode: .borrow, value: .intLit(Int64(elems.count)))]
                )
            } else {
                .call(callee: .member(base: target.baseExpr, name: "empty"), genericArgs: [], args: [])
            }
        ctx.flushPreStmts(into: &out)
        bindInferred(name: spec.name, type: spec.ty, value: arrInit, env: &env, ctx: ctx)
        out.append(
            spec.isVar
                ? .varBind(name: spec.name, type: spec.ty, value: arrInit)
                : .letBind(name: spec.name, type: spec.ty, value: arrInit)
        )
        for elem in elems {
            if case .spread(let src) = elem {
                let itemVar = ctx.freshTemp("el")
                let appendStmt = Stmt.expr(
                    .call(
                        callee: .member(base: .ident(spec.name), name: "append"),
                        genericArgs: [],
                        args: [CallArg(label: nil, mode: .borrow, value: .ident(itemVar))]
                    )
                )
                let loop = ForInStmt(
                    binding: itemVar,
                    collection: src,
                    invariant: nil,
                    limit: nil,
                    body: BlockExpr(statements: [appendStmt], trailingExpr: nil)
                )
                desugarForIn(loop, env: &env, ctx: &ctx, into: &out)
            } else {
                let rElem = rewriteExprSugar(elem, env: env, ctx: &ctx)
                ctx.flushPreStmts(into: &out)
                let arg = CallArg(label: nil, mode: .borrow, value: rElem)
                out.append(
                    .expr(.call(callee: .member(base: .ident(spec.name), name: "append"), genericArgs: [], args: [arg]))
                )
            }
        }
    }

    private static func emitDictLiteralBuilder(
        _ spec: BindingRewriteSpec,
        target: (resolvedTy: TypeExpr, baseExpr: Expr),
        entries: [DictEntry],
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let dictInit = Expr.call(callee: .member(base: target.baseExpr, name: "empty"), genericArgs: [], args: [])
        let rewrittenEntries = entries.map {
            (rewriteExprSugar($0.key, env: env, ctx: &ctx), rewriteExprSugar($0.value, env: env, ctx: &ctx))
        }
        ctx.flushPreStmts(into: &out)
        bindInferred(name: spec.name, type: target.resolvedTy, value: dictInit, env: &env, ctx: ctx)
        out.append(
            spec.isVar
                ? .varBind(name: spec.name, type: target.resolvedTy, value: dictInit)
                : .letBind(name: spec.name, type: target.resolvedTy, value: dictInit)
        )
        for (k, v) in rewrittenEntries {
            let kArg = CallArg(label: nil, mode: .borrow, value: k)
            let vArg = CallArg(label: nil, mode: .borrow, value: v)
            out.append(
                .expr(.call(callee: .member(base: .ident(spec.name), name: "set"), genericArgs: [], args: [kArg, vArg]))
            )
        }
    }

    /// Lowers `[a, b, c]` to a stack span; the element type comes from the expected `Span<T>` when there is one.
    static func lowerArrayLitToStackSpan(
        _ elems: [Expr],
        elemType expected: AlType? = nil,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let rewritten = elems.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
        let elemTy: AlType =
            expected ?? rewritten.first.flatMap { inferSugarType($0, env: env, ctx: ctx) } ?? .u64
        let allocMethod = stackBufAllocMethod(for: elemTy == .i64 ? .u64 : elemTy)
        let tmpName = ctx.freshTemp("arr")
        let allocCall = Expr.call(
            callee: .member(base: .ident("StackBuf"), name: allocMethod),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: .intLit(Int64(rewritten.count)))]
        )
        ctx.pendingPreStmts.append(.varBind(name: tmpName, type: nil, value: allocCall))
        for (idx, val) in rewritten.enumerated() {
            ctx.pendingPreStmts.append(.indexAssign(target: tmpName, index: .intLit(Int64(idx)), value: val))
        }
        return .ident(tmpName)
    }

    static func lowerDictLitExpr(
        _ entries: [DictEntry],
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let tmpName = ctx.freshTemp("dict")
        let u64Ty = TypeExpr.named(name: "u64", args: [])
        let dictInit = Expr.call(
            callee: .member(base: .genericType(name: "Dictionary", args: [u64Ty, u64Ty]), name: "empty"),
            genericArgs: [],
            args: []
        )
        ctx.pendingPreStmts.append(.varBind(name: tmpName, type: nil, value: dictInit))
        for entry in entries {
            let kArg = CallArg(label: nil, mode: .borrow, value: rewriteExprSugar(entry.key, env: env, ctx: &ctx))
            let vArg = CallArg(label: nil, mode: .borrow, value: rewriteExprSugar(entry.value, env: env, ctx: &ctx))
            ctx.pendingPreStmts.append(
                .expr(.call(callee: .member(base: .ident(tmpName), name: "set"), genericArgs: [], args: [kArg, vArg]))
            )
        }
        return .ident(tmpName)
    }
}

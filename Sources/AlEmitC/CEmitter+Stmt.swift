internal import AlCheck
internal import AlParse

/// Statement, control-flow, and loop emission helpers for `CEmitter`.
extension CEmitter {
    static func emitTrailing(_ expr: Expr, indent: String, isReturn: Bool, ctx: EmitContext) -> String {
        if case .block(let inner) = expr {
            return "\(indent){\n" + emitBlock(inner, indent: indent + "    ", isReturn: isReturn, ctx: ctx)
                + "\(indent)}\n"
        }
        guard isReturn else { return emitExprStmt(expr, indent: indent, ctx: ctx) }
        if case .switchExpr(let subject, let arms) = expr {
            return emitSwitchReturn(subject: subject, arms: arms, indent: indent, ctx: ctx)
        }
        if case .ifExpr(let cond, let thenB, let elseB) = expr {
            var out = "\(indent)if (\(emitCond(cond, ctx: ctx))) {\n"
            out += emitBlock(thenB, indent: indent + "    ", isReturn: true, ctx: ctx)
            out += "\(indent)}"
            if let elseB {
                out += " else {\n"
                out += emitBlock(elseB, indent: indent + "    ", isReturn: true, ctx: ctx)
                out += "\(indent)}"
            }
            return out + "\n"
        }
        let exprStr = emitExpr(expr, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
        let retVal = ctx.isCT ? ctReturnWrap(exprStr, retType: ctx.retType) : exprStr
        if ctx.deferredBlocks.isEmpty {
            return "\(indent)return \(retVal);\n"
        }
        let retCType = cType(ctx.retType)
        var out = "\(indent){ const \(retCType) __al_ret = \(retVal);\n"
        out += emitDeferredBlocks(ctx.deferredBlocks[...], indent: indent + "    ", ctx: ctx)
        out += "\(indent)    return __al_ret; }\n"
        return out
    }

    static func emitStmt(_ stmt: Stmt, indent: String, ctx: EmitContext) -> String {
        switch stmt {
            case .ghostBind, .forIn, .deferStmt, .throwStmt:
                return ""
            case .letBind(let name, let ty, let val), .asyncLetBind(let name, let ty, let val):
                if let spanDecl = emitSpanBind(
                    name: name,
                    ty: ty,
                    val: val,
                    isImmutable: true,
                    indent: indent,
                    ctx: ctx
                ) {
                    return spanDecl
                }
                let cVal = emitBoundExpr(val, targetType: ty, ctx: ctx)
                if name == "_" { return "\(indent)(void)(\(cVal));\n" }
                let resolvedType = ty.map(cTypeFromExpr) ?? inferUnannotatedBindingCType(val, ctx: ctx)
                let bind = "\(indent)const \(resolvedType) \(name) = \(cVal);\n"
                return name.hasPrefix("_") ? bind + "\(indent)(void)\(name);\n" : bind
            case .varBind(let name, let ty, let val):
                if let spanDecl = emitSpanBind(
                    name: name,
                    ty: ty,
                    val: val,
                    isImmutable: false,
                    indent: indent,
                    ctx: ctx
                ) {
                    return spanDecl
                }
                let cVal = emitBoundExpr(val, targetType: ty, ctx: ctx)
                let resolvedType = ty.map(cTypeFromExpr) ?? inferUnannotatedBindingCType(val, ctx: ctx)
                return "\(indent)\(resolvedType) \(name) = \(cVal);\n"
            case .assign(let target, let op, let val):
                return emitAssign(target: target, op: op, val: val, indent: indent, ctx: ctx)
            case .memberAssign(let target, let field, let op, let val):
                return emitAssign(target: "\(target).\(field)", op: op, val: val, indent: indent, ctx: ctx)
            case .indexAssign(let target, let idx, let val):
                let iStr = emitExpr(idx, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
                let vStr = emitExpr(val, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
                return "\(indent)\(target).ptr[\(iStr)] = \(vStr);\n"
            case .returnStmt(let expr):
                guard let expr else {
                    if ctx.deferredBlocks.isEmpty { return "\(indent)return;\n" }
                    return emitDeferredBlocks(ctx.deferredBlocks[...], indent: indent, ctx: ctx) + "\(indent)return;\n"
                }
                let s = emitExpr(expr, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
                let retVal = ctx.isCT ? ctReturnWrap(s, retType: ctx.retType) : s
                if ctx.deferredBlocks.isEmpty {
                    return "\(indent)return \(retVal);\n"
                }
                let retCType = cType(ctx.retType)
                var out = "\(indent){ const \(retCType) __al_ret = \(retVal);\n"
                out += emitDeferredBlocks(ctx.deferredBlocks[...], indent: indent + "    ", ctx: ctx)
                out += "\(indent)    return __al_ret; }\n"
                return out
            case .breakStmt: return "\(indent)break;\n"
            case .continueStmt: return "\(indent)continue;\n"
            case .forRange(let loop): return emitForRange(loop, indent: indent, ctx: ctx)
            case .forCond(let loop):
                var out = "\(indent)while (\(emitCond(loop.cond, ctx: ctx))) {\n"
                out += emitBlock(loop.body, indent: indent + "    ", isReturn: false, ctx: ctx)
                return out + "\(indent)}\n"
            case .expr(let expr):
                return emitExprStmt(expr, indent: indent, ctx: ctx)
        }
    }

    private static func emitForRange(_ loop: ForRangeStmt, indent: String, ctx: EmitContext) -> String {
        let start = emitExpr(loop.start, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
        let end = emitExpr(loop.end, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
        var bodyCtx = ctx
        bodyCtx.varTypes[loop.binding] = .usize
        if loop.inclusive {
            // Overflow-free inclusive loop (`0..=SIZE_MAX` terminates cleanly AND `continue;` runs the step!).
            let doneVar = "__al_done_\(loop.binding)"
            let endVar = "__al_end_\(loop.binding)"
            var out = "\(indent){\n"
            out += "\(indent)    const size_t \(endVar) = (\(end));\n"
            out +=
                "\(indent)    for (size_t \(loop.binding) = (\(start)), \(doneVar) = 0; !\(doneVar) && \(loop.binding) <= \(endVar); \(doneVar) = (\(loop.binding) == \(endVar)), \(loop.binding) += !\(doneVar)) {\n"
            out += emitBlock(loop.body, indent: indent + "        ", isReturn: false, ctx: bodyCtx)
            out += "\(indent)    }\n\(indent)}\n"
            return out
        }
        var out = "\(indent)for (size_t \(loop.binding) = \(start); \(loop.binding) < \(end); ++\(loop.binding)) {\n"
        out += emitBlock(loop.body, indent: indent + "    ", isReturn: false, ctx: bodyCtx)
        return out + "\(indent)}\n"
    }

    private static func emitSpanBind(
        name: String,
        ty: TypeExpr?,
        val: Expr,
        isImmutable: Bool,
        indent: String,
        ctx: EmitContext
    ) -> String? {
        if case .arrayLit(let elems) = val, let spanSpec = spanArraySpec(for: ty) {
            return emitSpanArrayBind(
                name: name,
                elems: elems,
                spec: spanSpec,
                isImmutable: isImmutable,
                indent: indent,
                ctx: ctx
            )
        }
        if case .call(.member(.ident("StackBuf"), let fn), _, let args) = val,
            let rawSpec = stackBufSpec(fn),
            case .intLit(let cap) = args.first?.value, cap >= 0
        {
            let spanSpec = spanArraySpec(for: ty) ?? rawSpec
            let qual = isImmutable ? "const " : ""
            if cap == 0 {
                if name == "_" {
                    return "\(indent){ \(qual)\(spanSpec.spanType) _ = { .ptr = NULL, .count = 0u }; (void)_; }\n"
                }
                let bind = "\(indent)\(qual)\(spanSpec.spanType) \(name) = { .ptr = NULL, .count = 0u };\n"
                return name.hasPrefix("_") ? bind + "\(indent)(void)\(name);\n" : bind
            }
            let backing = "__al_stack_\(name)"
            let arrDecl = "\(indent)\(spanSpec.elemType) \(backing)[\(cap)] = { 0 };\n"
            let bind = "\(indent)\(qual)\(spanSpec.spanType) \(name) = { .ptr = \(backing), .count = \(cap)u };\n"
            if name == "_" {
                return "\(indent){\n    \(arrDecl)    \(bind)\(indent)    (void)_;\n\(indent)}\n"
            }
            return arrDecl + (name.hasPrefix("_") ? bind + "\(indent)(void)\(name);\n" : bind)
        }
        return nil
    }

    static func inferAlTypeForC(_ val: Expr, ctx: EmitContext) -> AlType? {
        switch val {
            case .call(.ident(let name), _, _):
                if ctx.structNames.contains(name) { return .structType(name) }
                return ctx.fnReturnTypes[name]?.unwrappedSecret
            case .member(let base, let field):
                if let bt = inferAlTypeForC(base, ctx: ctx),
                    case .structType(let sn) = bt.unwrappedSecret,
                    let layout = ctx.structLayouts[sn],
                    let f = layout.fields.first(where: { $0.name == field })
                {
                    return f.type.unwrappedSecret
                }
                return nil
            case .cast(_, let ty):
                return resolveCTypeExpr(ty)
            case .boolLit:
                return .bool
            case .floatLit:
                return .f64
            case .ident(let name):
                return ctx.varTypes[name]?.unwrappedSecret
            default:
                return nil
        }
    }

    private static func inferUnannotatedBindingCType(_ val: Expr, ctx: EmitContext) -> String {
        if let inferred = inferAlTypeForC(val, ctx: ctx) {
            return cType(inferred)
        }
        return "int32_t"
    }

    private static func stackBufSpec(_ fn: String) -> (spanType: String, elemType: String)? {
        switch fn {
            case "alloc": return ("al_span_u8", "uint8_t")
            case "alloc_u32": return ("al_span_u32", "uint32_t")
            case "alloc_u64": return ("al_span_u64", "uint64_t")
            case "alloc_i64": return ("al_span_i64", "int64_t")
            case "alloc_f32": return ("al_span_f32", "float")
            case "alloc_f64": return ("al_span_f64", "double")
            default: return nil
        }
    }

    private static func spanArraySpec(for ty: TypeExpr?) -> (spanType: String, elemType: String)? {
        guard let ty else { return nil }
        switch ty {
            case .secret(let inner), .untrusted(let inner):
                return spanArraySpec(for: inner)
            case .named("Span", let args):
                return cSpanSpec(args.first)
            default:
                return nil
        }
    }

    private static func isConstArrayElem(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .boolLit, .charLit:
                return true
            case .unary(.neg, let inner):
                if case .intLit = inner { return true }
                return false
            default:
                return false
        }
    }

    private static func emitSpanArrayBind(
        name: String,
        elems: [Expr],
        spec: (spanType: String, elemType: String),
        isImmutable: Bool,
        indent: String,
        ctx: EmitContext
    ) -> String {
        let qual = isImmutable ? "const " : ""
        if elems.isEmpty {
            if name == "_" {
                return "\(indent){ \(qual)\(spec.spanType) _ = { .ptr = NULL, .count = 0u }; (void)_; }\n"
            }
            let bind = "\(indent)\(qual)\(spec.spanType) \(name) = { .ptr = NULL, .count = 0u };\n"
            return name.hasPrefix("_") ? bind + "\(indent)(void)\(name);\n" : bind
        }
        let items = elems.map { emitExpr($0, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes) }
            .joined(separator: ", ")
        let backing = "__al_arr_\(name)"
        let useStaticConst = isImmutable && elems.allSatisfy(isConstArrayElem)
        let arrDecl =
            useStaticConst
            ? "\(indent)static const \(spec.elemType) \(backing)[\(elems.count)] = { \(items) };\n"
            : "\(indent)\(spec.elemType) \(backing)[\(elems.count)] = { \(items) };\n"
        let ptrExpr = useStaticConst ? "(\(spec.elemType) *)\(backing)" : backing
        let bind =
            "\(indent)\(qual)\(spec.spanType) \(name) = { .ptr = \(ptrExpr), .count = \(elems.count)u };\n"
        if name == "_" {
            return "\(indent){\n    \(arrDecl)    \(bind)\(indent)    (void)_;\n\(indent)}\n"
        }
        return arrDecl + (name.hasPrefix("_") ? bind + "\(indent)(void)\(name);\n" : bind)
    }

    private static func emitBoundExpr(_ val: Expr, targetType: TypeExpr?, ctx: EmitContext) -> String {
        if case .stringLit(let raw) = val, case .named("Span", _) = targetType {
            let bytes = StringLiteral.bytes(raw)
            return "(al_span_u8){ .ptr = (uint8_t *)\(encodeCStringBytes(bytes)), .count = \(bytes.count)u }"
        }
        return emitExpr(val, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
    }

    static func emitExprStmt(_ expr: Expr, indent: String, ctx: EmitContext) -> String {
        if case .block(let inner) = expr {
            return "\(indent){\n" + emitBlock(inner, indent: indent + "    ", isReturn: false, ctx: ctx)
                + "\(indent)}\n"
        }
        if case .ifExpr(let cond, let thenB, let elseB) = expr {
            var out = "\(indent)if (\(emitCond(cond, ctx: ctx))) {\n"
            out += emitBlock(thenB, indent: indent + "    ", isReturn: false, ctx: ctx)
            out += "\(indent)}"
            if let elseB {
                out += " else {\n"
                out += emitBlock(elseB, indent: indent + "    ", isReturn: false, ctx: ctx)
                out += "\(indent)}"
            }
            return out + "\n"
        }
        if case .switchExpr(let subject, let arms) = expr {
            return emitSwitch(subject: subject, arms: arms, indent: indent, isReturn: false, ctx: ctx)
        }
        return "\(indent)\(emitExpr(expr, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes));\n"
    }

    private static func emitAssign(
        target: String,
        op: AssignOp,
        val: Expr,
        indent: String,
        ctx: EmitContext
    ) -> String {
        let v = emitExpr(val, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
        switch op {
            case .set: return "\(indent)\(target) = \(v);\n"
            case .add: return "\(indent)\(target) += \(v);\n"
            case .sub: return "\(indent)\(target) -= \(v);\n"
            case .mul: return "\(indent)\(target) *= \(v);\n"
            case .bitOr: return "\(indent)\(target) |= \(v);\n"
            case .bitAnd: return "\(indent)\(target) &= \(v);\n"
            case .bitXor: return "\(indent)\(target) ^= \(v);\n"
        }
    }

    private static func emitSwitchReturn(
        subject: Expr,
        arms: [SwitchArm],
        indent: String,
        ctx: EmitContext
    ) -> String {
        emitSwitch(subject: subject, arms: arms, indent: indent, isReturn: true, ctx: ctx)
    }

    private static func emitSwitch(
        subject: Expr,
        arms: [SwitchArm],
        indent: String,
        isReturn: Bool,
        ctx: EmitContext
    ) -> String {
        let sub = emitExpr(subject, isCT: ctx.isCT, structNames: ctx.structNames, varTypes: ctx.varTypes)
        var out = "\(indent)switch (\(sub)) {\n"
        for arm in arms {
            if arm.isDefault || arm.patterns.contains(where: { if case .wildcard = $0 { true } else { false } }) {
                out += "\(indent)    default:\n"
            } else {
                for pat in arm.patterns {
                    switch pat {
                        case .intLit(let v): out += "\(indent)    case \(v):\n"
                        case .bigIntLit(let v): out += "\(indent)    case \(Self.cBigLiteral(v)):\n"
                        case .charLit(let c): out += "\(indent)    case \(c)u:\n"
                        case .enumCase(let name, _): out += "\(indent)    case \(name):\n"
                        case .wildcard: out += "\(indent)    default:\n"
                    }
                }
            }
            out += "\(indent)    {\n"
            out += emitBlock(arm.body, indent: indent + "        ", isReturn: isReturn, ctx: ctx)
            if !isReturn {
                out += "\(indent)        break;\n"
            }
            out += "\(indent)    }\n"
        }
        return out + "\(indent)}\n"
    }
}

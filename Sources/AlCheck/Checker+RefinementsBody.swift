internal import AlParse

/// Statement & expression rewriting helpers for verified refinement subtypes
/// (`Checker+Refinements.swift` split for SwiftLint file-length compliance).
extension Checker {
    struct RefinedBindSpec {
        let isVar: Bool
        let name: String
        let ty: TypeExpr?
        let val: Expr
    }

    struct RefinedAssignSpec {
        let target: String
        let op: AssignOp
        let val: Expr
    }

    struct RefinedMemberAssignSpec {
        let target: String
        let field: String
        let op: AssignOp
        let val: Expr
    }

    struct RefinementScope {
        var varStructType: [String: String] = [:]
        var varRefinement: [String: String] = [:]
    }

    struct RefinementRewriteCtx {
        let fnName: String
        let tables: RefinementTables
    }

    static func wrapWithRefinementGuard(_ expr: Expr, aliasName: String) -> Expr {
        if evalConstInt(expr) != nil { return expr }
        return .call(
            callee: .ident("__al_refine_\(aliasName)"),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: expr)]
        )
    }

    static func rewriteBlockRefinements(
        _ block: BlockExpr,
        fnName: String,
        tables: RefinementTables,
        initialScope: RefinementScope = RefinementScope(),
        diagnostics: inout [CheckDiagnostic]
    ) -> BlockExpr {
        let rctx = RefinementRewriteCtx(fnName: fnName, tables: tables)
        return rewriteBlock(block, rctx: rctx, initialScope: initialScope, diagnostics: &diagnostics)
    }

    private static func rewriteBlock(
        _ block: BlockExpr,
        rctx: RefinementRewriteCtx,
        initialScope: RefinementScope,
        diagnostics: inout [CheckDiagnostic]
    ) -> BlockExpr {
        var scope = initialScope
        let stmts = block.statements.map { rewriteStmt($0, rctx: rctx, scope: &scope, diagnostics: &diagnostics) }
        let trail = block.trailingExpr.map { rewriteExpr($0, rctx: rctx, scope: scope, diagnostics: &diagnostics) }
        return BlockExpr(statements: stmts, trailingExpr: trail, isUnsafe: block.isUnsafe)
    }

    private static func rewriteStmt(
        _ stmt: Stmt,
        rctx: RefinementRewriteCtx,
        scope: inout RefinementScope,
        diagnostics: inout [CheckDiagnostic]
    ) -> Stmt {
        switch stmt {
            case .letBind(let n, let ty, let val):
                return rewriteRefinedBind(
                    RefinedBindSpec(isVar: false, name: n, ty: ty, val: val),
                    rctx: rctx,
                    scope: &scope,
                    diagnostics: &diagnostics
                )
            case .varBind(let n, let ty, let val):
                return rewriteRefinedBind(
                    RefinedBindSpec(isVar: true, name: n, ty: ty, val: val),
                    rctx: rctx,
                    scope: &scope,
                    diagnostics: &diagnostics
                )
            case .assign(let target, let op, let val):
                return rewriteRefinedVarAssign(
                    RefinedAssignSpec(target: target, op: op, val: val),
                    rctx: rctx,
                    scope: scope,
                    diagnostics: &diagnostics
                )
            case .memberAssign(let target, let field, let op, let val):
                return rewriteRefinedMemberAssign(
                    RefinedMemberAssignSpec(target: target, field: field, op: op, val: val),
                    rctx: rctx,
                    scope: scope,
                    diagnostics: &diagnostics
                )
            case .forRange(let l):
                let s = rewriteExpr(l.start, rctx: rctx, scope: scope, diagnostics: &diagnostics)
                let e = rewriteExpr(l.end, rctx: rctx, scope: scope, diagnostics: &diagnostics)
                let b = rewriteBlock(l.body, rctx: rctx, initialScope: scope, diagnostics: &diagnostics)
                return .forRange(
                    ForRangeStmt(
                        binding: l.binding,
                        start: s,
                        end: e,
                        inclusive: l.inclusive,
                        invariant: l.invariant,
                        limit: l.limit,
                        body: b
                    )
                )
            case .forCond(let l):
                let c = rewriteExpr(l.cond, rctx: rctx, scope: scope, diagnostics: &diagnostics)
                let b = rewriteBlock(l.body, rctx: rctx, initialScope: scope, diagnostics: &diagnostics)
                return .forCond(ForCondStmt(cond: c, invariant: l.invariant, limit: l.limit, body: b))
            case .forIn(let l):
                let c = rewriteExpr(l.collection, rctx: rctx, scope: scope, diagnostics: &diagnostics)
                let b = rewriteBlock(l.body, rctx: rctx, initialScope: scope, diagnostics: &diagnostics)
                return .forIn(
                    ForInStmt(binding: l.binding, collection: c, invariant: l.invariant, limit: l.limit, body: b)
                )
            case .deferStmt(let onErr, let errB, let b):
                return .deferStmt(
                    onError: onErr,
                    errorBinding: errB,
                    body: rewriteBlock(b, rctx: rctx, initialScope: scope, diagnostics: &diagnostics)
                )
            case .expr(let e):
                return .expr(rewriteExpr(e, rctx: rctx, scope: scope, diagnostics: &diagnostics))
            case .returnStmt(let e?):
                return .returnStmt(rewriteExpr(e, rctx: rctx, scope: scope, diagnostics: &diagnostics))
            default:
                return stmt
        }
    }

    private static func assignBinaryOp(_ op: AssignOp) -> BinaryOp {
        switch op {
            case .add: .add
            case .sub: .sub
            case .mul: .mul
            case .bitOr: .bitOr
            case .bitAnd: .bitAnd
            case .bitXor: .bitXor
            case .set: .add
        }
    }

    private static func rewriteRefinedVarAssign(
        _ spec: RefinedAssignSpec,
        rctx: RefinementRewriteCtx,
        scope: RefinementScope,
        diagnostics: inout [CheckDiagnostic]
    ) -> Stmt {
        var newVal = rewriteExpr(spec.val, rctx: rctx, scope: scope, diagnostics: &diagnostics)
        guard let aliasName = scope.varRefinement[spec.target] else {
            return .assign(target: spec.target, op: spec.op, value: newVal)
        }
        if spec.op == .set {
            checkAliasConstValue(
                aliasName: aliasName,
                val: spec.val,
                fnName: rctx.fnName,
                preds: rctx.tables.preds,
                diagnostics: &diagnostics
            )
            newVal = wrapWithRefinementGuard(newVal, aliasName: aliasName)
            return .assign(target: spec.target, op: .set, value: newVal)
        }
        let combined = Expr.binary(assignBinaryOp(spec.op), .ident(spec.target), newVal)
        return .assign(target: spec.target, op: .set, value: wrapWithRefinementGuard(combined, aliasName: aliasName))
    }

    private static func rewriteRefinedBind(
        _ bind: RefinedBindSpec,
        rctx: RefinementRewriteCtx,
        scope: inout RefinementScope,
        diagnostics: inout [CheckDiagnostic]
    ) -> Stmt {
        if let ty = bind.ty {
            checkConstRefinement(
                ty: ty,
                val: bind.val,
                fnName: rctx.fnName,
                preds: rctx.tables.preds,
                diagnostics: &diagnostics
            )
            if case .named(let tn, _) = ty { scope.varStructType[bind.name] = tn }
        } else if case .call(.ident(let tn), _, _) = bind.val {
            scope.varStructType[bind.name] = tn
        }
        var newVal = rewriteExpr(bind.val, rctx: rctx, scope: scope, diagnostics: &diagnostics)
        if let ty = bind.ty, let aName = aliasNameOf(ty), rctx.tables.preds[aName] != nil {
            scope.varRefinement[bind.name] = aName
            newVal = wrapWithRefinementGuard(newVal, aliasName: aName)
        }
        let subTy = bind.ty.map { substAliasType($0, aliases: rctx.tables.aliases) }
        return bind.isVar
            ? .varBind(name: bind.name, type: subTy, value: newVal)
            : .letBind(name: bind.name, type: subTy, value: newVal)
    }

    private static func resolveFieldRefinementAlias(
        rootStruct: String,
        fieldPath: String,
        tables: RefinementTables
    ) -> String? {
        let parts = fieldPath.split(separator: ".").map(String.init)
        guard !parts.isEmpty else { return nil }
        var curStruct = rootStruct
        for seg in parts.dropLast() {
            guard let next = tables.structFieldTypes[curStruct]?[seg] else { return nil }
            curStruct = next
        }
        guard let last = parts.last else { return nil }
        return tables.structFieldRefs[curStruct]?.first(where: { $0.field == last })?.aliasName
    }

    private static func rewriteRefinedMemberAssign(
        _ spec: RefinedMemberAssignSpec,
        rctx: RefinementRewriteCtx,
        scope: RefinementScope,
        diagnostics: inout [CheckDiagnostic]
    ) -> Stmt {
        var newVal = rewriteExpr(spec.val, rctx: rctx, scope: scope, diagnostics: &diagnostics)
        guard let rootStruct = scope.varStructType[spec.target],
            let aliasName = resolveFieldRefinementAlias(
                rootStruct: rootStruct,
                fieldPath: spec.field,
                tables: rctx.tables
            )
        else {
            return .memberAssign(target: spec.target, field: spec.field, op: spec.op, value: newVal)
        }
        if spec.op == .set {
            checkAliasConstValue(
                aliasName: aliasName,
                val: spec.val,
                fnName: rctx.fnName,
                preds: rctx.tables.preds,
                diagnostics: &diagnostics
            )
            newVal = wrapWithRefinementGuard(newVal, aliasName: aliasName)
            return .memberAssign(target: spec.target, field: spec.field, op: .set, value: newVal)
        }
        var lhsExpr: Expr = .ident(spec.target)
        for seg in spec.field.split(separator: ".").map(String.init) {
            lhsExpr = .member(base: lhsExpr, name: seg)
        }
        let guarded = wrapWithRefinementGuard(.binary(assignBinaryOp(spec.op), lhsExpr, newVal), aliasName: aliasName)
        return .memberAssign(target: spec.target, field: spec.field, op: .set, value: guarded)
    }

    private static func rewriteStructCallArgs(
        sName: String,
        args: [CallArg],
        rctx: RefinementRewriteCtx,
        scope: RefinementScope,
        diagnostics: inout [CheckDiagnostic]
    ) -> [CallArg] {
        let fRefs = rctx.tables.structFieldRefs[sName]
        return args.enumerated()
            .map { idx, arg -> CallArg in
                var val = rewriteExpr(arg.value, rctx: rctx, scope: scope, diagnostics: &diagnostics)
                if let fRefs {
                    let matched: String? =
                        if let lbl = arg.label {
                            fRefs.first(where: { $0.field == lbl })?.aliasName
                        } else if idx < fRefs.count {
                            fRefs[idx].aliasName
                        } else { nil }
                    if let aName = matched {
                        checkAliasConstValue(
                            aliasName: aName,
                            val: arg.value,
                            fnName: rctx.fnName,
                            preds: rctx.tables.preds,
                            diagnostics: &diagnostics
                        )
                        val = wrapWithRefinementGuard(val, aliasName: aName)
                    }
                }
                return CallArg(label: arg.label, mode: arg.mode, value: val, isSpread: arg.isSpread)
            }
    }

    private static func rewriteExpr(
        _ expr: Expr,
        rctx: RefinementRewriteCtx,
        scope: RefinementScope,
        diagnostics: inout [CheckDiagnostic]
    ) -> Expr {
        switch expr {
            case .call(.ident(let rawName), let gArgs, let args):
                let sName: String
                if case .named(let targetName, _) = rctx.tables.aliases[rawName] {
                    sName = targetName
                } else {
                    sName = rawName
                }
                let newArgs = rewriteStructCallArgs(
                    sName: sName,
                    args: args,
                    rctx: rctx,
                    scope: scope,
                    diagnostics: &diagnostics
                )
                return .call(callee: .ident(sName), genericArgs: gArgs, args: newArgs)
            case .call(.member(.ident(let rawBase), let methodName), let gArgs, let args):
                let baseName: String
                if case .named(let targetName, _) = rctx.tables.aliases[rawBase] {
                    baseName = targetName
                } else {
                    baseName = rawBase
                }
                let newArgs = args.map {
                    CallArg(
                        label: $0.label,
                        mode: $0.mode,
                        value: rewriteExpr($0.value, rctx: rctx, scope: scope, diagnostics: &diagnostics),
                        isSpread: $0.isSpread
                    )
                }
                return .call(
                    callee: .member(base: .ident(baseName), name: methodName),
                    genericArgs: gArgs,
                    args: newArgs
                )
            case .binary(let op, let lhs, let rhs):
                return .binary(
                    op,
                    rewriteExpr(lhs, rctx: rctx, scope: scope, diagnostics: &diagnostics),
                    rewriteExpr(rhs, rctx: rctx, scope: scope, diagnostics: &diagnostics)
                )
            case .unary(let op, let sub):
                return .unary(op, rewriteExpr(sub, rctx: rctx, scope: scope, diagnostics: &diagnostics))
            case .member(let base, let memberName):
                if case .ident(let rawBase) = base, case .named(let targetName, _) = rctx.tables.aliases[rawBase] {
                    return .member(base: .ident(targetName), name: memberName)
                }
                return .member(
                    base: rewriteExpr(base, rctx: rctx, scope: scope, diagnostics: &diagnostics),
                    name: memberName
                )
            case .call(let callee, let gArgs, let args):
                let newCallee = rewriteExpr(callee, rctx: rctx, scope: scope, diagnostics: &diagnostics)
                let newArgs = args.map {
                    CallArg(
                        label: $0.label,
                        mode: $0.mode,
                        value: rewriteExpr($0.value, rctx: rctx, scope: scope, diagnostics: &diagnostics),
                        isSpread: $0.isSpread
                    )
                }
                return .call(callee: newCallee, genericArgs: gArgs, args: newArgs)
            case .cast(let inner, let ty):
                return .cast(
                    rewriteExpr(inner, rctx: rctx, scope: scope, diagnostics: &diagnostics),
                    substAliasType(ty, aliases: rctx.tables.aliases)
                )
            case .ifExpr(let c, let t, let e):
                return .ifExpr(
                    cond: rewriteExpr(c, rctx: rctx, scope: scope, diagnostics: &diagnostics),
                    thenBranch: rewriteBlock(t, rctx: rctx, initialScope: scope, diagnostics: &diagnostics),
                    elseBranch: e.map { rewriteBlock($0, rctx: rctx, initialScope: scope, diagnostics: &diagnostics) }
                )
            case .block(let b):
                return .block(rewriteBlock(b, rctx: rctx, initialScope: scope, diagnostics: &diagnostics))
            default:
                return expr
        }
    }
}

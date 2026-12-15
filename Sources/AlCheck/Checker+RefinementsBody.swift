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

    struct RefinedMemberAssignSpec {
        let target: String
        let field: String
        let op: AssignOp
        let val: Expr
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
        diagnostics: inout [CheckDiagnostic]
    ) -> BlockExpr {
        var varStructType: [String: String] = [:]
        let stmts = block.statements.map { stmt -> Stmt in
            switch stmt {
                case .letBind(let n, let ty, let val):
                    return rewriteRefinedBind(
                        RefinedBindSpec(isVar: false, name: n, ty: ty, val: val),
                        fnName: fnName,
                        tables: tables,
                        varStructType: &varStructType,
                        diagnostics: &diagnostics
                    )
                case .varBind(let n, let ty, let val):
                    return rewriteRefinedBind(
                        RefinedBindSpec(isVar: true, name: n, ty: ty, val: val),
                        fnName: fnName,
                        tables: tables,
                        varStructType: &varStructType,
                        diagnostics: &diagnostics
                    )
                case .memberAssign(let target, let field, let op, let val):
                    return rewriteRefinedMemberAssign(
                        RefinedMemberAssignSpec(target: target, field: field, op: op, val: val),
                        fnName: fnName,
                        tables: tables,
                        varStructType: varStructType,
                        diagnostics: &diagnostics
                    )
                case .expr(let e):
                    return .expr(rewriteExprRefinements(e, fnName: fnName, tables: tables, diagnostics: &diagnostics))
                case .returnStmt(let e?):
                    return .returnStmt(
                        rewriteExprRefinements(e, fnName: fnName, tables: tables, diagnostics: &diagnostics)
                    )
                default:
                    return stmt
            }
        }
        let trail = block.trailingExpr.map {
            rewriteExprRefinements($0, fnName: fnName, tables: tables, diagnostics: &diagnostics)
        }
        return BlockExpr(statements: stmts, trailingExpr: trail, isUnsafe: block.isUnsafe)
    }

    private static func rewriteRefinedBind(
        _ bind: RefinedBindSpec,
        fnName: String,
        tables: RefinementTables,
        varStructType: inout [String: String],
        diagnostics: inout [CheckDiagnostic]
    ) -> Stmt {
        if let ty = bind.ty {
            checkConstRefinement(ty: ty, val: bind.val, fnName: fnName, preds: tables.preds, diagnostics: &diagnostics)
            if case .named(let tn, _) = ty { varStructType[bind.name] = tn }
        } else if case .call(.ident(let tn), _, _) = bind.val {
            varStructType[bind.name] = tn
        }
        var newVal = rewriteExprRefinements(bind.val, fnName: fnName, tables: tables, diagnostics: &diagnostics)
        if let ty = bind.ty, let aName = aliasNameOf(ty), tables.preds[aName] != nil {
            newVal = wrapWithRefinementGuard(newVal, aliasName: aName)
        }
        let subTy = bind.ty.map { substAliasType($0, aliases: tables.aliases) }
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
        fnName: String,
        tables: RefinementTables,
        varStructType: [String: String],
        diagnostics: inout [CheckDiagnostic]
    ) -> Stmt {
        var newVal = rewriteExprRefinements(spec.val, fnName: fnName, tables: tables, diagnostics: &diagnostics)
        guard let rootStruct = varStructType[spec.target],
            let aliasName = resolveFieldRefinementAlias(rootStruct: rootStruct, fieldPath: spec.field, tables: tables)
        else {
            return .memberAssign(target: spec.target, field: spec.field, op: spec.op, value: newVal)
        }
        if spec.op == .set {
            checkAliasConstValue(
                aliasName: aliasName,
                val: spec.val,
                fnName: fnName,
                preds: tables.preds,
                diagnostics: &diagnostics
            )
            newVal = wrapWithRefinementGuard(newVal, aliasName: aliasName)
            return .memberAssign(target: spec.target, field: spec.field, op: .set, value: newVal)
        }
        let binOp: BinaryOp =
            switch spec.op {
                case .add: .add
                case .sub: .sub
                case .mul: .mul
                case .bitOr: .bitOr
                case .bitAnd: .bitAnd
                case .bitXor: .bitXor
                case .set: .add
            }
        var lhsExpr: Expr = .ident(spec.target)
        for seg in spec.field.split(separator: ".").map(String.init) {
            lhsExpr = .member(base: lhsExpr, name: seg)
        }
        let guarded = wrapWithRefinementGuard(.binary(binOp, lhsExpr, newVal), aliasName: aliasName)
        return .memberAssign(target: spec.target, field: spec.field, op: .set, value: guarded)
    }

    static func rewriteExprRefinements(
        _ expr: Expr,
        fnName: String,
        tables: RefinementTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> Expr {
        switch expr {
            case .call(.ident(let sName), let gArgs, let args):
                let fRefs = tables.structFieldRefs[sName]
                let newArgs = args.enumerated()
                    .map { idx, arg -> CallArg in
                        var val = rewriteExprRefinements(
                            arg.value,
                            fnName: fnName,
                            tables: tables,
                            diagnostics: &diagnostics
                        )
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
                                    fnName: fnName,
                                    preds: tables.preds,
                                    diagnostics: &diagnostics
                                )
                                val = wrapWithRefinementGuard(val, aliasName: aName)
                            }
                        }
                        return CallArg(label: arg.label, mode: arg.mode, value: val, isSpread: arg.isSpread)
                    }
                return .call(callee: .ident(sName), genericArgs: gArgs, args: newArgs)
            case .cast(let inner, let ty):
                return .cast(
                    rewriteExprRefinements(inner, fnName: fnName, tables: tables, diagnostics: &diagnostics),
                    substAliasType(ty, aliases: tables.aliases)
                )
            case .ifExpr(let c, let t, let e):
                return .ifExpr(
                    cond: rewriteExprRefinements(c, fnName: fnName, tables: tables, diagnostics: &diagnostics),
                    thenBranch: rewriteBlockRefinements(t, fnName: fnName, tables: tables, diagnostics: &diagnostics),
                    elseBranch: e.map {
                        rewriteBlockRefinements($0, fnName: fnName, tables: tables, diagnostics: &diagnostics)
                    }
                )
            case .block(let b):
                return .block(rewriteBlockRefinements(b, fnName: fnName, tables: tables, diagnostics: &diagnostics))
            default:
                return expr
        }
    }
}

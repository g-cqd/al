internal import AlParse

extension Checker {
    static func makeNilCheck(optExpr: Expr, isEqual: Bool) -> Expr {
        .switchExpr(
            subject: optExpr,
            arms: [
                SwitchArm(
                    patterns: [.enumCase(name: "none", bindings: [])],
                    guardExpr: nil,
                    isDefault: false,
                    body: BlockExpr(statements: [], trailingExpr: .boolLit(isEqual))
                ),
                SwitchArm(
                    patterns: [.wildcard],
                    guardExpr: nil,
                    isDefault: false,
                    body: BlockExpr(statements: [], trailingExpr: .boolLit(!isEqual))
                )
            ]
        )
    }

    static func rewriteOptCall(
        callee: Expr,
        gArgs: [TypeExpr],
        args: [CallArg],
        scope: OptionalBodyScope,
        tables: inout OptionalRewriteTables
    ) -> Expr {
        let paramOpts = resolveCallParamOpts(callee: callee, gArgs: gArgs, scope: scope, tables: tables)
        let structFields: [(name: String, optName: String?)]? =
            if case .ident(let sName) = callee { tables.structFieldOpts[sName] } else { nil }
        let newArgs = args.enumerated()
            .map { idx, arg -> CallArg in
                let expOpt: String? =
                    if let fields = structFields {
                        if let lbl = arg.label {
                            fields.first(where: { $0.name == lbl })?.optName
                        } else if idx < fields.count {
                            fields[idx].optName
                        } else {
                            nil
                        }
                    } else if let pOpts = paramOpts, idx < pOpts.count {
                        pOpts[idx]
                    } else { nil }
                return CallArg(
                    label: arg.label,
                    mode: arg.mode,
                    value: rewriteOptExpr(arg.value, expectedOpt: expOpt, scope: scope, tables: &tables)
                )
            }
        return .call(callee: callee, genericArgs: gArgs, args: newArgs)
    }

    static func resolveCallParamOpts(
        callee: Expr,
        gArgs: [TypeExpr],
        scope: OptionalBodyScope,
        tables: OptionalRewriteTables
    ) -> [String?]? {
        switch callee {
            case .ident(let name):
                if !gArgs.isEmpty, let spec = specializedStructName(name, args: gArgs),
                    let p = tables.fnParamOpts[spec]
                {
                    return p
                }
                if let enc = scope.enclosing, let p = tables.fnParamOpts["\(enc).\(name)"] { return p }
                return tables.fnParamOpts[name]
            case .member(.ident(let base), let method):
                if let owner = scope.varTypeName[base], let p = tables.fnParamOpts["\(owner).\(method)"] {
                    return Array(p.dropFirst())
                }
                return tables.fnParamOpts["\(base).\(method)"]
            default:
                return nil
        }
    }

    static func inferOptEnumName(
        _ expr: Expr,
        scope: OptionalBodyScope,
        tables: OptionalRewriteTables
    ) -> String? {
        switch expr {
            case .ident(let n):
                return scope.varOpt[n]
            case .member(.ident(let eName), "none") where tables.optEnumsByName[eName] != nil:
                return eName
            case .call(.member(.ident(let eName), "some"), _, _) where tables.optEnumsByName[eName] != nil:
                return eName
            case .member(let base, let field):
                if case .ident(let bName) = base, let owner = scope.varTypeName[bName] {
                    return tables.structFieldOpts[owner]?.first(where: { $0.name == field })?.optName
                }
                return nil
            case .call(let callee, let gArgs, _):
                switch callee {
                    case .ident(let n):
                        if !gArgs.isEmpty, let spec = specializedStructName(n, args: gArgs),
                            let r = tables.fnRetOpt[spec]
                        {
                            return r
                        }
                        if let enc = scope.enclosing, let r = tables.fnRetOpt["\(enc).\(n)"] { return r }
                        return tables.fnRetOpt[n]
                    case .member(.ident(let base), let method):
                        if let owner = scope.varTypeName[base], let r = tables.fnRetOpt["\(owner).\(method)"] {
                            return r
                        }
                        return tables.fnRetOpt["\(base).\(method)"]
                    case .member(.genericType(let tn, let ga), let method):
                        if let spec = specializedStructName(tn, args: ga) {
                            return tables.fnRetOpt["\(spec).\(method)"]
                        }
                        return nil
                    default:
                        return nil
                }
            case .ifExpr(_, let t, let e):
                return t.trailingExpr.flatMap { inferOptEnumName($0, scope: scope, tables: tables) }
                    ?? e?.trailingExpr.flatMap { inferOptEnumName($0, scope: scope, tables: tables) }
            case .switchExpr(_, let arms):
                for arm in arms {
                    if let t = arm.body.trailingExpr, let r = inferOptEnumName(t, scope: scope, tables: tables) {
                        return r
                    }
                }
                return nil
            case .block(let b):
                return b.trailingExpr.flatMap { inferOptEnumName($0, scope: scope, tables: tables) }
            default:
                return nil
        }
    }
}

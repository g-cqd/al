public import AlCheck
public import AlParse

extension Verifier {
    /// Proves bit-for-bit equivalence between `lhs` and `rhs` across all $2^N$ bitvector inputs.
    public static func verifyEquivalence(
        _ lhs: FunctionDecl,
        _ rhs: FunctionDecl,
        sig: FunctionSignature
    ) -> VerificationStatus {
        guard sig.returnType.portableBitWidth != nil || sig.returnType.unwrappedSecret == .bool else {
            return .solverError("unsupported return type for bitvector equivalence")
        }
        var ctx = SMTContext()
        var env: [String: SMTBinding] = [:]
        for (param, ty) in zip(lhs.params, sig.params) {
            ctx.decls.append("(declare-const \(param.name) \(smtSort(for: ty)))")
            env[param.name] = SMTBinding(smt: param.name, type: ty)
        }
        if let reqs = lhs.spec?.requires {
            for req in reqs {
                ctx.assumptions.append("(assert \(lowerExpr(req, env: env, ctx: &ctx)))")
            }
        }
        var lhsEnv = env
        let lhsVal = lowerFunctionBody(lhs.body, env: &lhsEnv, ctx: &ctx, returnType: sig.returnType)
        var rhsEnv = env
        let rhsVal = lowerFunctionBody(rhs.body, env: &rhsEnv, ctx: &ctx, returnType: sig.returnType)

        let script = buildScript(ctx: ctx, negatedFormula: "(not (= \(lhsVal) \(rhsVal)))")
        return runSMT(script: script, obligationName: "equiv(\(lhs.name), \(rhs.name))").status
    }

    static func scalarStructLayout(for ty: AlType, layouts: [String: StructLayout]) -> StructLayout? {
        let name: String
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n): name = n
            default: return nil
        }
        guard let layout = layouts[name], !layout.fields.isEmpty else { return nil }
        let allScalar = layout.fields.allSatisfy {
            $0.type.portableBitWidth != nil || $0.type.unwrappedSecret == .bool
        }
        return allScalar ? layout : nil
    }

    static func isUnitEnum(_ ty: AlType, enumLayouts: [String: EnumLayout]) -> Bool {
        guard case .enumType(let name) = ty.unwrappedSecret,
            let layout = enumLayouts[name], !layout.cases.isEmpty
        else { return false }
        return layout.cases.allSatisfy { $0.payloadType == nil }
    }

    static func isVerifiableParam(
        _ ty: AlType,
        layouts: [String: StructLayout],
        enumLayouts: [String: EnumLayout]
    ) -> Bool {
        if ty.portableBitWidth != nil || ty.unwrappedSecret == .bool { return true }
        if isUnitEnum(ty, enumLayouts: enumLayouts) { return true }
        if case .structType(let name) = ty.unwrappedSecret, capabilityTypes.contains(name) { return true }
        if case .span(let elem) = ty.unwrappedSecret {
            return elem.portableBitWidth != nil || elem.unwrappedSecret == .bool
        }
        return scalarStructLayout(for: ty, layouts: layouts) != nil
    }

    static func orderByCallDependencies(
        _ items: [(qualified: String, enclosing: String?, fn: FunctionDecl)]
    ) -> [(qualified: String, enclosing: String?, fn: FunctionDecl)] {
        let known = Set(items.map(\.qualified))
        var byBareMethod: [String: [String]] = [:]
        for item in items where item.enclosing != nil {
            byBareMethod[item.fn.name, default: []].append(item.qualified)
        }
        var visited: Set<String> = []
        var active: Set<String> = []
        var ordered: [(qualified: String, enclosing: String?, fn: FunctionDecl)] = []
        let byName = Dictionary(items.map { ($0.qualified, $0) }, uniquingKeysWith: { a, _ in a })

        func visit(_ name: String) {
            if visited.contains(name) || active.contains(name) { return }
            guard let item = byName[name] else { return }
            active.insert(name)
            for callee in collectDirectCallees(in: item.fn.body, enclosing: item.enclosing) {
                if known.contains(callee) { visit(callee) }
                if let matches = byBareMethod[callee] {
                    for qual in matches { visit(qual) }
                }
            }
            active.remove(name)
            visited.insert(name)
            ordered.append(item)
        }

        for item in items { visit(item.qualified) }
        return ordered
    }

    static func lowerForInBoundsCheck(
        _ loop: ForInStmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let idxName = "__al_vfi_\(ctx.fresh("i"))"
        let bind = Stmt.letBind(
            name: loop.binding,
            type: nil,
            value: .index(base: loop.collection, index: .ident(idxName))
        )
        let rangeLoop = ForRangeStmt(
            binding: idxName,
            start: .intLit(0),
            end: .member(base: loop.collection, name: "count"),
            inclusive: false,
            invariant: loop.invariant,
            limit: loop.limit,
            body: BlockExpr(statements: [bind] + loop.body.statements, trailingExpr: loop.body.trailingExpr)
        )
        emitForRangeBoundsCheck(rangeLoop, env: &env, ctx: &ctx)
    }

    static func collectDirectCallees(in block: BlockExpr, enclosing: String?) -> [String] {
        var out: [String] = []
        scanBlockCallees(block, enclosing: enclosing, into: &out)
        return out
    }

    private static func scanBlockCallees(_ block: BlockExpr, enclosing: String?, into out: inout [String]) {
        for stmt in block.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .ghostBind(_, _, let v),
                    .asyncLetBind(_, _, let v), .assign(_, _, let v), .memberAssign(_, _, _, let v),
                    .expr(let v), .throwStmt(let v):
                    scanExprCallees(v, enclosing: enclosing, into: &out)
                case .indexAssign(_, let i, let v):
                    scanExprCallees(i, enclosing: enclosing, into: &out)
                    scanExprCallees(v, enclosing: enclosing, into: &out)
                case .returnStmt(let v):
                    if let v { scanExprCallees(v, enclosing: enclosing, into: &out) }
                case .forRange(let l):
                    scanExprCallees(l.start, enclosing: enclosing, into: &out)
                    scanExprCallees(l.end, enclosing: enclosing, into: &out)
                    scanBlockCallees(l.body, enclosing: enclosing, into: &out)
                case .forCond(let l):
                    scanExprCallees(l.cond, enclosing: enclosing, into: &out)
                    scanBlockCallees(l.body, enclosing: enclosing, into: &out)
                case .forIn(let l):
                    scanExprCallees(l.collection, enclosing: enclosing, into: &out)
                    scanBlockCallees(l.body, enclosing: enclosing, into: &out)
                case .deferStmt(_, _, let d):
                    scanBlockCallees(d, enclosing: enclosing, into: &out)
                case .breakStmt, .continueStmt:
                    break
            }
        }
        if let trailing = block.trailingExpr {
            scanExprCallees(trailing, enclosing: enclosing, into: &out)
        }
    }

    private static func scanExprCallees(_ expr: Expr, enclosing: String?, into out: inout [String]) {
        switch expr {
            case .call(let callee, _, let args):
                if case .ident(let n) = callee {
                    out.append(n)
                    if let enc = enclosing { out.append("\(enc).\(n)") }
                } else if case .member(.ident(let base), let m) = callee {
                    out.append("\(base).\(m)")
                    out.append(m)
                    if base == "self", let enc = enclosing { out.append("\(enc).\(m)") }
                } else if case .member(.genericType(let base, _), let m) = callee {
                    out.append("\(base).\(m)")
                    out.append(m)
                } else if case .member(_, let m) = callee {
                    out.append(m)
                }
                scanExprCallees(callee, enclosing: enclosing, into: &out)
                for a in args { scanExprCallees(a.value, enclosing: enclosing, into: &out) }
            case .binary(_, let l, let r):
                scanExprCallees(l, enclosing: enclosing, into: &out)
                scanExprCallees(r, enclosing: enclosing, into: &out)
            case .unary(_, let e), .cast(let e, _), .tryExpr(let e), .awaitExpr(let e),
                .mutExpr(let e), .moveExpr(let e), .spread(let e), .member(let e, _):
                scanExprCallees(e, enclosing: enclosing, into: &out)
            case .ifExpr(let c, let t, let e):
                scanExprCallees(c, enclosing: enclosing, into: &out)
                scanBlockCallees(t, enclosing: enclosing, into: &out)
                if let e { scanBlockCallees(e, enclosing: enclosing, into: &out) }
            case .block(let b): scanBlockCallees(b, enclosing: enclosing, into: &out)
            case .index(let b, let i):
                scanExprCallees(b, enclosing: enclosing, into: &out)
                scanExprCallees(i, enclosing: enclosing, into: &out)
            case .slice(let b, let s, let e, _):
                scanExprCallees(b, enclosing: enclosing, into: &out)
                if let s { scanExprCallees(s, enclosing: enclosing, into: &out) }
                if let e { scanExprCallees(e, enclosing: enclosing, into: &out) }
            case .arrayLit(let xs):
                for x in xs { scanExprCallees(x, enclosing: enclosing, into: &out) }
            case .dictLit(let pairs):
                for p in pairs {
                    scanExprCallees(p.key, enclosing: enclosing, into: &out)
                    scanExprCallees(p.value, enclosing: enclosing, into: &out)
                }
            case .tupleLit(let elems):
                for el in elems { scanExprCallees(el.value, enclosing: enclosing, into: &out) }
            case .switchExpr(let s, let arms):
                scanExprCallees(s, enclosing: enclosing, into: &out)
                for arm in arms {
                    if let g = arm.guardExpr { scanExprCallees(g, enclosing: enclosing, into: &out) }
                    scanBlockCallees(arm.body, enclosing: enclosing, into: &out)
                }
            case .closure(_, let b): scanBlockCallees(b, enclosing: enclosing, into: &out)
            case .doCatch(let t, _, let c):
                scanBlockCallees(t, enclosing: enclosing, into: &out)
                scanBlockCallees(c, enclosing: enclosing, into: &out)
            default: break
        }
    }
}

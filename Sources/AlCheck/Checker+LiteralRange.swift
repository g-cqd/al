internal import AlParse

extension Checker {
    /// The exact value of an integer constant expression after literal folding: a literal, or a negated literal.
    static func constantIntegerValue(_ expr: Expr) -> LiteralInt? {
        switch expr {
            case .intLit(let v): LiteralInt(v)
            case .bigIntLit(let v): v
            case .unary(.neg, let inner): constantIntegerValue(inner)?.negated()
            default: nil
        }
    }

    /// Rejects an integer constant that its use site's integer type cannot represent (`let x: u8 = 256`,
    /// `let y: u32 = -1`, `f(1 << 64)` for a `u64` parameter). A constant is never truncated silently: as in Go and
    /// Rust, it must fit the type it meets; write `as` on a typed value, or the wrapping operators, to truncate.
    static func checkLiteralFits(
        _ expr: Expr,
        as type: AlType,
        what: String,
        asBitPattern: Bool = false,
        ctx: inout FunctionContext
    ) {
        // A constant in a branch takes the type of the whole `if`/`switch`/block (`c ? 300 : x` with `x: u8`).
        switch expr {
            case .ifExpr(_, let thenB, let elseB):
                for e in [thenB.trailingExpr, elseB?.trailingExpr].compactMap(\.self) {
                    checkLiteralFits(e, as: type, what: what, asBitPattern: asBitPattern, ctx: &ctx)
                }
                return
            case .switchExpr(_, let arms):
                for e in arms.compactMap(\.body.trailingExpr) {
                    checkLiteralFits(e, as: type, what: what, asBitPattern: asBitPattern, ctx: &ctx)
                }
                return
            case .block(let b):
                if let e = b.trailingExpr {
                    checkLiteralFits(e, as: type, what: what, asBitPattern: asBitPattern, ctx: &ctx)
                }
                return
            case .unary(let op, let inner)
            where (op == .neg || op == .bitNot) && constantIntegerValue(expr) == nil && !hasDefiniteType(inner):
                checkLiteralFits(inner, as: type, what: what, asBitPattern: false, ctx: &ctx)
                return
            case .binary(let op, let lhs, let rhs) where !hasDefiniteType(expr):
                switch op {
                    case .shl, .shr:
                        checkLiteralFits(lhs, as: type, what: what, asBitPattern: false, ctx: &ctx)
                        return
                    case .bitAnd, .bitOr, .bitXor:
                        checkLiteralFits(lhs, as: type, what: what, asBitPattern: true, ctx: &ctx)
                        checkLiteralFits(rhs, as: type, what: what, asBitPattern: true, ctx: &ctx)
                        return
                    case .add, .sub, .mul, .div, .mod, .addWrap, .subWrap, .mulWrap, .addSat, .subSat, .mulSat:
                        checkLiteralFits(lhs, as: type, what: what, asBitPattern: false, ctx: &ctx)
                        checkLiteralFits(rhs, as: type, what: what, asBitPattern: false, ctx: &ctx)
                        return
                    default:
                        break
                }
            default:
                break
        }
        guard let value = constantIntegerValue(expr), let width = type.unwrappedSecret.portableBitWidth,
            type.unwrappedSecret.isInt
        else { return }
        let signed = type.unwrappedSecret.isSignedInt
        guard !value.fits(width: width, signed: signed) else { return }
        // A bitwise operand is a bit pattern: `x & ~127` (`~127` is -128) masks a `usize` like `x & 0xFF..80`.
        if asBitPattern, value.fits(width: width, signed: !signed) { return }
        ctx.error(
            "integer constant \(value) does not fit \(what) of type '\(type.unwrappedSecret)' "
                + "(\(signed ? "i" : "u")\(width) range is \(rangeDescription(width: width, signed: signed)))"
        )
    }

    private static func rangeDescription(width: Int, signed: Bool) -> String {
        let one = LiteralInt(Int64(1))
        if signed {
            let maxV = one.shiftedLeft(width - 1)?.subtracting(one)
            let minV = one.shiftedLeft(width - 1)?.negated()
            return "\(minV.map(\.description) ?? "?") ... \(maxV.map(\.description) ?? "?")"
        }
        let maxV = one.shiftedLeft(width)?.subtracting(one)
        return "0 ... \(maxV.map(\.description) ?? "?")"
    }
}

extension Checker {
    /// A constant operand takes the integer type of the other operand (`x + 300` with `x: u8` is a `u8` addition),
    /// so it must fit that type. Shift amounts are exempt: they are bounded by the shift checks, not the value type.
    /// Only an operand whose type is definite is a reference: the checker gives bare literals, ternaries and
    /// switches a default `i32`, which says nothing about the width the code generator will use.
    static func checkConstantOperands(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        lhsType: AlType,
        rhsType: AlType,
        ctx: inout FunctionContext
    ) {
        let spellings: [BinaryOp: String] = [
            .add: "+", .addWrap: "+%", .addSat: "+|", .sub: "-", .subWrap: "-%", .subSat: "-|", .mul: "*",
            .mulWrap: "*%", .mulSat: "*|", .div: "/", .mod: "%", .bitAnd: "&", .bitOr: "|", .bitXor: "^",
            .eq: "==", .ne: "!=", .lt: "<", .le: "<=", .gt: ">", .ge: ">="
        ]
        guard let spelling = spellings[op] else { return }
        let bitwise = op == .bitAnd || op == .bitOr || op == .bitXor
        if hasDefiniteType(lhs), lhsType.isInt {
            checkLiteralFits(
                rhs,
                as: lhsType,
                what: "the right operand of '\(spelling)'",
                asBitPattern: bitwise,
                ctx: &ctx
            )
        }
        if hasDefiniteType(rhs), rhsType.isInt {
            checkLiteralFits(
                lhs,
                as: rhsType,
                what: "the left operand of '\(spelling)'",
                asBitPattern: bitwise,
                ctx: &ctx
            )
        }
        // Two untyped sides in a comparison (e.g. `(c ? 1 << 100 : 0) == 0`) are evaluated at `i64`.
        let isCmp = op == .eq || op == .ne || op == .lt || op == .le || op == .gt || op == .ge
        if isCmp, !hasDefiniteType(lhs), !hasDefiniteType(rhs) {
            checkLiteralFits(lhs, as: .i64, what: "the left operand of '\(spelling)'", ctx: &ctx)
            checkLiteralFits(rhs, as: .i64, what: "the right operand of '\(spelling)'", ctx: &ctx)
        }
    }

    /// Whether the checker's type for `expr` is its real width: a name, member, call, index or cast, or arithmetic
    /// over one of those (literals adopt the other operand's type).
    static func hasDefiniteType(_ expr: Expr) -> Bool {
        switch expr {
            case .ident, .member, .call, .index, .cast: true
            case .ifExpr(_, let thenB, let elseB):
                [thenB.trailingExpr, elseB?.trailingExpr].contains { $0.map(hasDefiniteType) ?? false }
            case .switchExpr(_, let arms): arms.contains { $0.body.trailingExpr.map(hasDefiniteType) ?? false }
            case .block(let b): b.trailingExpr.map(hasDefiniteType) ?? false
            case .unary(.neg, let inner), .unary(.bitNot, let inner): hasDefiniteType(inner)
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .shl, .shr: hasDefiniteType(lhs)
                    case .add, .addWrap, .addSat, .sub, .subWrap, .subSat, .mul, .mulWrap, .mulSat, .div, .mod,
                        .bitAnd, .bitOr, .bitXor:
                        hasDefiniteType(lhs) || hasDefiniteType(rhs)
                    default: false
                }
            default: false
        }
    }
}

extension Checker {
    /// `checkLiteralFits` for an optional value (a block's trailing expression).
    static func checkLiteralFits(_ expr: Expr?, as type: AlType, what: String, ctx: inout FunctionContext) {
        if let expr { checkLiteralFits(expr, as: type, what: what, ctx: &ctx) }
    }

    /// Each element of an integer array literal bound to `Span<elem>` must fit `elem`.
    static func checkLiteralElementsFit(_ elems: [Expr], as elem: AlType, binding: String, ctx: inout FunctionContext) {
        for (i, e) in elems.enumerated() {
            checkLiteralFits(e, as: elem, what: "element \(i) of '\(binding)'", ctx: &ctx)
        }
    }

    /// An enum case's explicit tag; a literal beyond `Int64` maps to `Int64.max`, which the u8 tag check rejects.
    static func explicitEnumTag(_ rawValue: Expr?) -> Int64? {
        switch rawValue {
            case .intLit(let explicit)?: explicit
            case .bigIntLit?: Int64.max
            case .unary(.neg, .intLit(let explicit))?: -explicit
            case .unary(.neg, .bigIntLit)?: Int64.min
            default: nil
        }
    }
}

extension Checker {
    static func isBitwiseAssign(_ op: AssignOp) -> Bool {
        op == .bitAnd || op == .bitOr || op == .bitXor
    }

    /// An untyped binding initialized from a literal-only expression (`let x = 1 << 100`) takes the enclosing
    /// function's integer return type (matching LLVM/Verifier) or `i32` otherwise, and must fit it.
    static func checkUntypedBindingLiteral(_ val: Expr, name: String, ctx: inout FunctionContext) {
        guard !hasDefiniteType(val) else { return }
        let retTy = ctx.fnSigs[ctx.fnName]?.returnType
        let target: AlType =
            if let retTy, retTy.unwrappedSecret.isInt {
                retTy
            } else {
                .i32
            }
        checkLiteralFits(val, as: target, what: "binding '\(name)'", ctx: &ctx)
    }

    /// Checks literal ranges inside `spec { requires ...; ensures ...; ... }` clauses so out-of-range constants
    /// cannot silently wrap modulo 2^width in SMT bit-vector lowering (e.g. `ensures result == 256` on `u8`).
    static func checkSpecLiterals(_ spec: SpecBlock?, ctx: inout FunctionContext) {
        guard let spec else { return }
        var specCtx = ctx
        if let retTy = ctx.fnSigs[ctx.fnName]?.returnType {
            specCtx.env["result"] = retTy
        }
        let allClauses = spec.requires + spec.ensures + spec.invariants + spec.limits + spec.proves
        for clause in allClauses {
            checkSpecExprLiterals(clause, ctx: &specCtx)
        }
        ctx.diagnostics = specCtx.diagnostics
    }

    private static func checkSpecExprLiterals(_ expr: Expr, ctx: inout FunctionContext) {
        switch expr {
            case .binary(let op, let lhs, let rhs):
                checkSpecExprLiterals(lhs, ctx: &ctx)
                checkSpecExprLiterals(rhs, ctx: &ctx)
                let lt = inferSpecExprType(lhs, ctx: ctx)
                let rt = inferSpecExprType(rhs, ctx: ctx)
                checkConstantOperands(op: op, lhs: lhs, rhs: rhs, lhsType: lt, rhsType: rt, ctx: &ctx)
            case .unary(_, let inner), .cast(let inner, _), .moveExpr(let inner), .mutExpr(let inner),
                .awaitExpr(let inner), .tryExpr(let inner), .tryPropagate(let inner):
                checkSpecExprLiterals(inner, ctx: &ctx)
            case .call(let callee, _, let args):
                checkSpecExprLiterals(callee, ctx: &ctx)
                for a in args { checkSpecExprLiterals(a.value, ctx: &ctx) }
            case .ifExpr(let c, let t, let el):
                checkSpecExprLiterals(c, ctx: &ctx)
                if let e = t.trailingExpr { checkSpecExprLiterals(e, ctx: &ctx) }
                if let e = el?.trailingExpr { checkSpecExprLiterals(e, ctx: &ctx) }
            case .switchExpr(let subject, let arms):
                checkSpecExprLiterals(subject, ctx: &ctx)
                let subjectTy = inferSpecExprType(subject, ctx: ctx)
                for arm in arms {
                    for pat in arm.patterns {
                        switch pat {
                            case .intLit(let v):
                                checkLiteralFits(.intLit(v), as: subjectTy, what: "switch case pattern", ctx: &ctx)
                            case .bigIntLit(let v):
                                checkLiteralFits(.bigIntLit(v), as: subjectTy, what: "switch case pattern", ctx: &ctx)
                            case .wildcard, .charLit, .enumCase: break
                        }
                    }
                    if let g = arm.guardExpr { checkSpecExprLiterals(g, ctx: &ctx) }
                    if let e = arm.body.trailingExpr { checkSpecExprLiterals(e, ctx: &ctx) }
                }
            case .block(let b):
                if let e = b.trailingExpr { checkSpecExprLiterals(e, ctx: &ctx) }
            case .index(let b, let i):
                checkSpecExprLiterals(b, ctx: &ctx)
                checkSpecExprLiterals(i, ctx: &ctx)
            case .member(let b, _):
                checkSpecExprLiterals(b, ctx: &ctx)
            default:
                break
        }
    }

    private static func inferSpecExprType(_ expr: Expr, ctx: FunctionContext) -> AlType {
        switch expr {
            case .ident(let name): return ctx.env[name]?.unwrappedSecret ?? .void
            case .cast(_, let tyExpr):
                var unused: [CheckDiagnostic] = []
                return resolveType(
                    tyExpr,
                    linearTypes: ctx.linearTypes,
                    enumNames: Set(ctx.enumLayouts.keys),
                    fn: ctx.fnName,
                    into: &unused
                )
                .unwrappedSecret
            case .member(.ident(let base), let field):
                if let baseTy = ctx.env[base], let sName = structTypeName(baseTy),
                    let fInfo = ctx.structLayouts[sName]?.field(field)
                {
                    return fInfo.type.unwrappedSecret
                }
                if field == "count" || field == "len" { return .usize }
                return .void
            case .index(let base, _):
                if case .span(let elem) = inferSpecExprType(base, ctx: ctx) { return elem.unwrappedSecret }
                return .void
            case .unary(.neg, let inner), .unary(.bitNot, let inner):
                return inferSpecExprType(inner, ctx: ctx)
            case .binary(let op, let lhs, let rhs):
                if op == .shl || op == .shr { return inferSpecExprType(lhs, ctx: ctx) }
                let lt = inferSpecExprType(lhs, ctx: ctx)
                if hasDefiniteType(lhs), lt.isInt { return lt }
                let rt = inferSpecExprType(rhs, ctx: ctx)
                if hasDefiniteType(rhs), rt.isInt { return rt }
                return .void
            default:
                return .void
        }
    }
}

extension Checker {
    /// If any branch of an `if` or `switch` has a definite integer type, every other branch adopts that width in
    /// LLVM and the verifier (`inferBranchType`), so constants in the other branches must fit it.
    static func checkBranchLiterals(
        exprs: [Expr?],
        types: [AlType],
        what: String,
        ctx: inout FunctionContext
    ) -> AlType? {
        var definiteTy: AlType?
        for (e, ty) in zip(exprs, types) {
            if let e, hasDefiniteType(e), ty.unwrappedSecret.isInt {
                definiteTy = ty
                break
            }
        }
        guard let definiteTy else { return nil }
        for e in exprs {
            checkLiteralFits(e, as: definiteTy, what: what, ctx: &ctx)
        }
        return definiteTy
    }

    /// A non-folded literal-only expression inside `as T` (e.g. `(c ? 1 << 100 : 0) as u8`) is evaluated by LLVM
    /// and the verifier at 128 bits for `u128`/`i128` targets and 64 bits otherwise, so its constants must fit.
    static func checkCastLiteral(inner: Expr, dst: AlType, ctx: inout FunctionContext) {
        guard !hasDefiniteType(inner), constantIntegerValue(inner) == nil, dst.unwrappedSecret.isInt else { return }
        let u = dst.unwrappedSecret
        let src: AlType = (u == .u128 || u == .i128) ? u : (u.isSignedInt ? .i64 : .u64)
        checkLiteralFits(inner, as: src, what: "operand of 'as \(u)'", ctx: &ctx)
    }
}

extension Checker {
    static func isPureNumericLiteralExpr(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .charLit: return true
            case .arrayLit(let elems): return elems.allSatisfy(isPureNumericLiteralExpr)
            case .unary(let op, let inner): return op != .not && isPureNumericLiteralExpr(inner)
            default: return false
        }
    }

    static func isPureIntegerLiteral(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .charLit: return true
            case .unary(let op, let inner): return op != .not && isPureIntegerLiteral(inner)
            default: return false
        }
    }

    static func checkAssignLiteralFits(
        _ val: Expr,
        op: AssignOp,
        as type: AlType,
        target: String,
        ctx: inout FunctionContext
    ) {
        checkLiteralFits(val, as: type, what: "assignment to '\(target)'", asBitPattern: isBitwiseAssign(op), ctx: &ctx)
    }

    static func resolveBinaryResultType(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        lu: AlType,
        ru: AlType
    ) -> AlType {
        if op == .shl || op == .shr { return lu }
        if !hasDefiniteType(lhs), hasDefiniteType(rhs) { return ru }
        if hasDefiniteType(lhs), !hasDefiniteType(rhs) { return lu }
        return lu.canLosslesslyWiden(to: ru) ? ru : lu
    }
}

extension Checker {
    static func checkReturnValueTypeAndLiteral(
        _ expr: Expr?,
        expected: AlType,
        actual: AlType,
        ctx: inout FunctionContext
    ) {
        checkConcreteTypeCompatibility(
            expected: expected,
            actual: actual,
            actualExpr: expr,
            what: "return from '\(ctx.fnName)'",
            ctx: &ctx
        )
        checkLiteralFits(expr, as: expected, what: "return from '\(ctx.fnName)'", ctx: &ctx)
    }
}

extension Checker {
    /// An expression whose only result is its value: as a statement (not the block's trailing value) it does
    /// nothing, which almost always means a line was split where it should not have been (`let x = a` / `-b`).
    static func isEffectFreeExpression(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .member, .index, .keyPath:
                return true
            case .unary(_, let inner), .cast(let inner, _):
                return isEffectFreeExpression(inner)
            case .binary(_, let lhs, let rhs):
                return isEffectFreeExpression(lhs) && isEffectFreeExpression(rhs)
            default:
                return false
        }
    }
}

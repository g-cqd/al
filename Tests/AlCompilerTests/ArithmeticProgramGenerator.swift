import AlParse

/// Random integer expressions over two parameters `a` and `b`, with an exact `LiteralInt` reference evaluator, for
/// differential testing of the checker, verifier, and code generator across all widths (`u8` ... `u128`, `i32` ...
/// `i128`), including literals above `Int64.max` and exact folding of literal-only expressions and comparisons.
struct ArithmeticProgramGenerator {
    struct IntType: Equatable {
        let name: String
        let width: Int
        let signed: Bool

        var min: LiteralInt {
            signed
                ? (LiteralInt(Int64(1)).shiftedLeft(width - 1)?.negated() ?? LiteralInt(Int64(0)))
                : LiteralInt(Int64(0))
        }

        var max: LiteralInt {
            let one = LiteralInt(Int64(1))
            let top = one.shiftedLeft(signed ? width - 1 : width) ?? one
            return top.subtracting(one) ?? LiteralInt(Int64(0))
        }

        func fits(_ v: LiteralInt) -> Bool { v.fits(width: width, signed: signed) }

        func wrap(_ v: LiteralInt) -> LiteralInt {
            LiteralFolding.converted(v, width: width, signed: signed)
        }

        func literal(_ v: LiteralInt) -> String { v.isNegative ? "(\(v))" : "\(v)" }
    }

    static let types: [IntType] = [
        IntType(name: "u8", width: 8, signed: false), IntType(name: "u16", width: 16, signed: false),
        IntType(name: "u32", width: 32, signed: false), IntType(name: "u64", width: 64, signed: false),
        IntType(name: "u128", width: 128, signed: false), IntType(name: "i32", width: 32, signed: true),
        IntType(name: "i64", width: 64, signed: true), IntType(name: "i128", width: 128, signed: true)
    ]

    enum EvalError: Error {
        /// A runtime fault on these inputs: checked `+`, `-` or `*` out of range, a shift by the width or more, a
        /// zero divisor, or signed `MIN / -1`. The verifier must refuse the function and compiled code must trap.
        case fault
        /// An invalid constant expression or out-of-range constant that `Checker.check` must reject.
        case compileError
        /// A case the generator does not model.
        case unsupported
    }

    struct Expression {
        let source: String
        /// Non-nil iff `LiteralFolding` folds this expression to an exact constant before type checking.
        let constant: LiteralInt?
        /// True iff the expression has a definite type (matches `Checker.hasDefiniteType`).
        let hasDefiniteType: Bool
        /// True when a subexpression already triggers a compile-time constant error.
        let hasCompileError: Bool
        /// Unfolded constant leaves (e.g. inside `+%`, `if`, `switch`) that adopt the enclosing type.
        let untypedConstants: [LiteralInt]
        let evaluate: (LiteralInt, LiteralInt) throws(EvalError) -> LiteralInt

        init(
            source: String,
            constant: LiteralInt? = nil,
            hasDefiniteType: Bool = true,
            hasCompileError: Bool = false,
            untypedConstants: [LiteralInt] = [],
            evaluate: @escaping (LiteralInt, LiteralInt) throws(EvalError) -> LiteralInt
        ) {
            self.source = source
            self.constant = constant
            self.hasDefiniteType = hasDefiniteType
            self.hasCompileError = hasCompileError
            self.untypedConstants = untypedConstants
            self.evaluate = evaluate
        }

        var pendingConstants: [LiteralInt] {
            constant.map { [$0] } ?? untypedConstants
        }
    }

    struct Program {
        let type: IntType
        let source: String
        let a: LiteralInt
        let b: LiteralInt
        /// `nil` when evaluating faults at runtime (see `EvalError.fault`).
        let expected: LiteralInt?
    }

    private var state: UInt64

    init(seed: UInt64) { state = seed }

    /// SplitMix64.
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.count))
    }

    mutating func value(in ty: IntType) -> LiteralInt {
        switch int(0 ... 4) {
            case 0: return LiteralInt(Int64(0))
            case 1: return LiteralInt(Int64(1))
            case 2: return ty.max
            case 3: return ty.min
            default:
                let raw = LiteralInt(limbs: [next(), next()], isNegative: false)
                return ty.wrap(raw)
        }
    }

    /// Generates one valid program (either returning an exact value or trapping at runtime), and optionally records
    /// compile-error constant expressions rejected along the way.
    mutating func program(compileErrors: inout [Program]) -> Program {
        while true {
            let ty = Self.types[int(0 ... (Self.types.count - 1))]
            let expr = expression(ty, depth: int(1 ... 4))
            let a = value(in: ty)
            let b = value(in: ty)
            let badAtReturn = expr.hasCompileError || !expr.pendingConstants.allSatisfy { ty.fits($0) }
            if badAtReturn {
                if compileErrors.count < 8 {
                    compileErrors.append(Program(type: ty, source: expr.source, a: a, b: b, expected: nil))
                }
                continue
            }
            do throws(EvalError) {
                return Program(type: ty, source: expr.source, a: a, b: b, expected: try expr.evaluate(a, b))
            } catch .fault {
                return Program(type: ty, source: expr.source, a: a, b: b, expected: nil)
            } catch .compileError {
                if compileErrors.count < 8 {
                    compileErrors.append(Program(type: ty, source: expr.source, a: a, b: b, expected: nil))
                }
            } catch {
                continue
            }
        }
    }

    mutating func expression(_ ty: IntType, depth: Int) -> Expression {
        if depth == 0 || int(0 ... 3) == 0 { return leaf(ty) }
        switch int(0 ... 10) {
            case 0, 1: return arithmetic(ty, depth: depth)
            case 2: return bitwise(ty, depth: depth)
            case 3: return shift(ty, depth: depth)
            case 4: return division(ty, depth: depth)
            case 5: return ternary(ty, depth: depth)
            case 6: return cast(ty, depth: depth)
            case 7: return computedShift(ty, depth: depth)
            case 8: return computedDivision(ty, depth: depth)
            case 9: return switchExpression(ty, depth: depth)
            default: return castChain(ty, depth: depth)
        }
    }

    mutating func leaf(_ ty: IntType) -> Expression {
        switch int(0 ... 2) {
            case 0: return Expression(source: "a") { a, _ in a }
            case 1: return Expression(source: "b") { _, b in b }
            default:
                let c = value(in: ty)
                return Expression(source: ty.literal(c), constant: c, hasDefiniteType: false) { _, _ in c }
        }
    }

    mutating func operands(_ ty: IntType, depth: Int) -> (Expression, Expression) {
        (expression(ty, depth: depth - 1), expression(ty, depth: depth - 1))
    }

    static func operandCompileError(
        _ l: Expression,
        _ r: Expression,
        ty: IntType,
        asBitPattern: Bool = false
    ) -> Bool {
        if l.hasCompileError || r.hasCompileError { return true }
        let fits: (LiteralInt) -> Bool = { v in
            ty.fits(v) || (asBitPattern && v.fits(width: ty.width, signed: !ty.signed))
        }
        if l.hasDefiniteType, !r.pendingConstants.allSatisfy(fits) { return true }
        if r.hasDefiniteType, !l.pendingConstants.allSatisfy(fits) { return true }
        return false
    }

    private mutating func arithmetic(_ ty: IntType, depth: Int) -> Expression {
        let (l, r) = operands(ty, depth: depth)
        let ops: [(String, (LiteralInt, LiteralInt) -> LiteralInt?, Bool)] = [
            ("+%", { $0.adding($1) }, false), ("-%", { $0.subtracting($1) }, false),
            ("*%", { $0.multiplied(by: $1) }, false), ("+", { $0.adding($1) }, true),
            ("-", { $0.subtracting($1) }, true), ("*", { $0.multiplied(by: $1) }, true)
        ]
        let (op, f, isChecked) = ops[int(0 ... 5)]
        let src = "(\(l.source) \(op) \(r.source))"
        if isChecked, let lc = l.constant, let rc = r.constant {
            guard !l.hasCompileError, !r.hasCompileError, let folded = f(lc, rc) else {
                return Expression(source: src, hasDefiniteType: false, hasCompileError: true) {
                    _,
                    _ throws(EvalError) in
                    throw .compileError
                }
            }
            return Expression(source: src, constant: folded, hasDefiniteType: false) { _, _ in folded }
        }
        let bad = Self.operandCompileError(l, r, ty: ty)
        let definite = l.hasDefiniteType || r.hasDefiniteType
        let pending = definite ? [] : (l.pendingConstants + r.pendingConstants)
        return Expression(
            source: src,
            hasDefiniteType: definite,
            hasCompileError: bad,
            untypedConstants: pending
        ) { a, b throws(EvalError) in
            guard let v = f(try l.evaluate(a, b), try r.evaluate(a, b)) else { throw .unsupported }
            if isChecked, !ty.fits(v) { throw .fault }
            return ty.wrap(v)
        }
    }

    private mutating func bitwise(_ ty: IntType, depth: Int) -> Expression {
        let (l, r) = operands(ty, depth: depth)
        let ops: [(String, (UInt64, UInt64) -> UInt64)] = [("&", &), ("|", |), ("^", ^)]
        let (op, f) = ops[int(0 ... 2)]
        let src = "(\(l.source) \(op) \(r.source))"
        if let lc = l.constant, let rc = r.constant {
            guard !l.hasCompileError, !r.hasCompileError, let folded = lc.bitwise(rc, f) else {
                return Expression(source: src, hasDefiniteType: false, hasCompileError: true) {
                    _,
                    _ throws(EvalError) in
                    throw .compileError
                }
            }
            return Expression(source: src, constant: folded, hasDefiniteType: false) { _, _ in folded }
        }
        let bad = Self.operandCompileError(l, r, ty: ty, asBitPattern: true)
        let definite = l.hasDefiniteType || r.hasDefiniteType
        return Expression(source: src, hasDefiniteType: definite, hasCompileError: bad) { a, b throws(EvalError) in
            guard let v = ty.wrap(try l.evaluate(a, b)).bitwise(ty.wrap(try r.evaluate(a, b)), f) else {
                throw .unsupported
            }
            return ty.wrap(v)
        }
    }

    private mutating func shift(_ ty: IntType, depth: Int) -> Expression {
        let l = expression(ty, depth: depth - 1)
        let k = int(0 ... (ty.width - 1))
        let isRight = int(0 ... 1) == 0
        let src = "(\(l.source) \(isRight ? ">>" : "<<") \(k))"
        if let lc = l.constant {
            let folded = isRight ? lc.shiftedRight(k) : lc.shiftedLeft(k)
            guard !l.hasCompileError, let folded else {
                return Expression(source: src, hasDefiniteType: false, hasCompileError: true) {
                    _,
                    _ throws(EvalError) in
                    throw .compileError
                }
            }
            return Expression(source: src, constant: folded, hasDefiniteType: false) { _, _ in folded }
        }
        return Expression(source: src, hasDefiniteType: l.hasDefiniteType, hasCompileError: l.hasCompileError) {
            a,
            b throws(EvalError) in
            let x = try l.evaluate(a, b)
            guard let v = isRight ? x.shiftedRight(k) : x.shiftedLeft(k) else { throw .unsupported }
            return ty.wrap(v)
        }
    }

    private mutating func division(_ ty: IntType, depth: Int) -> Expression {
        let l = expression(ty, depth: depth - 1)
        let divisors: [Int64] = ty.signed ? [1, 2, 3, 7, 10, -1, -3, -7] : [1, 2, 3, 7, 10, 255]
        let c = LiteralInt(divisors[int(0 ... (divisors.count - 1))])
        let isDiv = int(0 ... 1) == 0
        let src = "(\(l.source) \(isDiv ? "/" : "%") \(ty.literal(c)))"
        if let lc = l.constant {
            guard !l.hasCompileError, let qr = lc.quotientAndRemainder(dividingBy: c) else {
                return Expression(source: src, hasDefiniteType: false, hasCompileError: true) {
                    _,
                    _ throws(EvalError) in
                    throw .compileError
                }
            }
            let folded = isDiv ? qr.quotient : qr.remainder
            return Expression(source: src, constant: folded, hasDefiniteType: false) { _, _ in folded }
        }
        return Expression(source: src, hasDefiniteType: l.hasDefiniteType, hasCompileError: l.hasCompileError) {
            a,
            b throws(EvalError) in
            let x = try l.evaluate(a, b)
            if ty.signed, c == LiteralInt(Int64(-1)), x == ty.min { throw .fault }
            guard let qr = x.quotientAndRemainder(dividingBy: c) else { throw .fault }
            return ty.wrap(isDiv ? qr.quotient : qr.remainder)
        }
    }

    private mutating func ternary(_ ty: IntType, depth: Int) -> Expression {
        let (c, d) = operands(ty, depth: depth)
        let (t, e) = operands(ty, depth: depth)
        let ops: [(String, (LiteralInt, LiteralInt) -> Bool)] = [
            ("<", <), ("<=", <=), ("==", ==), ("!=", !=), (">", >), (">=", >=)
        ]
        let (op, f) = ops[int(0 ... 5)]
        let src = "(\(c.source) \(op) \(d.source) ? \(t.source) : \(e.source))"
        let condFolded = c.constant != nil && d.constant != nil
        var bad = c.hasCompileError || d.hasCompileError || t.hasCompileError || e.hasCompileError
        if !condFolded {
            if c.hasDefiniteType || d.hasDefiniteType {
                bad = bad || Self.operandCompileError(c, d, ty: ty)
            } else {
                // Two non-folded untyped sides in a comparison are evaluated at i64.
                let fitsI64: (LiteralInt) -> Bool = { $0.fits(width: 64, signed: true) }
                bad = bad || !c.pendingConstants.allSatisfy(fitsI64) || !d.pendingConstants.allSatisfy(fitsI64)
            }
        }
        let branchDefinite = t.hasDefiniteType || e.hasDefiniteType
        if branchDefinite {
            bad =
                bad || !t.pendingConstants.allSatisfy { ty.fits($0) } || !e.pendingConstants.allSatisfy { ty.fits($0) }
        }
        let pending = branchDefinite ? [] : (t.pendingConstants + e.pendingConstants)
        return Expression(
            source: src,
            hasDefiniteType: branchDefinite,
            hasCompileError: bad,
            untypedConstants: pending
        ) { a, b throws(EvalError) in
            if !condFolded, !c.hasDefiniteType, !d.hasDefiniteType { throw .unsupported }
            let cond =
                if let cc = c.constant, let dc = d.constant {
                    f(cc, dc)
                } else {
                    f(try c.evaluate(a, b), try d.evaluate(a, b))
                }
            return cond ? try t.evaluate(a, b) : try e.evaluate(a, b)
        }
    }

    private mutating func cast(_ ty: IntType, depth: Int) -> Expression {
        let mid = Self.types[int(0 ... (Self.types.count - 1))]
        let inner = expression(ty, depth: depth - 1)
        let src = "((\(inner.source) as \(mid.name)) as \(ty.name))"
        if let ic = inner.constant {
            let v = ty.wrap(mid.wrap(ic))
            return Expression(source: src, hasDefiniteType: true, hasCompileError: inner.hasCompileError) { _, _ in v }
        }
        let unsupported = !inner.hasDefiniteType
        return Expression(source: src, hasDefiniteType: true, hasCompileError: inner.hasCompileError) {
            a,
            b throws(EvalError) in
            if unsupported { throw .unsupported }
            return ty.wrap(mid.wrap(try inner.evaluate(a, b)))
        }
    }

    /// One module: each program pinned to its inputs by `requires`, with the reference result as `ensures`
    /// (0 for a faulting program, which must fail), plus a test per non-faulting program.
    static func module(_ programs: [Program], policy: String) -> String {
        var lines = ["\(policy) mod probe.differential", ""]
        for (i, p) in programs.enumerated() {
            let ty = p.type
            let exp = p.expected ?? LiteralInt(Int64(0))
            lines += [
                "pub fun f\(i)(_ a: \(ty.name), _ b: \(ty.name)) -> \(ty.name)",
                "spec {\nrequires a == \(ty.literal(p.a)) && b == \(ty.literal(p.b))\n"
                    + "ensures result == \(ty.literal(exp)) } {",
                "    \(p.source)", "}", ""
            ]
        }
        for (i, p) in programs.enumerated() {
            guard let v = p.expected else { continue }
            lines.append(
                "test \"f\(i)\" { f\(i)(\(p.type.literal(p.a)), \(p.type.literal(p.b))) == \(p.type.literal(v)) }"
            )
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

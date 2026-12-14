/// Random integer expressions over two parameters `a` and `b`, with a reference evaluator, for differential testing
/// of the verifier and the code generator against each other.
struct ArithmeticProgramGenerator {
    struct IntType: Equatable {
        let name: String
        let width: Int
        let signed: Bool

        var min: Int128 { signed ? -(Int128(1) << (width - 1)) : 0 }
        var max: Int128 { signed ? (Int128(1) << (width - 1)) - 1 : (Int128(1) << width) - 1 }

        func wrap(_ v: Int128) -> Int128 {
            let modulus = Int128(1) << width
            var r = v % modulus
            if r < 0 { r += modulus }
            if signed, r > max { r -= modulus }
            return r
        }

        func literal(_ v: Int128) -> String { v < 0 ? "(\(v) as \(name))" : "\(v)" }
    }

    static let types: [IntType] = [
        IntType(name: "u8", width: 8, signed: false), IntType(name: "u16", width: 16, signed: false),
        IntType(name: "u32", width: 32, signed: false), IntType(name: "u64", width: 64, signed: false),
        IntType(name: "i32", width: 32, signed: true), IntType(name: "i64", width: 64, signed: true)
    ]

    enum EvalError: Error {
        /// A runtime fault on these inputs: checked `+`, `-` or `*` out of range, a shift by the width or more, a
        /// zero divisor, or signed `MIN / -1`. The verifier must refuse the function and compiled code must trap.
        case fault
        /// A case the generator does not model.
        case unsupported
    }

    struct Expression {
        let source: String
        let evaluate: (Int128, Int128) throws(EvalError) -> Int128
    }

    struct Program {
        let type: IntType
        let source: String
        let a: Int128
        let b: Int128
        /// `nil` when evaluating faults (see `EvalError.fault`).
        let expected: Int128?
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

    mutating func value(in ty: IntType) -> Int128 {
        switch int(0 ... 4) {
            case 0: return 0
            case 1: return 1
            case 2: return ty.max
            case 3: return ty.min
            default:
                let span = ty.max - ty.min + 1
                let raw = Int128(next()) << 64 | Int128(next())
                return ty.min + ((raw % span) + span) % span
        }
    }

    mutating func program() -> Program {
        let ty = Self.types[int(0 ... (Self.types.count - 1))]
        let expr = expression(ty, depth: int(1 ... 4), literalAllowed: true)
        let a = value(in: ty)
        let b = value(in: ty)
        do throws(EvalError) {
            return Program(type: ty, source: expr.source, a: a, b: b, expected: try expr.evaluate(a, b))
        } catch .fault {
            return Program(type: ty, source: expr.source, a: a, b: b, expected: nil)
        } catch {
            return program()
        }
    }

    /// `literalAllowed: false` returns a bare parameter, so the expression is never literal-only.
    mutating func expression(_ ty: IntType, depth: Int, literalAllowed: Bool) -> Expression {
        if !literalAllowed { return leaf(ty, literalAllowed: false) }
        if depth == 0 || int(0 ... 3) == 0 { return leaf(ty, literalAllowed: literalAllowed) }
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

    mutating func leaf(_ ty: IntType, literalAllowed: Bool) -> Expression {
        switch int(literalAllowed ? 0 ... 2 : 0 ... 1) {
            case 0: return Expression(source: "a") { a, _ in a }
            case 1: return Expression(source: "b") { _, b in b }
            default:
                // A literal must fit in i64: the parser stores literals as Int64 bit patterns, so in a context with no
                // typed operand (`(0 - 18446744073709551615) / 10 <= 1`) 2^64 - 1 is indistinguishable from -1.
                var c = value(in: ty)
                if c > Int128(Int64.max) { c = Int128(Int64.max) }
                return Expression(source: ty.literal(c)) { _, _ in c }
        }
    }

    mutating func operands(_ ty: IntType, depth: Int) -> (Expression, Expression) {
        (
            expression(ty, depth: depth - 1, literalAllowed: true),
            expression(ty, depth: depth - 1, literalAllowed: true)
        )
    }

    private mutating func arithmetic(_ ty: IntType, depth: Int) -> Expression {
        let (l, r) = operands(ty, depth: depth)
        let ops: [(String, (Int128, Int128) -> Int128, Bool)] = [
            ("+%", { $0 + $1 }, false), ("-%", { $0 - $1 }, false), ("*%", Self.multiply, false),
            ("+", { $0 + $1 }, true), ("-", { $0 - $1 }, true), ("*", Self.multiply, true)
        ]
        let (op, f, isChecked) = ops[int(0 ... 5)]
        return Expression(source: "(\(l.source) \(op) \(r.source))") { a, b throws(EvalError) in
            let v = f(try l.evaluate(a, b), try r.evaluate(a, b))
            if isChecked, v < ty.min || v > ty.max { throw .fault }
            return ty.wrap(v)
        }
    }

    /// Product of two values of at most 64 bits. Two `u64` maxima exceed `Int128`; their low 64 bits are kept
    /// (enough for wrapping to any type here), and the result is pushed past every type's range when the true
    /// product is.
    private static func multiply(_ x: Int128, _ y: Int128) -> Int128 {
        let (product, overflow) = x.multipliedReportingOverflow(by: y)
        guard overflow else { return product }
        let low = (x &* y) & ((Int128(1) << 64) - 1)
        return (x < 0) != (y < 0) ? low - (Int128(1) << 100) : low + (Int128(1) << 100)
    }

    private mutating func bitwise(_ ty: IntType, depth: Int) -> Expression {
        let (l, r) = operands(ty, depth: depth)
        let ops: [(String, (Int128, Int128) -> Int128)] = [("&", { $0 & $1 }), ("|", { $0 | $1 }), ("^", { $0 ^ $1 })]
        let (op, f) = ops[int(0 ... 2)]
        return Expression(source: "(\(l.source) \(op) \(r.source))") { a, b throws(EvalError) in
            ty.wrap(f(ty.wrap(try l.evaluate(a, b)), ty.wrap(try r.evaluate(a, b))))
        }
    }

    private mutating func shift(_ ty: IntType, depth: Int) -> Expression {
        let l = expression(ty, depth: depth - 1, literalAllowed: true)
        let k = int(0 ... (ty.width - 1))
        if int(0 ... 1) == 0 {
            return Expression(source: "(\(l.source) >> \(k))") { a, b throws(EvalError) in
                ty.wrap(try l.evaluate(a, b) >> k)
            }
        }
        return Expression(source: "(\(l.source) << \(k))") { a, b throws(EvalError) in
            ty.wrap(try l.evaluate(a, b) << k)
        }
    }

    private mutating func division(_ ty: IntType, depth: Int) -> Expression {
        let l = expression(ty, depth: depth - 1, literalAllowed: true)
        let divisors: [Int128] = ty.signed ? [1, 2, 3, 7, 10, -1, -3, -7] : [1, 2, 3, 7, 10, 255]
        let c = divisors[int(0 ... (divisors.count - 1))]
        let isDiv = int(0 ... 1) == 0
        return Expression(source: "(\(l.source) \(isDiv ? "/" : "%") \(ty.literal(c)))") { a, b throws(EvalError) in
            let x = try l.evaluate(a, b)
            if c == -1, x == ty.min { throw .fault }
            let q = x / c  // Int128 division truncates toward zero, like al's
            return ty.wrap(isDiv ? q : x - q * c)
        }
    }

    private mutating func ternary(_ ty: IntType, depth: Int) -> Expression {
        // The compared side always mentions a parameter: a comparison of two literal-only operands is typed i64 by
        // the language, not the function's type, which this evaluator does not model.
        let c = expression(ty, depth: depth - 1, literalAllowed: false)
        let d = expression(ty, depth: depth - 1, literalAllowed: true)
        let (t, e) = operands(ty, depth: depth)
        let ops: [(String, (Int128, Int128) -> Bool)] = [
            ("<", { $0 < $1 }), ("<=", { $0 <= $1 }), ("==", { $0 == $1 }),
            ("!=", { $0 != $1 }), (">", { $0 > $1 }), (">=", { $0 >= $1 })
        ]
        let (op, f) = ops[int(0 ... 5)]
        return Expression(source: "(\(c.source) \(op) \(d.source) ? \(t.source) : \(e.source))") {
            a,
            b throws(EvalError) in
            f(try c.evaluate(a, b), try d.evaluate(a, b)) ? try t.evaluate(a, b) : try e.evaluate(a, b)
        }
    }

    private mutating func cast(_ ty: IntType, depth: Int) -> Expression {
        let mid = Self.types[int(0 ... (Self.types.count - 1))]
        let inner = expression(ty, depth: depth - 1, literalAllowed: true)
        return Expression(source: "((\(inner.source) as \(mid.name)) as \(ty.name))") { a, b throws(EvalError) in
            ty.wrap(mid.wrap(try inner.evaluate(a, b)))
        }
    }

    /// One `proven` module: each program pinned to its inputs by `requires`, with the reference result as `ensures`
    /// (0 for a faulting program, which must fail), plus a test per non-faulting program.
    static func module(_ programs: [Program], policy: String) -> String {
        var lines = ["\(policy) mod probe.differential", ""]
        for (i, p) in programs.enumerated() {
            let ty = p.type
            lines += [
                "pub fun f\(i)(_ a: \(ty.name), _ b: \(ty.name)) -> \(ty.name)",
                "spec { requires a == \(ty.literal(p.a)) && b == \(ty.literal(p.b)); "
                    + "ensures result == \(ty.literal(p.expected ?? 0)) } {",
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

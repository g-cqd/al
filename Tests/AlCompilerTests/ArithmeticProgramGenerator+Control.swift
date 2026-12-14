/// Expression kinds whose faults and control flow depend on computed values: shifts by a computed amount, division
/// by a computed divisor, `switch` over a computed subject, and chains of casts.
extension ArithmeticProgramGenerator {
    /// `l << r` or `l >> r` with a computed amount, sometimes masked into range. An amount outside `0..<width`
    /// (a negative signed amount included, as the comparison is unsigned) is a fault.
    mutating func computedShift(_ ty: IntType, depth: Int) -> Expression {
        let (l, r) = operands(ty, depth: depth)
        let masked = int(0 ... 2) != 0
        let amountSource = masked ? "(\(r.source) & \(ty.width - 1))" : r.source
        let isLeft = int(0 ... 1) == 0
        return Expression(source: "(\(l.source) \(isLeft ? "<<" : ">>") \(amountSource))") { a, b throws(EvalError) in
            let x = try l.evaluate(a, b)
            var k = try r.evaluate(a, b)
            if masked { k = ty.wrap(k & Int128(ty.width - 1)) }
            guard k >= 0, k < ty.width else { throw .fault }
            return ty.wrap(isLeft ? x << Int(k) : x >> Int(k))
        }
    }

    /// `l / r` or `l % r` with a computed divisor: zero is a fault, and so is signed `MIN / -1` and `MIN % -1`.
    mutating func computedDivision(_ ty: IntType, depth: Int) -> Expression {
        let (l, r) = operands(ty, depth: depth)
        let isDiv = int(0 ... 1) == 0
        return Expression(source: "(\(l.source) \(isDiv ? "/" : "%") \(r.source))") { a, b throws(EvalError) in
            let x = try l.evaluate(a, b)
            let d = try r.evaluate(a, b)
            if d == 0 { throw .fault }
            if ty.signed, x == ty.min, d == -1 { throw .fault }
            let q = x / d  // truncates toward zero, like al
            return ty.wrap(isDiv ? q : x - q * d)
        }
    }

    /// `switch` over a parameter, optionally masked, with two to three distinct literal cases and a default.
    mutating func switchExpression(_ ty: IntType, depth: Int) -> Expression {
        let p = leaf(ty, literalAllowed: false)
        let masked = int(0 ... 1) == 0
        let subject = masked ? "(\(p.source) & 7)" : p.source
        var keys: [Int128] = []
        while keys.count < int(2 ... 3) {
            let k = Int128(int(0 ... 7))
            if !keys.contains(k) { keys.append(k) }
        }
        let bodies = (0 ... keys.count).map { _ in expression(ty, depth: depth - 1, literalAllowed: true) }
        var source = "(switch \(subject) {"
        for (k, body) in zip(keys, bodies) { source += " case \(k) { \(body.source) }" }
        source += " default { \(bodies[keys.count].source) } })"
        return Expression(source: source) { a, b throws(EvalError) in
            var v = try p.evaluate(a, b)
            if masked { v = ty.wrap(v & 7) }
            let arm = keys.firstIndex(of: v) ?? keys.count
            return try bodies[arm].evaluate(a, b)
        }
    }

    /// Two to three intermediate casts: `(((x as t1) as t2) as t3) as ty`.
    mutating func castChain(_ ty: IntType, depth: Int) -> Expression {
        let inner = expression(ty, depth: depth - 1, literalAllowed: true)
        let chain = (0 ..< int(2 ... 3)).map { _ in Self.types[int(0 ... (Self.types.count - 1))] }
        var source = inner.source
        for t in chain { source = "(\(source) as \(t.name))" }
        source = "(\(source) as \(ty.name))"
        return Expression(source: source) { a, b throws(EvalError) in
            var v = try inner.evaluate(a, b)
            for t in chain { v = t.wrap(v) }
            return ty.wrap(v)
        }
    }
}

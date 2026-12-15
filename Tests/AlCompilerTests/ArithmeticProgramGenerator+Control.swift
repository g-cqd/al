import AlParse

extension ArithmeticProgramGenerator {
    /// `l << r` or `l >> r` with a computed shift amount: masked (`r & (w - 1)`) two-thirds of the time so both
    /// in-bounds shifts and out-of-bounds traps are tested.
    mutating func computedShift(_ ty: IntType, depth: Int) -> Expression {
        let (l, r) = operands(ty, depth: depth)
        let masked = int(0 ... 2) != 0
        let maskVal = LiteralInt(Int64(ty.width - 1))
        let amount: Expression =
            if masked {
                if let rc = r.constant, !r.hasCompileError, let folded = rc.bitwise(maskVal, &) {
                    Expression(source: "(\(r.source) & \(ty.width - 1))", constant: folded, hasDefiniteType: false) {
                        _,
                        _ in folded
                    }
                } else {
                    Expression(
                        source: "(\(r.source) & \(ty.width - 1))",
                        hasDefiniteType: r.hasDefiniteType,
                        hasCompileError: r.hasCompileError
                    ) { a, b throws(EvalError) in
                        guard let v = ty.wrap(try r.evaluate(a, b)).bitwise(maskVal, &) else { throw .unsupported }
                        return ty.wrap(v)
                    }
                }
            } else {
                r
            }
        let isLeft = int(0 ... 1) == 0
        let src = "(\(l.source) \(isLeft ? "<<" : ">>") \(amount.source))"
        if let lc = l.constant, let ac = amount.constant {
            guard !l.hasCompileError, !amount.hasCompileError, let count = ac.int64Value, count >= 0, count <= 256,
                let folded = isLeft ? lc.shiftedLeft(Int(count)) : lc.shiftedRight(Int(count))
            else {
                return Expression(source: src, hasDefiniteType: false, hasCompileError: true) {
                    _,
                    _ throws(EvalError) in
                    throw .compileError
                }
            }
            return Expression(source: src, constant: folded, hasDefiniteType: false) { _, _ in folded }
        }
        return Expression(
            source: src,
            hasDefiniteType: l.hasDefiniteType,
            hasCompileError: l.hasCompileError || amount.hasCompileError
        ) { a, b throws(EvalError) in
            let x = try l.evaluate(a, b)
            let k = try amount.evaluate(a, b)
            guard let count = k.int64Value, count >= 0, count < ty.width else { throw .fault }
            guard let v = isLeft ? x.shiftedLeft(Int(count)) : x.shiftedRight(Int(count)) else { throw .unsupported }
            return ty.wrap(v)
        }
    }

    /// `l / r` or `l % r` with a computed divisor: zero is a fault, and so is signed `MIN / -1` and `MIN % -1`.
    mutating func computedDivision(_ ty: IntType, depth: Int) -> Expression {
        let (l, r) = operands(ty, depth: depth)
        let isDiv = int(0 ... 1) == 0
        let src = "(\(l.source) \(isDiv ? "/" : "%") \(r.source))"
        if let lc = l.constant, let rc = r.constant {
            guard !l.hasCompileError, !r.hasCompileError, let qr = lc.quotientAndRemainder(dividingBy: rc) else {
                return Expression(source: src, hasDefiniteType: false, hasCompileError: true) {
                    _,
                    _ throws(EvalError) in
                    throw .compileError
                }
            }
            let folded = isDiv ? qr.quotient : qr.remainder
            return Expression(source: src, constant: folded, hasDefiniteType: false) { _, _ in folded }
        }
        let bad = Self.operandCompileError(l, r, ty: ty)
        let definite = l.hasDefiniteType || r.hasDefiniteType
        return Expression(source: src, hasDefiniteType: definite, hasCompileError: bad) { a, b throws(EvalError) in
            let x = try l.evaluate(a, b)
            let d = try r.evaluate(a, b)
            if d.isZero { throw .fault }
            if ty.signed, x == ty.min, d == LiteralInt(Int64(-1)) { throw .fault }
            guard let qr = x.quotientAndRemainder(dividingBy: d) else { throw .fault }
            return ty.wrap(isDiv ? qr.quotient : qr.remainder)
        }
    }

    /// `switch` over a parameter, optionally masked, with two to three distinct literal cases and a default.
    mutating func switchExpression(_ ty: IntType, depth: Int) -> Expression {
        let useA = int(0 ... 1) == 0
        let p = Expression(source: useA ? "a" : "b") { a, b in useA ? a : b }
        let masked = int(0 ... 1) == 0
        let subject = masked ? "(\(p.source) & 7)" : p.source
        var keys: [LiteralInt] = []
        while keys.count < int(2 ... 3) {
            let k = LiteralInt(Int64(int(0 ... 7)))
            if !keys.contains(k) { keys.append(k) }
        }
        let bodies = (0 ... keys.count).map { _ in expression(ty, depth: depth - 1) }
        var source = "(switch \(subject) {"
        for (k, body) in zip(keys, bodies) { source += " case \(k) { \(body.source) }" }
        source += " default { \(bodies[keys.count].source) } })"
        let definite = bodies.contains(where: \.hasDefiniteType)
        var bad = bodies.contains(where: \.hasCompileError)
        if definite {
            bad = bad || bodies.contains { !$0.pendingConstants.allSatisfy { ty.fits($0) } }
        }
        let pending = definite ? [] : bodies.flatMap(\.pendingConstants)
        return Expression(
            source: source,
            hasDefiniteType: definite,
            hasCompileError: bad,
            untypedConstants: pending
        ) { a, b throws(EvalError) in
            var v = try p.evaluate(a, b)
            if masked {
                guard let m = v.bitwise(LiteralInt(Int64(7)), &) else { throw .unsupported }
                v = ty.wrap(m)
            }
            let arm = keys.firstIndex(of: v) ?? keys.count
            return try bodies[arm].evaluate(a, b)
        }
    }

    /// Two to three intermediate casts: `(((x as t1) as t2) as t3) as ty`.
    mutating func castChain(_ ty: IntType, depth: Int) -> Expression {
        let inner = expression(ty, depth: depth - 1)
        let chain = (0 ..< int(2 ... 3)).map { _ in Self.types[int(0 ... (Self.types.count - 1))] }
        var source = inner.source
        for t in chain { source = "(\(source) as \(t.name))" }
        source = "(\(source) as \(ty.name))"
        if let ic = inner.constant {
            var v = ic
            for t in chain { v = t.wrap(v) }
            let result = ty.wrap(v)
            return Expression(source: source, hasDefiniteType: true, hasCompileError: inner.hasCompileError) { _, _ in
                result
            }
        }
        let unsupported = !inner.hasDefiniteType
        return Expression(source: source, hasDefiniteType: true, hasCompileError: inner.hasCompileError) {
            a,
            b throws(EvalError) in
            if unsupported { throw .unsupported }
            var v = try inner.evaluate(a, b)
            for t in chain { v = t.wrap(v) }
            return ty.wrap(v)
        }
    }
}

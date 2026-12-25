/// Exact decimal significand + exponent decomposition for RFC 8259 JSON numbers (for numeric equality and JSON Schema bounds).
/// Proven, zero-heap (`no_alloc`, `no_recursion`).
///
/// ```al
/// let a: Span<u8> = "1e2"
/// let b: Span<u8> = "100.0"
/// expect(JSONNumber.equals(a, aStart: 0, aEnd: a.count, b, bStart: 0, bEnd: b.count))
/// ```
proven mod al.std.encoding.json.number

/// Exact decimal significand + exponent decomposition for RFC 8259 JSON numbers.
pub struct JSONNumber: Sendable {
    private static fun parseExpValue(_ buf: Span<u8>, from start: usize, end limit: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= -1_000_000 && result <= 1_000_000
    } {
        var p: usize = start
        var neg = false
        if p < limit && (buf[p] == '+' || buf[p] == '-') {
            neg = buf[p] == '-'
            p += 1
        }
        var mag: i64 = 0
        for p < limit && buf[p] >= '0' && buf[p] <= '9' invariant p >= start && p <= limit && mag >= 0 && mag <= 1_000_000 limit limit - p + 1 {
            mag = mag < 100_000 ? (mag * 10 + ((buf[p] - '0') as i64)) : 1_000_000
            p += 1
        }
        neg ? (0 - mag) : mag
    }

    private static fun scanIntDigits(_ buf: Span<u8>, from start: usize, end limit: usize, state: inout Span<i64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && state.count >= 3
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        var m: i64 = state[0]
        var e: i64 = state[1]
        var trunc: i64 = state[2]
        for p < limit && buf[p] >= '0' && buf[p] <= '9' invariant p >= start && p <= limit limit limit - p + 1 {
            let d = (buf[p] - '0') as i64
            if m >= 0 && m < 99_999_999_999_999_999 {
                m = m * 10 + d
            } else {
                if e < 1_000_000_000 {
                    e += 1
                }
                if d != 0 {
                    trunc = 1
                }
            }
            p += 1
        }
        state[0] = m
        state[1] = e
        state[2] = trunc
        p
    }

    private static fun scanFraction(_ buf: Span<u8>, from start: usize, end limit: usize, state: inout Span<i64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && state.count >= 3
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        var m: i64 = state[0]
        var e: i64 = state[1]
        var trunc: i64 = state[2]
        for p < limit && buf[p] >= '0' && buf[p] <= '9' invariant p >= start && p <= limit limit limit - p + 1 {
            let d = (buf[p] - '0') as i64
            if m >= 0 && m < 99_999_999_999_999_999 {
                m = m * 10 + d
                if e > -1_000_000_000 {
                    e -= 1
                }
            } else if d != 0 {
                trunc = 1
            }
            p += 1
        }
        state[0] = m
        state[1] = e
        state[2] = trunc
        p
    }

    private static fun normalizeInto(out: inout Span<i64>, neg: i64, mantissa: i64, exp: i64, trunc: i64)
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 4
    } {
        if mantissa <= 0 {
            out[0] = 0
            out[1] = 0
            out[2] = 0
            out[3] = trunc
            return
        }
        var m: i64 = mantissa
        var e: i64 = exp
        for _ in 0..20 {
            if m % 10 != 0 {
                break
            }
            m = m / 10
            if e < 1_000_000_000 {
                e += 1
            }
        }
        out[0] = neg
        out[1] = m
        out[2] = e
        out[3] = trunc
    }

    private static fun addExponent(base: i64, parsed: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires parsed >= -1_000_000 && parsed <= 1_000_000
    } {
        if base > -1_000_000_000 && base < 1_000_000_000 {
            return base + parsed
        }
        base
    }

    /// Parses a valid JSON number lexeme `buf[start..end)` into `(sign, mantissa, exp10, truncated)` inside `out[0..4)`.
    /// `out[0]` = sign (`0`/`1`), `out[1]` = normalized mantissa (`0` iff zero), `out[2]` = base-10 exponent, `out[3]` = non-zero if >18 significant digits.
    pub static fun decompose(_ buf: Span<u8>, start: usize, end limit: usize, out: inout Span<i64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count >= 4
    } {
        if start >= limit {
            return false
        }
        let neg: i64 = buf[start] == '-' ? 1 : 0
        var state = Span<i64>(stack: 3)
        state[0] = 0
        state[1] = 0
        state[2] = 0
        var p: usize = JSONNumber.scanIntDigits(buf, from: start + (neg as usize), end: limit, &state)
        if p < limit && buf[p] == '.' {
            p = JSONNumber.scanFraction(buf, from: p + 1, end: limit, &state)
        }
        var exp: i64 = state[1]
        if p < limit && (buf[p] == 'e' || buf[p] == 'E') {
            let parsedExp: i64 = JSONNumber.parseExpValue(buf, from: p + 1, end: limit)
            if parsedExp >= 1_000_000 || parsedExp <= -1_000_000 {
                state[2] = 1
            }
            exp = JSONNumber.addExponent(base: exp, parsed: parsedExp)
        }
        JSONNumber.normalizeInto(&out, neg: neg, mantissa: state[0], exp: exp, trunc: state[2])
        true
    }

    /// Exact RFC 8259 / JSON Schema numeric equality between two number lexemes (`1`, `1.0`, `1e0`, `-0` == `0`).
    pub static fun equals(_ aBuf: Span<u8>, aStart: usize, aEnd: usize, _ bBuf: Span<u8>, bStart: usize, bEnd: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires aStart <= aEnd && aEnd <= aBuf.count && aBuf.count <= 1_000_000_000
        requires bStart <= bEnd && bEnd <= bBuf.count && bBuf.count <= 1_000_000_000
    } {
        var a = Span<i64>(stack: 4)
        var b = Span<i64>(stack: 4)
        if !JSONNumber.decompose(aBuf, start: aStart, end: aEnd, &a) {
            return false
        }
        if !JSONNumber.decompose(bBuf, start: bStart, end: bEnd, &b) {
            return false
        }
        a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == 0 && b[3] == 0
    }

    private static fun digitCount(_ m: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires m >= 0
        ensures result >= 0 && result <= 20
    } {
        var t: i64 = m
        var d: i64 = 0
        for _ in 0..20 invariant d >= 0 && d <= 20 {
            if t <= 0 {
                break
            }
            t = t / 10
            if d < 20 {
                d += 1
            }
        }
        d < 0 ? 0 : (d > 20 ? 20 : d)
    }

    private static fun scaleToDigits(_ value: i64, from current: i64, to target: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires value >= 0 && current >= 0 && current <= 20 && target >= 0 && target <= 20
    } {
        var v: i64 = value
        var d: i64 = current
        for _ in 0..20 invariant v >= 0 && d >= 0 && d <= 20 {
            if d >= target || v >= 99_999_999_999_999_999 {
                break
            }
            v *= 10
            d += 1
        }
        v
    }

    private static fun orderDiff(_ e1: i64, _ d1: i64, _ e2: i64, _ d2: i64) -> i32
    spec {
        effects no_alloc, no_recursion
        requires d1 >= 0 && d1 <= 20 && d2 >= 0 && d2 <= 20
        ensures result >= -1 && result <= 1
    } {
        if e1 <= -2_000_000_000 || e1 >= 2_000_000_000 {
            return 0
        }
        if e2 <= -2_000_000_000 || e2 >= 2_000_000_000 {
            return 0
        }
        let o1: i64 = e1 + d1
        let o2: i64 = e2 + d2
        o1 < o2 ? -1 : (o1 > o2 ? 1 : 0)
    }

    private static fun compareMagnitudes(_ m1: i64, _ e1: i64, _ m2: i64, _ e2: i64) -> i32
    spec {
        effects no_alloc, no_recursion
        requires m1 >= 0 && m2 >= 0
        ensures result >= -1 && result <= 1
    } {
        if m1 == 0 && m2 == 0 {
            return 0
        }
        if m1 == 0 {
            return -1
        }
        if m2 == 0 {
            return 1
        }
        let d1: i64 = JSONNumber.digitCount(m1)
        let d2: i64 = JSONNumber.digitCount(m2)
        let od: i32 = JSONNumber.orderDiff(e1, d1, e2, d2)
        if od != 0 {
            return od
        }
        let a: i64 = JSONNumber.scaleToDigits(m1, from: d1, to: d2)
        let b: i64 = JSONNumber.scaleToDigits(m2, from: d2, to: d1)
        a < b ? -1 : (a > b ? 1 : 0)
    }

    /// Exact comparison of two JSON number lexemes (up to 18 significant digits): `-1` if `a < b`, `0` if equal, `1` if `a > b`.
    pub static fun compare(_ aBuf: Span<u8>, aStart: usize, aEnd: usize, _ bBuf: Span<u8>, bStart: usize, bEnd: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires aStart <= aEnd && aEnd <= aBuf.count && aBuf.count <= 1_000_000_000
        requires bStart <= bEnd && bEnd <= bBuf.count && bBuf.count <= 1_000_000_000
        ensures result >= -1 && result <= 1
    } {
        var a = Span<i64>(stack: 4)
        var b = Span<i64>(stack: 4)
        if !JSONNumber.decompose(aBuf, start: aStart, end: aEnd, &a) {
            return 0
        }
        if !JSONNumber.decompose(bBuf, start: bStart, end: bEnd, &b) {
            return 0
        }
        if a[1] <= 0 && b[1] <= 0 {
            return 0
        }
        if a[0] != b[0] {
            return a[0] == 1 ? -1 : 1
        }
        let m1: i64 = a[1] >= 0 ? a[1] : 0
        let m2: i64 = b[1] >= 0 ? b[1] : 0
        let cmp: i32 = JSONNumber.compareMagnitudes(m1, a[2], m2, b[2])
        if a[0] == 1 {
            return cmp < 0 ? 1 : (cmp > 0 ? -1 : 0)
        }
        cmp
    }
}

test "JSONNumber exact decimal equality & ordering (1 == 1.0 == 1e0, -0 == 0, -2.5 < -1 < 0 < 0.01 < 1e2)" {
    let n1: Span<u8> = "1"
    let n2: Span<u8> = "1.00"
    let n3: Span<u8> = "1e0"
    let z1: Span<u8> = "-0.0e5"
    let z2: Span<u8> = "0"
    let a: Span<u8> = "-2.5"
    let b: Span<u8> = "0.01"
    let c: Span<u8> = "1e2"
    expect(JSONNumber.equals(n1, aStart: 0, aEnd: 1, n2, bStart: 0, bEnd: 4))
    expect(JSONNumber.equals(n1, aStart: 0, aEnd: 1, n3, bStart: 0, bEnd: 3))
    expect(JSONNumber.equals(z1, aStart: 0, aEnd: 6, z2, bStart: 0, bEnd: 1))
    expect(JSONNumber.compare(a, aStart: 0, aEnd: 4, z2, bStart: 0, bEnd: 1) == -1)
    expect(JSONNumber.compare(b, aStart: 0, aEnd: 4, c, bStart: 0, bEnd: 3) == -1)
    let big1: Span<u8> = "1e1000000"
    let big2: Span<u8> = "1e1000001"
    expect(!JSONNumber.equals(big1, aStart: 0, aEnd: big1.count, big2, bStart: 0, bEnd: big2.count))
}

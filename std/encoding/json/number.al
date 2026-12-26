/// Exact decimal significand + exponent decomposition for RFC 8259 JSON numbers (for numeric equality and JSON Schema bounds).
/// Fast path handles <=18 significant digits in registers; arbitrary-length exact streaming fallback guarantees
/// `compare(a, b) == 0 <==> equals(a, b)` universally (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let a: Span<u8> = "1e2"
/// let b: Span<u8> = "100.0"
/// expect(JSONNumber.equals(a, aStart: 0, aEnd: a.count, b, bStart: 0, bEnd: b.count))
/// ```
proven mod al.std.encoding.json.number

private struct ExactNumMeta: Sendable {
    let neg: bool
    let isZero: bool
    let firstNz: usize
    let mantEnd: usize
    let order10: i128
}

/// Exact decimal significand + exponent decomposition and arbitrary-precision ordering for RFC 8259 JSON numbers.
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
        while p < limit && buf[p] >= '0' && buf[p] <= '9' invariant p >= start && p <= limit && mag >= 0 && mag <= 1_000_000 limit limit - p + 1 {
            mag = mag < 100_000 ? (mag * 10 + ((buf[p] - '0') as i64)) : 1_000_000
            p += 1
        }
        neg ? (0 - mag) : mag
    }

    private static fun parseExp128(_ buf: Span<u8>, from start: usize, end limit: usize) -> i128
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        var p: usize = start
        var neg = false
        if p < limit && (buf[p] == '+' || buf[p] == '-') {
            neg = buf[p] == '-'
            p += 1
        }
        var mag: i128 = 0
        let cap: i128 = 100_000_000_000_000_000_000_000_000_000_000_000
        while p < limit && buf[p] >= '0' && buf[p] <= '9' invariant p >= start && p <= limit limit limit - p + 1 {
            if mag < cap { mag = mag * 10 + ((buf[p] - '0') as i128) }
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
        while p < limit && buf[p] >= '0' && buf[p] <= '9' invariant p >= start && p <= limit limit limit - p + 1 {
            let d = (buf[p] - '0') as i64
            if m >= 0 && m < 99_999_999_999_999_999 {
                m = m * 10 + d
            } else {
                if e < 1_000_000_000 { e += 1 }
                if d != 0 { trunc = 1 }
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
        while p < limit && buf[p] >= '0' && buf[p] <= '9' invariant p >= start && p <= limit limit limit - p + 1 {
            let d = (buf[p] - '0') as i64
            if m >= 0 && m < 99_999_999_999_999_999 {
                m = m * 10 + d
                if e > -1_000_000_000 { e -= 1 }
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
    spec { effects no_alloc, no_recursion; requires out.count >= 4 } {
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
            if m % 10 != 0 { break }
            m = m / 10
            if e < 1_000_000_000 { e += 1 }
        }
        out[0] = neg
        out[1] = m
        out[2] = e
        out[3] = trunc
    }

    private static fun addExponent(base: i64, parsed: i64) -> i64
    spec { effects no_alloc, no_recursion; requires parsed >= -1_000_000 && parsed <= 1_000_000 } {
        (base > -1_000_000_000 && base < 1_000_000_000) ? (base + parsed) : base
    }

    /// Parses a valid JSON number lexeme `buf[start..end)` into `(sign, mantissa, exp10, truncated)` inside `out[0..4)`.
    pub static fun decompose(_ buf: Span<u8>, start: usize, end limit: usize, out: inout Span<i64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count >= 4
    } {
        if start >= limit { return false }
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
            if parsedExp >= 1_000_000 || parsedExp <= -1_000_000 { state[2] = 1 }
            exp = JSONNumber.addExponent(base: exp, parsed: parsedExp)
        }
        JSONNumber.normalizeInto(&out, neg: neg, mantissa: state[0], exp: exp, trunc: state[2])
        true
    }

    private static fun scanMantissaBounds(_ buf: Span<u8>, from pStart: usize, end limit: usize, out: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires pStart <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count >= 3
        ensures out[0] <= limit && out[1] <= limit && out[2] <= limit
    } {
        var p: usize = pStart
        var dotPos: usize = limit
        var firstNz: usize = limit
        while p < limit invariant p >= pStart && p <= limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if c == 'e' || c == 'E' { break }
            if c == '.' {
                dotPos = p
            } else if firstNz == limit && c >= '1' && c <= '9' {
                firstNz = p
            }
            p += 1
        }
        out[0] = p
        out[1] = dotPos
        out[2] = firstNz
    }

    private static fun scanExactMeta(_ buf: Span<u8>, start: usize, end limit: usize) -> ExactNumMeta
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        if start >= limit {
            return ExactNumMeta(neg: false, isZero: true, firstNz: limit, mantEnd: limit, order10: 0)
        }
        let neg: bool = buf[start] == '-'
        var pos = Span<usize>(stack: 3)
        JSONNumber.scanMantissaBounds(buf, from: start + (neg as usize), end: limit, &pos)
        let mantEnd: usize = pos[0]
        let dotPos: usize = pos[1]
        let firstNz: usize = pos[2]
        if firstNz >= mantEnd {
            return ExactNumMeta(neg: false, isZero: true, firstNz: mantEnd, mantEnd: mantEnd, order10: 0)
        }
        let effDot: usize = dotPos < mantEnd ? dotPos : mantEnd
        let baseOrder: i128 = firstNz < effDot ? ((effDot - firstNz - 1) as i128) : (0 - ((firstNz - effDot) as i128))
        let expPart: i128 = (mantEnd < limit && (buf[mantEnd] == 'e' || buf[mantEnd] == 'E')) ? JSONNumber.parseExp128(buf, from: mantEnd + 1, end: limit) : 0
        ExactNumMeta(neg: neg, isZero: false, firstNz: firstNz, mantEnd: mantEnd, order10: baseOrder + expPart)
    }

    private static fun nextDigitPos(_ buf: Span<u8>, at pos: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= limit && limit <= buf.count; ensures result >= pos && result <= limit } {
        (pos < limit && buf[pos] == '.') ? (pos + 1) : pos
    }

    private static fun streamCompareDigits(_ aBuf: Span<u8>, _ am: ExactNumMeta, _ bBuf: Span<u8>, _ bm: ExactNumMeta) -> i32
    spec {
        effects no_alloc, no_recursion
        requires am.firstNz <= am.mantEnd && am.mantEnd <= aBuf.count && aBuf.count <= 1_000_000_000
        requires bm.firstNz <= bm.mantEnd && bm.mantEnd <= bBuf.count && bBuf.count <= 1_000_000_000
        ensures result >= -1 && result <= 1
    } {
        var ia: usize = am.firstNz
        var ib: usize = bm.firstNz
        let remA: usize = am.mantEnd - ia
        let remB: usize = bm.mantEnd - ib
        let steps: usize = (remA > remB ? remA : remB) + 2
        for _ in 0..steps invariant ia <= am.mantEnd && ib <= bm.mantEnd {
            ia = JSONNumber.nextDigitPos(aBuf, at: ia, end: am.mantEnd)
            ib = JSONNumber.nextDigitPos(bBuf, at: ib, end: bm.mantEnd)
            let da: u8 = ia < am.mantEnd ? aBuf[ia] : '0'
            let db: u8 = ib < bm.mantEnd ? bBuf[ib] : '0'
            if da != db { return da < db ? -1 : 1 }
            if ia >= am.mantEnd && ib >= bm.mantEnd { return 0 }
            ia = ia < am.mantEnd ? (ia + 1) : ia
            ib = ib < bm.mantEnd ? (ib + 1) : ib
        }
        0
    }

    private static fun compareExact(_ aBuf: Span<u8>, aStart: usize, aEnd: usize, _ bBuf: Span<u8>, bStart: usize, bEnd: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires aStart <= aEnd && aEnd <= aBuf.count && aBuf.count <= 1_000_000_000
        requires bStart <= bEnd && bEnd <= bBuf.count && bBuf.count <= 1_000_000_000
        ensures result >= -1 && result <= 1
    } {
        let am: ExactNumMeta = JSONNumber.scanExactMeta(aBuf, start: aStart, end: aEnd)
        let bm: ExactNumMeta = JSONNumber.scanExactMeta(bBuf, start: bStart, end: bEnd)
        if am.isZero && bm.isZero { return 0 }
        if am.isZero { return bm.neg ? 1 : -1 }
        if bm.isZero { return am.neg ? -1 : 1 }
        if am.neg != bm.neg { return am.neg ? -1 : 1 }
        var cmp: i32 = 0
        if am.order10 != bm.order10 {
            cmp = am.order10 < bm.order10 ? -1 : 1
        } else {
            cmp = JSONNumber.streamCompareDigits(aBuf, am, bBuf, bm)
        }
        am.neg ? (0 - cmp) : cmp
    }

    /// Exact RFC 8259 / JSON Schema numeric equality between two number lexemes of arbitrary length (`-0` == `0`).
    pub static fun equals(_ aBuf: Span<u8>, aStart: usize, aEnd: usize, _ bBuf: Span<u8>, bStart: usize, bEnd: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires aStart <= aEnd && aEnd <= aBuf.count && aBuf.count <= 1_000_000_000
        requires bStart <= bEnd && bEnd <= bBuf.count && bBuf.count <= 1_000_000_000
    } {
        var a = Span<i64>(stack: 4)
        var b = Span<i64>(stack: 4)
        if !JSONNumber.decompose(aBuf, start: aStart, end: aEnd, &a) { return false }
        if !JSONNumber.decompose(bBuf, start: bStart, end: bEnd, &b) { return false }
        if a[3] != 0 || b[3] != 0 {
            return JSONNumber.compareExact(aBuf, aStart: aStart, aEnd: aEnd, bBuf, bStart: bStart, bEnd: bEnd) == 0
        }
        a[0] == b[0] && a[1] == b[1] && a[2] == b[2]
    }

    private static fun digitCount(_ m: i64) -> i64
    spec { effects no_alloc, no_recursion; requires m >= 0; ensures result >= 0 && result <= 20 } {
        var t: i64 = m
        var d: i64 = 0
        for _ in 0..20 invariant d >= 0 && d <= 20 {
            if t <= 0 { break }
            t = t / 10
            if d < 20 { d += 1 }
        }
        d < 0 ? 0 : (d > 20 ? 20 : d)
    }

    private static fun scaleToDigits(_ value: i64, from current: i64, to target: i64) -> i64
    spec { effects no_alloc, no_recursion; requires value >= 0 && current >= 0 && current <= 20 && target >= 0 && target <= 20 } {
        var v: i64 = value
        var d: i64 = current
        for _ in 0..20 invariant v >= 0 && d >= 0 && d <= 20 {
            if d >= target || v >= 99_999_999_999_999_999 { break }
            v *= 10
            d += 1
        }
        v
    }

    private static fun orderDiff(_ e1: i64, _ d1: i64, _ e2: i64, _ d2: i64) -> i32
    spec { effects no_alloc, no_recursion; requires d1 >= 0 && d1 <= 20 && d2 >= 0 && d2 <= 20; ensures result >= -1 && result <= 1 } {
        if e1 <= -2_000_000_000 || e1 >= 2_000_000_000 { return 0 }
        if e2 <= -2_000_000_000 || e2 >= 2_000_000_000 { return 0 }
        let o1: i64 = e1 + d1
        let o2: i64 = e2 + d2
        o1 < o2 ? -1 : (o1 > o2 ? 1 : 0)
    }

    private static fun compareMagnitudes(_ m1: i64, _ e1: i64, _ m2: i64, _ e2: i64) -> i32
    spec { effects no_alloc, no_recursion; requires m1 >= 0 && m2 >= 0; ensures result >= -1 && result <= 1 } {
        if m1 == 0 && m2 == 0 { return 0 }
        if m1 == 0 { return -1 }
        if m2 == 0 { return 1 }
        let d1: i64 = JSONNumber.digitCount(m1)
        let d2: i64 = JSONNumber.digitCount(m2)
        let od: i32 = JSONNumber.orderDiff(e1, d1, e2, d2)
        if od != 0 { return od }
        let a: i64 = JSONNumber.scaleToDigits(m1, from: d1, to: d2)
        let b: i64 = JSONNumber.scaleToDigits(m2, from: d2, to: d1)
        a < b ? -1 : (a > b ? 1 : 0)
    }

    /// Exact comparison of two JSON number lexemes of arbitrary length: `-1` if `a < b`, `0` if equal, `1` if `a > b`.
    pub static fun compare(_ aBuf: Span<u8>, aStart: usize, aEnd: usize, _ bBuf: Span<u8>, bStart: usize, bEnd: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires aStart <= aEnd && aEnd <= aBuf.count && aBuf.count <= 1_000_000_000
        requires bStart <= bEnd && bEnd <= bBuf.count && bBuf.count <= 1_000_000_000
        ensures result >= -1 && result <= 1
    } {
        var a = Span<i64>(stack: 4)
        var b = Span<i64>(stack: 4)
        if !JSONNumber.decompose(aBuf, start: aStart, end: aEnd, &a) { return 0 }
        if !JSONNumber.decompose(bBuf, start: bStart, end: bEnd, &b) { return 0 }
        if a[3] != 0 || b[3] != 0 {
            return JSONNumber.compareExact(aBuf, aStart: aStart, aEnd: aEnd, bBuf, bStart: bStart, bEnd: bEnd)
        }
        if a[1] <= 0 && b[1] <= 0 { return 0 }
        if a[0] != b[0] { return a[0] == 1 ? -1 : 1 }
        let m1: i64 = a[1] >= 0 ? a[1] : 0
        let m2: i64 = b[1] >= 0 ? b[1] : 0
        let cmp: i32 = JSONNumber.compareMagnitudes(m1, a[2], m2, b[2])
        a[0] == 1 ? (0 - cmp) : cmp
    }
}

test "JSONNumber exact decimal equality & ordering including >18-digit and huge-exponent numbers" {
    expect(JSONNumber.equals(b"1", aStart: 0, aEnd: 1, b"1.00", bStart: 0, bEnd: 4))
    expect(JSONNumber.equals(b"1", aStart: 0, aEnd: 1, b"1e0", bStart: 0, bEnd: 3))
    expect(JSONNumber.equals(b"-0.0e5", aStart: 0, aEnd: 6, b"0", bStart: 0, bEnd: 1))
    expect(JSONNumber.compare(b"-2.5", aStart: 0, aEnd: 4, b"0", bStart: 0, bEnd: 1) == -1)
    expect(JSONNumber.compare(b"0.01", aStart: 0, aEnd: 4, b"1e2", bStart: 0, bEnd: 3) == -1)
    let big1: Span<u8> = "1e1000000"
    let big2: Span<u8> = "1e1000001"
    expect(!JSONNumber.equals(big1, aStart: 0, aEnd: big1.count, big2, bStart: 0, bEnd: big2.count))
    expect(JSONNumber.compare(big1, aStart: 0, aEnd: big1.count, big2, bStart: 0, bEnd: big2.count) == -1)
    expect(JSONNumber.equals(b"10e1000000", aStart: 0, aEnd: 10, big2, bStart: 0, bEnd: big2.count))
    let eps: Span<u8> = "1.0000000000000000001"
    expect(JSONNumber.compare(eps, aStart: 0, aEnd: eps.count, b"1", bStart: 0, bEnd: 1) == 1)
    expect(JSONNumber.compare(b"1", aStart: 0, aEnd: 1, eps, bStart: 0, bEnd: eps.count) == -1)
    expect(!JSONNumber.equals(eps, aStart: 0, aEnd: eps.count, b"1", bStart: 0, bEnd: 1))
    let eqZeroTrail: Span<u8> = "1.0000000000000000000000"
    expect(JSONNumber.compare(eqZeroTrail, aStart: 0, aEnd: eqZeroTrail.count, b"1", bStart: 0, bEnd: 1) == 0)
    expect(JSONNumber.equals(eqZeroTrail, aStart: 0, aEnd: eqZeroTrail.count, b"1", bStart: 0, bEnd: 1))
    expect(JSONNumber.compare(b"1000000000000000002", aStart: 0, aEnd: 19, b"1000000000000000001", bStart: 0, bEnd: 19) == 1)
    expect(JSONNumber.compare(b"-1.0000000000000000001", aStart: 0, aEnd: 22, b"-1", bStart: 0, bEnd: 2) == -1)
}

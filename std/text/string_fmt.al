/// Zero-allocation scalar formatting & JSON escaping helpers for [[String]] (`t845`).
///
/// Pure `proven mod` (`no_alloc`, `no_recursion`) formatting primitives writing into caller-provided stack `Span<u8>`.
///
/// ```al
/// var buf = Span<u8>(stack: 32)
/// let n: usize = StringFmt.formatFixed(-12.345, decimals: 2, &buf)
/// expect(n == 6 && buf[0] == '-' && buf[1] == '1' && buf[5] == '5')
/// ```
proven mod al.std.text.string_fmt

/// Pure zero-alloc numeric formatting and RFC 8259 byte-escaping helpers backing [[String]].
pub struct StringFmt: Sendable {
    /// Formats `value` in base-10 into `out[0..24)`, returning bytes written (`1..20`).
    pub static fun formatU64(_ value: u64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 24; ensures result <= 20 } {
        if value == 0 {
            out[0] = '0'
            return 1
        }
        var digits = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = value
        while v > 0 && n < 20 limit 20 {
            digits[n] = '0' +% ((v % 10) as u8)
            v = v / 10
            n +%= 1
        }
        for i in 0..n { out[i] = digits[n - 1 - i] }
        n
    }

    /// Formats signed `i64` (including `i64.min`) in base-10 into `out[0..24)`, returning bytes written (`1..21`).
    pub static fun formatI64(_ value: i64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 24; ensures result <= 21 } {
        if value >= 0 {
            return StringFmt.formatU64(value as u64, &out)
        }
        var tmp = Span<u8>(stack: 24)
        let mag: u64 = 0 -% (value as u64)
        let n: usize = StringFmt.formatU64(mag, &tmp)
        out[0] = '-'
        for i in 0..n { out[1 +% i] = tmp[i] }
        1 +% n
    }

    /// Formats `value` to `decimals` fixed decimal places (`0..6`, clamped) into `out[0..32)`, returning bytes written.
    pub static fun formatFixed(_ value: f64, decimals: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 32; ensures result <= 32 } {
        let d: u32 = decimals <= 6 ? decimals : 6
        var pos: usize = 0
        var v: f64 = value
        if v < 0.0 {
            out[0] = '-'
            pos = 1
            v = 0.0 - v
        }
        var scale: u64 = 1
        for _ in 0..(d as usize) { scale *%= 10 }
        let scaled = ((v * (scale as f64)) + 0.5) as u64
        var intBuf = Span<u8>(stack: 24)
        let intN: usize = StringFmt.formatU64(scaled / scale, &intBuf)
        for i in 0..intN {
            if pos < out.count {
                out[pos] = intBuf[i]
                pos +%= 1
            }
        }
        if d == 0 || pos >= out.count { return pos }
        out[pos] = '.'
        pos +%= 1
        var frac: u64 = scaled % scale
        var div: u64 = scale / 10
        for _ in 0..(d as usize) {
            if div == 0 || pos >= out.count { break }
            out[pos] = '0' +% ((frac / div) as u8)
            pos +%= 1
            frac = frac % div
            div = div / 10
        }
        pos
    }

    /// Writes the RFC 8259 JSON-escaped form of `b` into `out[0..2)`, returning `1` or `2`.
    pub static fun escapeJsonByte(_ b: u8, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 2; ensures result >= 1 && result <= 2 } {
        if b == '"' || b == '\\' {
            out[0] = '\\'
            out[1] = b
            return 2
        }
        if b == '\n' {
            out[0] = '\\'
            out[1] = 'n'
            return 2
        }
        if b == '\r' {
            out[0] = '\\'
            out[1] = 'r'
            return 2
        }
        if b == '\t' {
            out[0] = '\\'
            out[1] = 't'
            return 2
        }
        out[0] = b
        1
    }
}

test "StringFmt formats u64, i64.min, u64.max, fixed decimals & JSON escapes cleanly" {
    var b = Span<u8>(stack: 32)
    let n0: usize = StringFmt.formatU64(0, &b)
    expect(n0 == 1 && b[0] == '0')
    let nMin: usize = StringFmt.formatI64(-9_223_372_036_854_775_807 - 1, &b)
    expect(nMin == 20 && b[0] == '-' && b[1] == '9' && b[19] == '8')
    let nMax: usize = StringFmt.formatU64(18_446_744_073_709_551_615, &b)
    expect(nMax == 20 && b[0] == '1' && b[19] == '5')
    let nf: usize = StringFmt.formatFixed(3.14159, decimals: 4, &b)
    expect(nf == 6 && b[0] == '3' && b[1] == '.' && b[5] == '6')
    let ne: usize = StringFmt.escapeJsonByte('\n', &b)
    expect(ne == 2 && b[0] == '\\' && b[1] == 'n')
}

/// Zero-allocation overflow-checked ASCII decimal and hexadecimal number parsing (`proven mod`, `no_alloc`).
///
/// Canonical parser replacing hand-rolled `'0'..'9'` and hex loops across `std/` and `compiler/`:
/// properly parses signed negative numbers (including `i64.min`), rejects trailing garbage or overflow,
/// and detects `>128`-bit hex truncation instead of silently dropping high bits.
///
/// ```al
/// let p: ParsedI64 = AsciiNum.parseI64Checked(b"-42", start: 0, end: 3)
/// expect(p.valid && p.value == -42)
/// ```
proven mod al.std.text.ascii_num

use al.std.core.ops
use al.std.text.text_stream

/// Result of parsing an unsigned 64-bit decimal or hexadecimal literal.
pub struct ParsedU64: Equatable, Hashable, Sendable {
    /// Parsed value when `valid == true` (`0` otherwise).
    pub let value: u64
    /// `true` iff `[start, end)` contained at least one digit with zero overflow and zero invalid chars.
    pub let valid: bool
    /// `true` iff the literal syntax was valid but exceeded `u64.max`.
    pub let overflowed: bool
}

/// Result of parsing a signed 64-bit decimal literal (supports optional leading `'-'` / `'+'` and exact `i64.min`).
pub struct ParsedI64: Equatable, Hashable, Sendable {
    /// Parsed value when `valid == true` (`0` otherwise).
    pub let value: i64
    /// `true` iff `[start, end)` was a valid `i64` literal without overflow.
    pub let valid: bool
    /// `true` iff the literal syntax was valid but exceeded `[i64.min, i64.max]`.
    pub let overflowed: bool
}

/// Result of parsing a finite decimal IEEE-754 `f64` literal (supports `-0.0`, fractional & `e`/`E` exponents).
pub struct ParsedF64: Equatable, Sendable {
    /// Parsed value when `valid == true` (`0.0` otherwise).
    pub let value: f64
    /// `true` iff `[start, end)` was a valid finite decimal float literal without overflow or trailing garbage.
    pub let valid: bool
    /// `true` iff the literal syntax was valid but magnitude overflowed IEEE-754 `f64` (`> 1.7976931348623157e308`).
    pub let overflowed: bool
}

/// Canonical overflow-checked ASCII decimal, hex, and `f64` parsers (`proven`, `no_alloc`, `no_recursion`).
pub struct AsciiNum: Sendable {
    /// Parses an unsigned decimal integer across `src[start..end)`. Fails closed on empty slice, non-digit, or `> u64.max`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun parseU64Checked(_ src: Span<u8>, start: usize, end: usize) -> ParsedU64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000
    } {
        if start >= end {
            return ParsedU64(value: 0, valid: false, overflowed: false)
        }
        var acc: u64 = 0
        var ovf: bool = false
        let maxDiv10: u64 = 1_844_674_407_370_955_161
        for i in start..end {
            let c: u8 = src[i]
            if c < '0' || c > '9' {
                return ParsedU64(value: 0, valid: false, overflowed: false)
            }
            let d = (c -% '0') as u64
            if acc > maxDiv10 || (acc == maxDiv10 && d > 5) {
                ovf = true
            } else {
                acc = acc *% 10 +% d
            }
        }
        if ovf {
            return ParsedU64(value: 0, valid: false, overflowed: true)
        }
        ParsedU64(value: acc, valid: true, overflowed: false)
    }

    /// Parses a signed 64-bit decimal integer across `src[start..end)` (supports leading `'-'`/`'+'` and `i64.min`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun parseI64Checked(_ src: Span<u8>, start: usize, end: usize) -> ParsedI64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000
    } {
        if start >= end {
            return ParsedI64(value: 0, valid: false, overflowed: false)
        }
        var neg: bool = false
        var pos: usize = start
        if src[pos] == '-' {
            neg = true
            pos +%= 1
        } else if src[pos] == '+' {
            pos +%= 1
        }
        let mag: ParsedU64 = AsciiNum.parseU64Checked(src, start: pos, end: end)
        if !mag.valid {
            return ParsedI64(value: 0, valid: false, overflowed: mag.overflowed)
        }
        if neg {
            if mag.value > 0x8000_0000_0000_0000 {
                return ParsedI64(value: 0, valid: false, overflowed: true)
            }
            return ParsedI64(value: (0 -% mag.value) as i64, valid: true, overflowed: false)
        }
        if mag.value > 0x7FFF_FFFF_FFFF_FFFF {
            return ParsedI64(value: 0, valid: false, overflowed: true)
        }
        ParsedI64(value: mag.value as i64, valid: true, overflowed: false)
    }

    /// Decodes one ASCII hex nibble (`0..15`), returning `255` on any non-hex byte.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hexNibble(_ c: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15 || result == 255
    } {
        if c >= '0' && c <= '9' {
            return c -% '0'
        }
        if c >= 'a' && c <= 'f' {
            return 10 +% (c -% 'a')
        }
        if c >= 'A' && c <= 'F' {
            return 10 +% (c -% 'A')
        }
        255
    }

    /// Parses an unsigned hexadecimal integer across `src[start..end)` into `u64` (fails closed on overflow or bad digit).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun parseHexU64Checked(_ src: Span<u8>, start: usize, end: usize) -> ParsedU64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000
    } {
        if start >= end {
            return ParsedU64(value: 0, valid: false, overflowed: false)
        }
        var acc: u64 = 0
        var ovf: bool = false
        for i in start..end {
            let nib: u8 = AsciiNum.hexNibble(src[i])
            if nib == 255 {
                return ParsedU64(value: 0, valid: false, overflowed: false)
            }
            if (acc >> 60) != 0 {
                ovf = true
            } else {
                acc = (acc << 4) | (nib as u64)
            }
        }
        if ovf {
            return ParsedU64(value: 0, valid: false, overflowed: true)
        }
        ParsedU64(value: acc, valid: true, overflowed: false)
    }

    private static fun parseExpPart(_ src: Span<u8>, start: usize, end: usize, okOut: inout Span<u8>) -> i64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && okOut.count >= 1
    } {
        var p: usize = start
        var neg = false
        if p < end && (src[p] == '-' || src[p] == '+') {
            neg = src[p] == '-'
            p +%= 1
        }
        if p >= end {
            okOut[0] = 0
            return 0
        }
        var e: i64 = 0
        for i in p..end {
            let c: u8 = src[i]
            if c < '0' || c > '9' {
                okOut[0] = 0
                return 0
            }
            if e < 10_000 { e = e *% 10 +% ((c -% '0') as i64) }
        }
        okOut[0] = 1
        neg ? (0 -% e) : e
    }

    private static fun pow10Hi(bit: u32) -> f64
    spec { effects no_alloc, no_recursion } {
        switch bit {
            case 0 { 1.0e1 }
            case 1 { 1.0e2 }
            case 2 { 1.0e4 }
            case 3 { 1.0e8 }
            case 4 { 1.0e16 }
            case 5 { Math.bitsToF64(0x4693_B8B5_B505_6E17) }
            case 6 { Math.bitsToF64(0x4D38_4F03_E93F_F9F5) }
            case 7 { Math.bitsToF64(0x5A82_7748_F930_1D32) }
            default { Math.bitsToF64(0x7515_4FDD_7F73_BF3C) }
        }
    }

    private static fun pow10Lo(bit: u32) -> f64
    spec { effects no_alloc, no_recursion } {
        switch bit {
            case 5 { -5.36616220439347200e15 }
            case 6 { -2.13204190094543956e47 }
            case 7 { -7.51744869165182036e111 }
            case 8 { -3.01276599001405422e239 }
            default { 0.0 }
        }
    }

    private static fun ddMul(ah: f64, al: f64, bh: f64, bl: f64, out: inout Span<f64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        let ph: f64 = ah * bh
        let pl: f64 = Math.fma64(ah, bh, 0.0 - ph) + ah * bl + al * bh
        let sh: f64 = ph + pl
        out[0] = sh
        out[1] = (ph - sh) + pl
    }

    private static fun ddDiv(ah: f64, al: f64, bh: f64, bl: f64, out: inout Span<f64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        let qh: f64 = ah / bh
        let rh: f64 = Math.fma64(0.0 - qh, bh, ah) + al - qh * bl
        let ql: f64 = rh / bh
        let sh: f64 = qh + ql
        out[0] = sh
        out[1] = (qh - sh) + ql
    }

    private static fun pow10Dd(k: i64, out: inout Span<f64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        out[0] = 1.0
        out[1] = 0.0
        for b in 0..9 {
            if ((k >> (b as i64)) & 1) != 0 {
                AsciiNum.ddMul(ah: out[0], al: out[1], bh: AsciiNum.pow10Hi(b as u32), bl: AsciiNum.pow10Lo(b as u32), &out)
            }
        }
    }

    /// 106-bit double-double power-of-10 scaling with `2^±512` domain shift & sticky-bit tie-breaking (`F-13`) so `DBL_MAX`,
    /// subnormals (`5e-324`), and >19-digit halfway ties (`9007199254740993.0001`) round accurately to IEEE-754 `f64`.
    private static fun scaleF64Pow10(mant: u64, exp10: i64, sticky: bool) -> f64
    spec { effects no_alloc, no_recursion } {
        let hiPart: f64 = ((mant >> 32) as f64) * 4_294_967_296.0
        let loPart = (mant & 0xFFFF_FFFF) as f64
        let mHi: f64 = hiPart + loPart
        let mLo: f64 = ((hiPart - mHi) + loPart) + (sticky ? 0.25 : 0.0)
        if mant == 0 || exp10 == 0 { return mHi + mLo }
        if exp10 > 340 { return Math.bitsToF64(0x7FF0_0000_0000_0000) }
        if exp10 < -350 { return 0.0 }
        let rem: i64 = exp10 > 0 ? exp10 : (0 -% exp10)
        var p = Span<f64>(stack: 2)
        var x = Span<f64>(stack: 2)
        let twoM512: f64 = Math.bitsToF64(0x1FF0_0000_0000_0000)
        let twoP512: f64 = Math.bitsToF64(0x5FF0_0000_0000_0000)
        if exp10 > 0 {
            if rem > 256 {
                AsciiNum.pow10Dd(k: rem -% 256, &p)
                AsciiNum.ddMul(ah: mHi * twoM512, al: mLo * twoM512, bh: p[0], bl: p[1], &x)
                AsciiNum.ddMul(ah: x[0], al: x[1], bh: AsciiNum.pow10Hi(8), bl: AsciiNum.pow10Lo(8), &x)
                return (x[0] + x[1]) * twoP512
            }
            AsciiNum.pow10Dd(k: rem, &p)
            AsciiNum.ddMul(ah: mHi, al: mLo, bh: p[0], bl: p[1], &x)
            return x[0] + x[1]
        }
        if rem > 256 {
            AsciiNum.pow10Dd(k: rem -% 256, &p)
            AsciiNum.ddDiv(ah: mHi * twoP512, al: mLo * twoP512, bh: p[0], bl: p[1], &x)
            AsciiNum.ddDiv(ah: x[0], al: x[1], bh: AsciiNum.pow10Hi(8), bl: AsciiNum.pow10Lo(8), &x)
            return (x[0] + x[1]) * twoM512
        }
        AsciiNum.pow10Dd(k: rem, &p)
        AsciiNum.ddDiv(ah: mHi, al: mLo, bh: p[0], bl: p[1], &x)
        x[0] + x[1]
    }

    private static fun pushMantDigit(c: u8, seenDot: bool, mantIn: u64, sigIn: inout Span<usize>, st: inout Span<i64>) -> u64
    spec { effects no_alloc, no_recursion; requires sigIn.count >= 1 && st.count >= 5 } {
        st[1] +%= 1
        if sigIn[0] < 19 {
            let next: u64 = mantIn *% 10 +% ((c -% '0') as u64)
            if next != 0 { sigIn[0] +%= 1 }
            if seenDot { st[0] -%= 1 }
            return next
        }
        if c != '0' { st[4] = 1 }
        if !seenDot { st[0] +%= 1 }
        mantIn
    }

    private static fun scanF64Mantissa(_ src: Span<u8>, start: usize, end: usize, st: inout Span<i64>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && st.count >= 5
    } {
        // st[0]=exp10, st[1]=digitsSeen, st[2]=badSyntax, st[3]=expPos (0 if none), st[4]=stickyNonZero
        var mant: u64 = 0
        var sig = Span<usize>(stack: 1)
        var seenDot = false
        for i in start..end {
            let c: u8 = src[i]
            if c == 'e' || c == 'E' { st[3] = (i +% 1) as i64
                return mant }
            if c == '.' { if seenDot { st[2] = 1
                return 0 }
                seenDot = true }
            else if c >= '0' && c <= '9' { mant = AsciiNum.pushMantDigit(c: c, seenDot: seenDot, mantIn: mant, &sig, &st) }
            else { st[2] = 1
                return 0 }
        }
        mant
    }

    /// Parses a finite decimal `f64` across `src[start..end)` (`[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?`).
    /// Preserves `-0.0` sign bit; fails closed on `NaN`/`Inf` strings, overflow, empty slice, or trailing garbage.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun parseF64Checked(_ src: Span<u8>, start: usize, end: usize) -> ParsedF64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000
    } {
        if start >= end { return ParsedF64(value: 0.0, valid: false, overflowed: false) }
        var pos: usize = start
        var neg = false
        if src[pos] == '-' { neg = true
            pos +%= 1 }
        else if src[pos] == '+' { pos +%= 1 }
        if pos >= end { return ParsedF64(value: 0.0, valid: false, overflowed: false) }
        var st = Span<i64>(stack: 5)
        let mant: u64 = AsciiNum.scanF64Mantissa(src, start: pos, end: end, &st)
        if st[2] != 0 || st[1] == 0 { return ParsedF64(value: 0.0, valid: false, overflowed: false) }
        if st[3] > 0 {
            var okE = Span<u8>(stack: 1)
            st[0] +%= AsciiNum.parseExpPart(src, start: st[3] as usize, end: end, &okE)
            if okE[0] == 0 { return ParsedF64(value: 0.0, valid: false, overflowed: false) }
        }
        let mag: f64 = AsciiNum.scaleF64Pow10(mant: mant, exp10: st[0], sticky: st[4] != 0)
        if (mag - mag) != 0.0 { return ParsedF64(value: 0.0, valid: false, overflowed: true) }
        let signed: f64 = neg ? Math.bitsToF64(Math.f64ToBits(mag) | 0x8000_0000_0000_0000) : mag
        ParsedF64(value: signed, valid: true, overflowed: false)
    }

    /// Streams unsigned decimal `v` into any `inout some TextOutputStream` (`TextSpanSink` 0-alloc or `String`).
    pub static fun writeU64(to stream: inout some TextOutputStream, _ v: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeU64(to: &stream, v)
    }

    /// Streams signed decimal `v` (including exact `i64.min`) into any `inout some TextOutputStream` (`no_alloc`).
    pub static fun writeI64(to stream: inout some TextOutputStream, _ v: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeI64(to: &stream, v)
    }

    /// Streams lowercase hexadecimal `v` into any `inout some TextOutputStream` (`no_alloc`).
    pub static fun writeHex64(to stream: inout some TextOutputStream, _ v: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeHex(to: &stream, v)
    }

    /// Ergonomic buffer-free `u64` decimal parser returning `nil` on empty, malformed, or `> u64.max` input.
    pub static fun parseU64Value(_ s: Span<u8>) -> u64?
    spec { effects no_alloc, no_recursion; requires s.count <= 1_000_000 } {
        let p: ParsedU64 = AsciiNum.parseU64Checked(s, start: 0, end: s.count)
        p.valid ? p.value : nil
    }

    /// Ergonomic buffer-free `i64` decimal parser (incl. `i64.min`/`i64.max`) returning `nil` on empty, malformed, or overflow.
    pub static fun parseI64Value(_ s: Span<u8>) -> i64?
    spec { effects no_alloc, no_recursion; requires s.count <= 1_000_000 } {
        let p: ParsedI64 = AsciiNum.parseI64Checked(s, start: 0, end: s.count)
        p.valid ? p.value : nil
    }
}

#assert(reflect.sizeOf(ParsedU64) == 24)
#assert(reflect.alignOf(ParsedU64) == 8)
#assert(reflect.hasField(ParsedU64, "value"))
#assert(reflect.hasField(ParsedU64, "valid"))
#assert(reflect.hasField(ParsedU64, "overflowed"))
#assert(reflect.isValueType(ParsedU64))
#assert(reflect.sizeOf(ParsedI64) == 24)
#assert(reflect.alignOf(ParsedI64) == 8)
#assert(reflect.hasField(ParsedI64, "value"))
#assert(reflect.isValueType(ParsedI64))

suite "al.std.text.ascii_num — Overflow-Checked Decimal & Hex Parsing" {
    test "parseU64Checked handles 0, u64.max, overflow, and invalid syntax" {
        let z: ParsedU64 = AsciiNum.parseU64Checked(b"0", start: 0, end: 1)
        let m: ParsedU64 = AsciiNum.parseU64Checked(b"18446744073709551615", start: 0, end: 20)
        let o: ParsedU64 = AsciiNum.parseU64Checked(b"18446744073709551616", start: 0, end: 20)
        let b: ParsedU64 = AsciiNum.parseU64Checked(b"12a4", start: 0, end: 4)
        expect(z.valid && z.value == 0 && !z.overflowed)
        expect(m.valid && m.value == 0xFFFF_FFFF_FFFF_FFFF && !m.overflowed)
        expect(!o.valid && o.overflowed)
        expect(!b.valid && !b.overflowed)
    }

    test "parseI64Checked handles negative literals, i64.min, i64.max, and overflow" {
        let neg1: ParsedI64 = AsciiNum.parseI64Checked(b"-1", start: 0, end: 2)
        let minI: ParsedI64 = AsciiNum.parseI64Checked(b"-9223372036854775808", start: 0, end: 20)
        let minOvf: ParsedI64 = AsciiNum.parseI64Checked(b"-9223372036854775809", start: 0, end: 20)
        let maxI: ParsedI64 = AsciiNum.parseI64Checked(b"9223372036854775807", start: 0, end: 19)
        let maxOvf: ParsedI64 = AsciiNum.parseI64Checked(b"9223372036854775808", start: 0, end: 19)
        expect(neg1.valid && neg1.value == -1)
        expect(minI.valid && minI.value == (-9_223_372_036_854_775_807 -% 1))
        expect(!minOvf.valid && minOvf.overflowed)
        expect(maxI.valid && maxI.value == 9_223_372_036_854_775_807)
        expect(!maxOvf.valid && maxOvf.overflowed)
    }

    test "parseHexU64Checked handles mixed case, u64.max, and >64-bit overflow" {
        let ok: ParsedU64 = AsciiNum.parseHexU64Checked(b"DeAdBeEf01234567", start: 0, end: 16)
        let ov: ParsedU64 = AsciiNum.parseHexU64Checked(b"10000000000000000", start: 0, end: 17)
        expect(ok.valid && ok.value == 0xDEAD_BEEF_0123_4567)
        expect(!ov.valid && ov.overflowed)
    }
}

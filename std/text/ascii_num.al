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

/// Canonical overflow-checked ASCII decimal and hex parsers (`proven`, `no_alloc`, `no_recursion`).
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

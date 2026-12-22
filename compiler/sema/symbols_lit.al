/// Pure-`al` Stage-1 Default-Parameter Literal Packing Helpers (`proven`).
///
/// Extracted from `SemaMeta` (`compiler.sema.symbols_meta`) so radix/integer/scientific-float
/// default-argument packing lives cleanly apart from symbol-table hashing and type resolution.
proven mod compiler.sema.symbols_lit

use compiler.parser.cursor

/// Stateless integer and scientific-float literal parsers for compact symbol-table default values.
pub struct SemaLit {
    /// Returns the numeric value (`0..15`) of an ASCII hex digit, or `99` if invalid.
    pub static fun hexDigit(_ ch: u8) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if ch >= 48 && ch <= 57 {
            return (ch -% 48) as u64
        }
        if ch >= 65 && ch <= 70 {
            return (ch -% 55) as u64
        }
        (ch >= 97 && ch <= 102) ? ((ch -% 87) as u64) : 99
    }

    /// Detects the radix (`2`, `8`, `10`, or `16`) of an integer literal starting at `src[off..]`.
    pub static fun intRadix(_ src: Span<u8>, off: usize, len: usize) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if len < 2 || off +% 1 >= src.count || src[off] != 48 {
            return 10
        }
        let pfx: u8 = src[off +% 1]
        if pfx == 120 || pfx == 88 {
            return 16
        }
        if pfx == 98 || pfx == 66 {
            return 2
        }
        (pfx == 111 || pfx == 79) ? 8 : 10
    }

    /// Parses a `<= 32`-bit unsigned integer literal token, returning `0x2_0000_0000` on overflow or syntax error.
    pub static fun parseIntValChecked(_ src: Span<u8>, _ tok: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count {
            return 0x2_0000_0000
        }
        let radix: u64 = SemaLit.intRadix(src, off: off, len: len)
        let start: usize = radix != 10 ? 2 : 0
        var v: u64 = 0
        for i in start..len {
            let ch: u8 = src[off +% i]
            if ch == 95 {
                continue
            }
            let d: u64 = SemaLit.hexDigit(ch)
            if d >= radix {
                return 0x2_0000_0000
            }
            v = v *% radix +% d
            if v > 0xFFFF_FFFF {
                return 0x2_0000_0000
            }
        }
        v
    }

    /// Packs a validated signed or unsigned 32-bit default integer value with bit 32 set, or `0` on range failure.
    pub static fun packIntDefault(_ src: Span<u8>, _ tok: u64, isNeg: bool, isSignedParam: bool) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let v: u64 = SemaLit.parseIntValChecked(src, tok)
        if v > 0xFFFF_FFFF {
            return 0
        }
        if isSignedParam {
            if !isNeg {
                return v <= 0x7FFF_FFFF ? (v | 0x1_0000_0000) : 0
            }
            return v <= 0x8000_0000 ? (((0 -% v) & 0xFFFF_FFFF) | 0x1_0000_0000) : 0
        }
        (!isNeg && v <= 0xFFFF_FFFF) ? (v | 0x1_0000_0000) : 0
    }

    /// Parses a scientific exponent suffix `[+-]?[0-9_]+` in `src[from..end)`, returning `999` if invalid or out of range.
    pub static fun parseSciExp(_ src: Span<u8>, from: usize, end: usize) -> i64
    spec {
        effects no_alloc, no_recursion
    } {
        if end > src.count || from >= end {
            return 999
        }
        var idx: usize = from
        var neg = false
        let first: u8 = src[idx]
        if first == 43 || first == 45 {
            neg = first == 45
            idx +%= 1
        }
        if idx >= end {
            return 999
        }
        var e: i64 = 0
        for i in idx..end {
            let ch: u8 = src[i]
            if ch == 95 {
                continue
            }
            if ch < 48 || ch > 57 {
                return 999
            }
            e = e *% 10 +% ((ch -% 48) as i64)
            if e > 30 {
                return 999
            }
        }
        neg ? (0 -% e) : e
    }

    /// Normalizes a decimal float `(mantIn, expIn, isNeg)` into the compact 33-bit default-parameter representation.
    pub static fun finishPackedFloat(mantIn: u64, expIn: i64, isNeg: bool) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if mantIn == 0 {
            return 0x1_0000_0000
        }
        var mant: u64 = mantIn
        var exp10: i64 = expIn
        for (mant % 10) == 0 && exp10 < 9 limit 16 {
            mant = mant / 10
            exp10 +%= 1
        }
        if exp10 < -9 || exp10 > 9 {
            return 0
        }
        let sm: u64 = isNeg ? ((0 -% mant) & 0x00FF_FFFF) : (mant & 0x00FF_FFFF)
        ((sm << 8) | ((exp10 as u64) & 0xFF)) | 0x1_0000_0000
    }
}

test "SemaLit parses radices, packs signed/unsigned defaults, and normalizes floats" {
    let s: Span<u8> = "0xFF 42 -7"
    let tHex: u64 = ((26 as u64) << 56) | ((4 as u64) << 32) | 0
    let tDec: u64 = ((26 as u64) << 56) | ((2 as u64) << 32) | 5
    expect(SemaLit.parseIntValChecked(s, tHex) == 255)
    expect(SemaLit.packIntDefault(s, tDec, isNeg: false, isSignedParam: false) == (42 | 0x1_0000_0000))
    expect(SemaLit.packIntDefault(s, tDec, isNeg: true, isSignedParam: false) == 0)
    expect(SemaLit.parseSciExp(s, from: 7, end: 10) == 999)
    expect(SemaLit.finishPackedFloat(mantIn: 1200, expIn: -2, isNeg: false) == ((12 << 8) | 0x1_0000_0000))
}

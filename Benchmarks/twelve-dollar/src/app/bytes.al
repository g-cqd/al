/// Small zero-allocation byte-buffer helpers shared by the app layer (`proven`).
proven mod src.app.bytes

use al.std.core.bytes

/// Bounds-contracted byte helpers complementing `al.std.core.bytes.Bytes` (`proven`, `no_alloc`, `no_recursion`).
pub struct AppBytes {
    /// `buf[off..off+len) == lit` (exact).
    pub static fun equals(_ buf: Span<u8>, off: usize, len: usize, _ lit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        Bytes.equals(buf, at: off, len: len, lit)
    }

    /// `buf[off..off+len)` starts with `lit`.
    pub static fun hasPrefix(_ buf: Span<u8>, off: usize, len: usize, _ lit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        Bytes.hasPrefix(buf, at: off, len: len, lit)
    }

    /// Appends `lit` at `pos`; returns the new cursor (or `pos` unchanged if it would overflow).
    pub static fun put(out: inout Span<u8>, at pos: usize, _ lit: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        Bytes.put(&out, at: pos, lit)
    }

    /// Appends the decimal rendering of `v` at `pos`.
    pub static fun putInt(out: inout Span<u8>, at pos: usize, _ v: i64) -> usize
    spec { effects no_alloc, no_recursion } {
        if pos > out.count || out.count - pos < 21 {
            return pos
        }
        var p: usize = pos
        var x: u64 = 0
        if v < 0 {
            out[p] = 45
            p = p +% 1
            x = ((0 - (v +% 1)) as u64) +% 1
        } else {
            x = v as u64
        }
        Bytes.putDecimal(&out, at: p, x)
    }

    /// Parses `buf[off..off+len)` as a positive decimal integer (`1..=i64.max`).
    /// Returns `-1` if invalid/zero, and `9_223_372_036_854_775_807` on overflow.
    pub static fun parsePositive(_ buf: Span<u8>, off: usize, len: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        if len == 0 || off > buf.count || len > buf.count - off {
            return -1
        }
        var v: i64 = 0
        var overflow = false
        for i in 0..len {
            let c: u8 = buf[off +% i]
            if c < 48 || c > 57 {
                return -1
            }
            if !overflow {
                if v > 922_337_203_685_477_580 {
                    overflow = true
                } else {
                    let d = (c - 48) as i64
                    if v * 10 > 9_223_372_036_854_775_807 - d {
                        overflow = true
                    } else {
                        v = v * 10 + d
                    }
                }
            }
        }
        if overflow {
            return 9_223_372_036_854_775_807
        }
        v > 0 ? v : -1
    }

    /// ASCII lowercase of one byte.
    pub static fun lower(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        (b >= 65 && b <= 90) ? (b +% 32) : b
    }

    /// Case-insensitive equality of `buf[off..off+len)` against a lowercase literal.
    pub static fun equalsIgnoreCase(_ buf: Span<u8>, off: usize, len: usize, _ lowerLit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if len != lowerLit.count || off > buf.count || len > buf.count - off {
            return false
        }
        for i in 0..len {
            if AppBytes.lower(buf[off +% i]) != lowerLit[i] {
                return false
            }
        }
        true
    }
}

test "AppBytes parses positive ints, formats signed ints, and compares ASCII case-insensitively" {
    var out = Span<u8>(stack: 32)
    let n1: usize = AppBytes.putInt(&out, at: 0, -42)
    let n2: usize = AppBytes.putInt(&out, at: n1, 12345)
    expect(AppBytes.equals(out, off: 0, len: n2, b"-4212345"))
    expect(AppBytes.parsePositive(b"250000", off: 0, len: 6) == 250_000)
    expect(AppBytes.parsePositive(b"0", off: 0, len: 1) == -1)
    expect(AppBytes.parsePositive(b"99999999999999999999", off: 0, len: 20) == 9_223_372_036_854_775_807)
    expect(AppBytes.equalsIgnoreCase(b"Authorization", off: 0, len: 13, b"authorization"))
}

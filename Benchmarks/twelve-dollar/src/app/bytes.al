safe mod src.app.bytes

/// Small byte-buffer helpers shared by the app layer (all runtime-checked, `draft`).
pub struct AppBytes {
    /// `buf[off..off+len) == lit` (exact).
    pub static fun equals(_ buf: Span<u8>, off: usize, len: usize, _ lit: Span<u8>) -> bool {
        if len != lit.count {
            return false
        }
        if off + len > buf.count {
            return false
        }
        for i in 0..len {
            if buf[off + i] != lit[i] {
                return false
            }
        }
        true
    }

    /// `buf[off..off+len)` starts with `lit`.
    pub static fun hasPrefix(_ buf: Span<u8>, off: usize, len: usize, _ lit: Span<u8>) -> bool {
        if len < lit.count {
            return false
        }
        if off + lit.count > buf.count {
            return false
        }
        for i in 0..lit.count {
            if buf[off + i] != lit[i] {
                return false
            }
        }
        true
    }

    /// Appends `lit` at `pos`; returns the new cursor (or `pos` unchanged if it would overflow).
    pub static fun put(out: inout Span<u8>, at pos: usize, _ lit: Span<u8>) -> usize {
        if pos + lit.count > out.count {
            return pos
        }
        for i in 0..lit.count {
            out[pos + i] = lit[i]
        }
        pos + lit.count
    }

    /// Appends the decimal rendering of `v` at `pos`.
    pub static fun putInt(out: inout Span<u8>, at pos: usize, _ v: i64) -> usize {
        if pos + 21 > out.count {
            return pos
        }
        var p: usize = pos
        var x: u64 = 0
        if v < 0 {
            out[p] = 45
            p = p + 1
            x = (0 - (v + 1)) as u64 + 1
        } else {
            x = v as u64
        }
        if x == 0 {
            out[p] = 48
            return p + 1
        }
        var digits: usize = 0
        var t: u64 = x
        for t > 0 limit 20 {
            digits = digits + 1
            t = t / 10
        }
        var q: usize = p + digits
        var y: u64 = x
        for y > 0 limit 20 {
            q = q - 1
            out[q] = (48 + (y % 10)) as u8
            y = y / 10
        }
        p + digits
    }

    /// Parses `buf[off..off+len)` as a positive decimal integer. Returns `-1` if not one (empty, sign, dot, junk, zero)
    /// and `9_223_372_036_854_775_807` on overflow.
    pub static fun parsePositive(_ buf: Span<u8>, off: usize, len: usize) -> i64 {
        if len == 0 {
            return -1
        }
        var v: i64 = 0
        var overflow = false
        for i in 0..len {
            let c: u8 = buf[off + i]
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
                    }
                    else {
                        v = v * 10 + d
                    }
                }
            }
        }
        if overflow {
            return 9_223_372_036_854_775_807
        }
        if v <= 0 {
            return -1
        }
        v
    }

    /// ASCII lowercase of one byte.
    pub static fun lower(_ b: u8) -> u8 {
        if b >= 65 && b <= 90 {
            return b + 32
        }
        b
    }

    /// Case-insensitive equality of `buf[off..off+len)` against a lowercase literal.
    pub static fun equalsIgnoreCase(_ buf: Span<u8>, off: usize, len: usize, _ lowerLit: Span<u8>) -> bool {
        if len != lowerLit.count {
            return false
        }
        if off + len > buf.count {
            return false
        }
        for i in 0..len {
            if AppBytes.lower(buf[off + i]) != lowerLit[i] {
                return false
            }
        }
        true
    }
}

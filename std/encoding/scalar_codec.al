/// Shared zero-allocation scalar codecs, typed `CodingError`, and borrowed `CodingSlice` (`proven`, `no_alloc`).
///
/// Foundation for Swift-style `Codable`/`Encodable`/`Decodable` fast paths across JSON, TOML, YAML, and Protobuf.
///
/// ```al
/// let raw: Span<u8> = b"-42"
/// expect((ScalarCodec.parseI64(raw, start: 0, end: raw.count) ?? 0) == -42)
/// ```
proven mod al.std.encoding.scalar_codec

use al.std.core.bytes
use al.std.core.protocols
use al.std.text.substring

/// Typed serialization and deserialization error (`throws(CodingError)`).
pub enum CodingError: Error, Equatable, Sendable {
    case invalidSyntax
    case missingKey
    case typeMismatch
    case bufferTooSmall
    case integerOverflow
    case depthExceeded
    case invalidUTF8
    case unsupportedFormat

    /// Stable numeric error code (`1..8`).
    pub fun errorCode() -> i32
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .invalidSyntax { return 1 }
            case .missingKey { return 2 }
            case .typeMismatch { return 3 }
            case .bufferTooSmall { return 4 }
            case .integerOverflow { return 5 }
            case .depthExceeded { return 6 }
            case .invalidUTF8 { return 7 }
            case .unsupportedFormat { return 8 }
        }
        0
    }

    /// Short human-readable diagnostic description.
    pub fun description() -> Str
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .invalidSyntax { return "invalid syntax" }
            case .missingKey { return "missing required key" }
            case .typeMismatch { return "value type mismatch" }
            case .bufferTooSmall { return "output buffer too small" }
            case .integerOverflow { return "integer out of range" }
            case .depthExceeded { return "nesting depth exceeded" }
            case .invalidUTF8 { return "invalid UTF-8 bytes" }
            case .unsupportedFormat { return "unsupported format" }
        }
        "coding error"
    }
}

/// Zero-copy byte range `[start..end)` inside a decoded input buffer.
pub struct CodingSlice: Equatable, Sendable {
    /// `true` iff a matching slice was found and validated.
    pub let ok: bool
    /// Inclusive start byte offset.
    pub let start: usize
    /// Exclusive end byte offset.
    pub let end: usize

    /// Empty invalid slice sentinel.
    pub static let none: CodingSlice = CodingSlice(ok: false, start: 0, end: 0)

    /// Byte length (`0` when `!ok` or `end < start`).
    pub var length: usize { self.ok && self.end >= self.start ? (self.end -% self.start) : 0 }

    /// Borrows this slice as a `Substring` viewing `buf[start..end)` (O(1), zero copy).
    pub fun substring(_ buf: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion } {
        self.ok ? Substring.fromRange(buf, from: self.start, to: self.end) : Substring.empty
    }

    /// Returns `true` iff this slice is valid and byte-equal to `literal` in `buf`.
    pub fun equals(_ buf: Span<u8>, _ literal: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000
    } {
        if !self.ok || self.end < self.start || self.end > buf.count {
            return false
        }
        Bytes.equals(buf, at: self.start, len: self.end -% self.start, literal)
    }
}

/// Internal float digit scan result (register-passed, zero stack buffer).
private struct FloatScanStep: Sendable {
    let value: f64
    let nextPos: usize
}

/// Zero-allocation scalar parser and decimal formatter shared by JSON, TOML, YAML, and Protobuf codecs.
pub struct ScalarCodec: Sendable {
    /// Parses `true` or `false` from `buf[start..end)` (exact match).
    pub static fun parseBool(_ buf: Span<u8>, start: usize, end limit: usize) -> bool?
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        let n: usize = limit -% start
        if n == 4 && Bytes.equals(buf, at: start, len: 4, b"true") { return true }
        if n == 5 && Bytes.equals(buf, at: start, len: 5, b"false") { return false }
        nil
    }

    private static fun digitForBase(_ c: u8, base: u64) -> i32
    spec { effects no_alloc, no_recursion } {
        if c >= '0' && c <= '9' {
            let d = (c -% '0') as u64
            return d < base ? (d as i32) : -1
        }
        if base == 16 && c >= 'a' && c <= 'f' { return (10 +% (c -% 'a')) as i32 }
        if base == 16 && c >= 'A' && c <= 'F' { return (10 +% (c -% 'A')) as i32 }
        -1
    }

    private static fun radixBase(_ buf: Span<u8>, start: usize, limit: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count
    } {
        if start +% 2 > limit || buf[start] != '0' { return 10 }
        let x: u8 = buf[start +% 1]
        if x == 'x' || x == 'X' { return 16 }
        if x == 'o' || x == 'O' { return 8 }
        (x == 'b' || x == 'B') ? 2 : 10
    }

    private static fun radixMaxDiv(_ base: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        if base == 10 { return 1_844_674_407_370_955_161 }
        if base == 16 { return 1_152_921_504_606_846_975 }
        base == 8 ? 2_305_843_009_213_693_951 : 9_223_372_036_854_775_807
    }

    private static fun radixMaxRem(_ base: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        if base == 10 { return 5 }
        if base == 16 { return 15 }
        base == 8 ? 7 : 1
    }

    /// Parses an unsigned 64-bit integer from `buf[start..end)`.
    /// When `allowRadix` is true (TOML), accepts `0x`/`0o`/`0b` prefixes and `_` digit separators.
    pub static fun parseU64(_ buf: Span<u8>, start: usize, end limit: usize, allowRadix: bool = false) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        guard start < limit else { return nil }
        let base: u64 = allowRadix ? ScalarCodec.radixBase(buf, start: start, limit: limit) : 10
        var p: usize = base != 10 ? (start +% 2) : start
        guard p < limit else { return nil }
        let maxDiv: u64 = ScalarCodec.radixMaxDiv(base)
        let maxRem: u64 = ScalarCodec.radixMaxRem(base)
        var acc: u64 = 0
        var flags: u32 = 0
        for p < limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if allowRadix && c == '_' {
                guard (flags & 1) != 0 && (flags & 2) == 0 && p +% 1 < limit else { return nil }
                flags |= 2
                p +%= 1
                continue
            }
            let d: i32 = ScalarCodec.digitForBase(c, base: base)
            guard d >= 0 else { return nil }
            let du = d as u64
            guard acc < maxDiv || (acc == maxDiv && du <= maxRem) else { return nil }
            acc = (acc *% base) +% du
            flags = 1
            p +%= 1
        }
        if flags != 1 { return nil }
        acc
    }

    /// Parses a signed 64-bit decimal integer (including exact `i64.min`), optionally allowing `_` separators.
    pub static fun parseI64(_ buf: Span<u8>, start: usize, end limit: usize, allowUnderscore: bool = false) -> i64?
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        guard start < limit else { return nil }
        var p: usize = start
        var neg = false
        if buf[p] == '-' {
            neg = true
            p +%= 1
        } else if allowUnderscore && buf[p] == '+' {
            p +%= 1
        }
        let magOpt: u64? = ScalarCodec.parseU64(buf, start: p, end: limit, allowRadix: allowUnderscore)
        guard magOpt != nil else { return nil }
        let mag: u64 = magOpt ?? 0
        if neg {
            if mag == 9_223_372_036_854_775_808 { return (-9_223_372_036_854_775_807) - 1 }
            guard mag <= 9_223_372_036_854_775_807 else { return nil }
            return 0 - (mag as i64)
        }
        guard mag <= 9_223_372_036_854_775_807 else { return nil }
        mag as i64
    }

    private static fun pow10Scale(_ v: f64, exp: i64) -> f64
    spec { effects no_alloc, no_recursion } {
        var r: f64 = v
        var e: i64 = exp
        for e > 0 limit 320 {
            r = r * 10.0
            e -%= 1
        }
        for e < 0 limit 320 {
            r = r / 10.0
            e +%= 1
        }
        r
    }

    private static fun scanFloatDigits(_ buf: Span<u8>, from start: usize, end limit: usize, initVal: f64) -> FloatScanStep
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count
    } {
        var p: usize = start
        var v: f64 = initVal
        for p < limit && buf[p] >= '0' && buf[p] <= '9' limit limit - p + 1 {
            v = v * 10.0 + (((buf[p] -% '0') as i64) as f64)
            p +%= 1
        }
        FloatScanStep(value: v, nextPos: p)
    }

    private static fun parseExpPart(_ buf: Span<u8>, from start: usize, end limit: usize, okOut: inout Span<u8>) -> i64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && okOut.count >= 1
    } {
        var p: usize = start
        var neg = false
        if p < limit && (buf[p] == '+' || buf[p] == '-') {
            neg = buf[p] == '-'
            p +%= 1
        }
        var exp: i64 = 0
        var saw = false
        for p < limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if c < '0' || c > '9' {
                okOut[0] = 0
                return 0
            }
            if exp < 400 { exp = exp *% 10 +% ((c -% '0') as i64) }
            saw = true
            p +%= 1
        }
        okOut[0] = saw ? 1 : 0
        neg ? (0 -% exp) : exp
    }

    /// Parses a finite decimal `f64` from `buf[start..end)` (sign, integer, fraction, `e`/`E` exponent).
    pub static fun parseF64(_ buf: Span<u8>, start: usize, end limit: usize) -> f64?
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        guard start < limit else { return nil }
        var p: usize = start
        let neg: bool = buf[p] == '-'
        if buf[p] == '-' || buf[p] == '+' { p +%= 1 }
        let s1: FloatScanStep = ScalarCodec.scanFloatDigits(buf, from: p, end: limit, initVal: 0.0)
        guard s1.nextPos > p else { return nil }
        var accVal: f64 = s1.value
        p = s1.nextPos
        var exp: i64 = 0
        if p < limit && buf[p] == '.' {
            let fStart: usize = p +% 1
            let s2: FloatScanStep = ScalarCodec.scanFloatDigits(buf, from: fStart, end: limit, initVal: accVal)
            guard s2.nextPos > fStart else { return nil }
            accVal = s2.value
            exp -%= (s2.nextPos -% fStart) as i64
            p = s2.nextPos
        }
        if p < limit && (buf[p] == 'e' || buf[p] == 'E') {
            var expOk = Span<u8>(stack: 1)
            exp +%= ScalarCodec.parseExpPart(buf, from: p +% 1, end: limit, &expOk)
            guard expOk[0] == 1 else { return nil }
            p = limit
        }
        guard p == limit else { return nil }
        let scaled: f64 = ScalarCodec.pow10Scale(accVal, exp: exp)
        let out: f64 = neg ? (0.0 - scaled) : scaled
        guard (out - out) == 0.0 else { return nil }
        out
    }

    /// Writes a finite `f64` in compact decimal form (up to 6 fractional digits, trailing zeros trimmed) into `out[at..)`.
    /// Returns new cursor, or `out.count + 1` on non-finite input or buffer overflow.
    pub static fun putF64(out: inout Span<u8>, at cursor: usize, _ value: f64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count || (value - value) != 0.0 { return out.count + 1 }
        var o: usize = cursor
        var mag: f64 = value
        if mag < 0.0 {
            if o >= out.count { return out.count + 1 }
            out[o] = '-'
            o += 1
            mag = 0.0 - mag
        }
        let scaled = (mag * 1_000_000.0 + 0.5) as u64
        let afterWhole: usize = Bytes.putDecimal(&out, at: o, scaled / 1_000_000)
        if afterWhole == o { return out.count + 1 }
        o = afterWhole
        let frac: u64 = scaled % 1_000_000
        if frac == 0 { return o }
        if o + 7 > out.count { return out.count + 1 }
        out[o] = '.'
        o += 1
        var fDigits = Span<u8>(stack: 6)
        var rem: u64 = frac
        for k in 0..6 {
            fDigits[5 -% k] = ('0' as u8) +% ((rem % 10) as u8)
            rem = rem / 10
        }
        var trimLen: usize = 6
        for trimLen > 1 && fDigits[trimLen -% 1] == '0' limit 6 { trimLen -%= 1 }
        for k in 0..trimLen { out[o + k] = fDigits[k] }
        o + trimLen
    }

    private static fun decodeEscapeByte(_ c: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        switch c {
            case 'n' { return '\n' }
            case 'r' { return '\r' }
            case 't' { return '\t' }
            case '"' { return '"' }
            case '\\' { return '\\' }
            case 'b' { return 8 }
            case 'f' { return 12 }
            default { return 0 }
        }
        0
    }

    /// Unescapes a TOML/YAML basic (`"..."`) or literal (`'...'`) string into `out`; returns written byte count or `nil`.
    pub static fun parseQuotedString(_ buf: Span<u8>, start: usize, end limit: usize, out: inout Span<u8>) -> usize?
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
    } {
        guard limit >= start +% 2 else { return nil }
        let q: u8 = buf[start]
        guard (q == '"' || q == '\'') && buf[limit -% 1] == q else { return nil }
        let innerEnd: usize = limit -% 1
        var p: usize = start +% 1
        var w: usize = 0
        for p < innerEnd limit innerEnd - p + 1 {
            guard w < out.count else { return nil }
            let c: u8 = buf[p]
            if q == '"' && c == '\\' {
                guard p +% 1 < innerEnd else { return nil }
                let dec: u8 = ScalarCodec.decodeEscapeByte(buf[p +% 1])
                guard dec != 0 else { return nil }
                out[w] = dec
                p +%= 2
            } else {
                out[w] = c
                p +%= 1
            }
            w +%= 1
        }
        w
    }

    /// Returns the unquoted slice of `buf[start..end)` (strips matching `"..."` or `'...'`).
    pub static fun unquotedSlice(_ buf: Span<u8>, start: usize, end limit: usize) -> CodingSlice
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        if limit >= start +% 2 && ((buf[start] == '"' && buf[limit -% 1] == '"') || (buf[start] == '\'' && buf[limit -% 1] == '\'')) {
            return CodingSlice(ok: true, start: start +% 1, end: limit -% 1)
        }
        CodingSlice(ok: true, start: start, end: limit)
    }

    /// Checked narrowing conversion `i64 -> i32` (`nil` on overflow).
    pub static fun toI32(_ v: i64) -> i32?
    spec { effects no_alloc, no_recursion } {
        guard v >= -2_147_483_648 && v <= 2_147_483_647 else { return nil }
        v as i32
    }

    /// Checked narrowing conversion `i64 -> i16` (`nil` on overflow).
    pub static fun toI16(_ v: i64) -> i16?
    spec { effects no_alloc, no_recursion } {
        guard v >= -32_768 && v <= 32_767 else { return nil }
        v as i16
    }

    /// Checked narrowing conversion `i64 -> i8` (`nil` on overflow).
    pub static fun toI8(_ v: i64) -> i8?
    spec { effects no_alloc, no_recursion } {
        guard v >= -128 && v <= 127 else { return nil }
        v as i8
    }

    /// Checked narrowing conversion `u64 -> u32` (`nil` on overflow).
    pub static fun toU32(_ v: u64) -> u32?
    spec { effects no_alloc, no_recursion } {
        guard v <= 4_294_967_295 else { return nil }
        v as u32
    }

    /// Checked narrowing conversion `u64 -> u16` (`nil` on overflow).
    pub static fun toU16(_ v: u64) -> u16?
    spec { effects no_alloc, no_recursion } {
        guard v <= 65_535 else { return nil }
        v as u16
    }

    /// Checked narrowing conversion `u64 -> u8` (`nil` on overflow).
    pub static fun toU8(_ v: u64) -> u8?
    spec { effects no_alloc, no_recursion } {
        guard v <= 255 else { return nil }
        v as u8
    }
}

suite "std.encoding.scalar_codec — CodingError, CodingSlice & ScalarCodec fast paths" {
    test "parses bool, i64 (incl. i64.min), u64 (radix + underscores), f64, and quoted strings" {
        let t: Span<u8> = b"true"
        let f: Span<u8> = b"false"
        let bt: bool? = ScalarCodec.parseBool(t, start: 0, end: 4)
        let bf: bool? = ScalarCodec.parseBool(f, start: 0, end: 5)
        expect((bt ?? false) && !(bf ?? true))

        let mn: Span<u8> = b"-9223372036854775808"
        let mnVal: i64 = ScalarCodec.parseI64(mn, start: 0, end: mn.count) ?? 0
        expect((mnVal as u64) == 0x8000_0000_0000_0000 && mnVal < 0)
        let hx: Span<u8> = b"0xDEAD_BEEF"
        expect((ScalarCodec.parseU64(hx, start: 0, end: hx.count, allowRadix: true) ?? 0) == 0xDEAD_BEEF)
        let ov: Span<u8> = b"18446744073709551616"
        expect(ScalarCodec.parseU64(ov, start: 0, end: ov.count) == nil)

        let fl: Span<u8> = b"-12.5e1"
        let dv: f64 = ScalarCodec.parseF64(fl, start: 0, end: fl.count) ?? 0.0
        expect(dv < -124.9 && dv > -125.1)
        var out = Span<u8>(stack: 32)
        let n: usize = ScalarCodec.putF64(&out, at: 0, -125.25)
        expect(n == 7 && Bytes.equals(out, at: 0, len: n, b"-125.25"))

        let qs: Span<u8> = b"\"hi\\n\\\"al\\\"\""
        var dst = Span<u8>(stack: 32)
        let wn: usize = ScalarCodec.parseQuotedString(qs, start: 0, end: qs.count, &dst) ?? 0
        expect(wn == 7 && dst[0] == 'h' && dst[2] == '\n' && dst[3] == '"')
    }

    test "checked narrow conversions reject out-of-range values cleanly" {
        expect((ScalarCodec.toU8(255) ?? 0) == 255 && ScalarCodec.toU8(256) == nil)
        expect((ScalarCodec.toI8(-128) ?? 0) == -128 && ScalarCodec.toI8(128) == nil)
        expect((ScalarCodec.toU32(4_294_967_295) ?? 0) == 4_294_967_295 && ScalarCodec.toU32(4_294_967_296) == nil)
        expect(CodingError.missingKey.errorCode() == 2)
    }
}

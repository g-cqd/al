/// Shared zero-allocation scalar codecs, typed `CodingError`, and borrowed `CodingSlice` (`proven`, `no_alloc`).
///
/// Foundation for Swift-style `Codable`/`Encodable`/`Decodable` fast paths across JSON, TOML, YAML, and Protobuf.
/// Uses exact 0-ULP IEEE-754 `Eisel-Lemire` (`parseF64`, native `parseF32`) + `@inline(never)` exact fallback
/// and Giulietti's `Schubfach` shortest-round-trip formatter (`putF64`, zero `f64 as u64` casts).
///
/// ```al
/// let raw: Span<u8> = b"-42"
/// expect((ScalarCodec.parseI64(raw, start: 0, end: raw.count) ?? 0) == -42)
/// ```
proven mod al.std.encoding.scalar_codec

use al.std.core.bytes
use al.std.core.protocols
use al.std.encoding.pow10_table
use al.std.intrinsics.simd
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
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .invalidSyntax { 1 } case .missingKey { 2 } case .typeMismatch { 3 } case .bufferTooSmall { 4 }
            case .integerOverflow { 5 } case .depthExceeded { 6 } case .invalidUTF8 { 7 } case .unsupportedFormat { 8 }
        }
    }
    /// Short human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .invalidSyntax { "invalid syntax" } case .missingKey { "missing required key" }
            case .typeMismatch { "value type mismatch" } case .bufferTooSmall { "output buffer too small" }
            case .integerOverflow { "integer out of range" } case .depthExceeded { "nesting depth exceeded" }
            case .invalidUTF8 { "invalid UTF-8 bytes" } case .unsupportedFormat { "unsupported format" }
        }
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
    pub fun substring(_ buf: Span<u8>) -> Substring spec { effects no_alloc, no_recursion } {
        self.ok ? Substring.fromRange(buf, from: self.start, to: self.end) : Substring.empty
    }
    /// Returns `true` iff this slice is valid and byte-equal to `literal` in `buf`.
    pub fun equals(_ buf: Span<u8>, _ literal: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 } {
        if !self.ok || self.end < self.start || self.end > buf.count { return false }
        Bytes.equals(buf, at: self.start, len: self.end -% self.start, literal)
    }
}
/// Zero-allocation scalar parser and exact shortest-round-trip decimal formatter shared by JSON, TOML, YAML, and Protobuf.
pub struct ScalarCodec: Sendable {
    /// Parses `true` or `false` from `buf[start..end)` (exact match).
    pub static fun parseBool(_ buf: Span<u8>, start: usize, end limit: usize) -> bool?
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        let n: usize = limit -% start
        if n == 4 && Bytes.equals(buf, at: start, len: 4, b"true") { return true }
        if n == 5 && Bytes.equals(buf, at: start, len: 5, b"false") { return false }
        nil
    }
    private static fun digitForBase(_ c: u8, base: u64) -> i32 spec { effects no_alloc, no_recursion } {
        if c >= '0' && c <= '9' {
            let d = (c -% '0') as u64
            return d < base ? (d as i32) : -1
        }
        if base == 16 && c >= 'a' && c <= 'f' { return (10 +% (c -% 'a')) as i32 }
        if base == 16 && c >= 'A' && c <= 'F' { return (10 +% (c -% 'A')) as i32 }
        -1
    }
    private static fun radixBase(_ buf: Span<u8>, start: usize, limit: usize) -> u64
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count } {
        if start +% 2 > limit || buf[start] != '0' { return 10 }
        let x: u8 = buf[start +% 1]
        if x == 'x' || x == 'X' { return 16 }
        if x == 'o' || x == 'O' { return 8 }
        (x == 'b' || x == 'B') ? 2 : 10
    }
    private static fun radixMaxDiv(_ base: u64) -> u64 spec { effects no_alloc, no_recursion } {
        if base == 10 { return 1_844_674_407_370_955_161 }
        if base == 16 { return 1_152_921_504_606_846_975 }
        base == 8 ? 2_305_843_009_213_693_951 : 9_223_372_036_854_775_807
    }
    private static fun radixMaxRem(_ base: u64) -> u64 spec { effects no_alloc, no_recursion } {
        if base == 10 { return 5 }
        if base == 16 { return 15 }
        base == 8 ? 7 : 1
    }
    /// Parses an unsigned 64-bit integer from `buf[start..end)`.
    /// When `allowRadix` is true (TOML), accepts `0x`/`0o`/`0b` prefixes and `_` digit separators.
    pub static fun parseU64(_ buf: Span<u8>, start: usize, end limit: usize, allowRadix: bool = false) -> u64?
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        guard start < limit else { return nil }
        let base: u64 = allowRadix ? ScalarCodec.radixBase(buf, start: start, limit: limit) : 10
        var p: usize = base != 10 ? (start +% 2) : start
        guard p < limit else { return nil }
        let maxDiv: u64 = ScalarCodec.radixMaxDiv(base)
        let maxRem: u64 = ScalarCodec.radixMaxRem(base)
        var acc: u64 = 0
        var flags: u32 = 0
        while p < limit limit limit - p + 1 {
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
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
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
    private static fun scanFloatMantissa(_ buf: Span<u8>, from start: usize, end limit: usize, isFrac: bool, st: inout Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && st.count >= 4
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        var w: u64 = st[0]
        var sig: u64 = st[1]
        var adjExp = st[2] as i64
        var trunc: u64 = st[3]
        while p < limit && buf[p] >= '0' && buf[p] <= '9' limit limit - p + 1 {
            let d = (buf[p] -% '0') as u64
            if sig < 19 {
                if w != 0 || d != 0 {
                    w = w *% 10 +% d
                    sig +%= 1
                }
                if isFrac { adjExp -%= 1 }
            } else {
                if !isFrac { adjExp +%= 1 }
                if d != 0 { trunc = 1 }
            }
            p += 1
        }
        st[0] = w
        st[1] = sig
        st[2] = adjExp as u64
        st[3] = trunc
        p
    }
    private static fun parseExpPart(_ buf: Span<u8>, from start: usize, end limit: usize, okOut: inout Span<u8>) -> i64
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && okOut.count >= 1 } {
        var p: usize = start
        var neg = false
        if p < limit && (buf[p] == '+' || buf[p] == '-') {
            neg = buf[p] == '-'
            p += 1
        }
        var exp: i64 = 0
        var saw = false
        while p < limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if c < '0' || c > '9' {
                okOut[0] = 0
                return 0
            }
            if exp < 1_000_000_000 { exp = exp *% 10 +% ((c -% '0') as i64) }
            saw = true
            p += 1
        }
        okOut[0] = saw ? 1 : 0
        neg ? (0 -% exp) : exp
    }
    private static fun resolveFloatBits(_ buf: Span<u8>, mStart: usize, mEnd: usize, _ st: Span<u64>, rawExp10: i64, signBit: u64, isF32: bool) -> u64?
    spec { effects no_alloc, no_recursion; requires mStart <= mEnd && mEnd <= buf.count && buf.count <= 1_000_000_000 && st.count >= 4 } {
        let w: u64 = st[0]
        if w == 0 { return signBit }
        let sig = st[1] as i64
        let adjExp = st[2] as i64
        let magExp: i64 = adjExp +% sig -% 1
        if magExp > (isF32 ? 40 : 309) { return nil }
        if magExp < (isF32 ? -47 : -326) { return signBit }
        if st[3] == 0 {
            let fast: u64 = FloatCodec.eiselLemire(w, exp10: adjExp, isF32: isF32)
            if fast != FloatCodec.fallbackSentinel { return signBit | fast }
        }
        let exact: u64 = FloatCodec.parseExactDecimal(buf, start: mStart, end: mEnd, exp10: rawExp10, isF32: isF32)
        if exact == FloatCodec.fallbackSentinel { return nil }
        signBit | exact
    }
    private static fun parseFloatCore(_ buf: Span<u8>, start: usize, end limit: usize, isF32: bool) -> u64?
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        guard start < limit else { return nil }
        var p: usize = start
        let neg: bool = buf[p] == '-'
        if buf[p] == '-' || buf[p] == '+' { p += 1 }
        let mStart: usize = p
        var st = Span<u64>(stack: 4)
        for i in 0..4 { st[i] = 0 }
        let afterInt: usize = ScalarCodec.scanFloatMantissa(buf, from: p, end: limit, isFrac: false, &st)
        guard afterInt > p else { return nil }
        p = afterInt
        var fracLen: i64 = 0
        if p < limit && buf[p] == '.' {
            let fStart: usize = p + 1
            let afterFrac: usize = ScalarCodec.scanFloatMantissa(buf, from: fStart, end: limit, isFrac: true, &st)
            guard afterFrac > fStart else { return nil }
            fracLen = (afterFrac - fStart) as i64
            p = afterFrac
        }
        let mEnd: usize = p
        var parsedExp: i64 = 0
        if p < limit && (buf[p] == 'e' || buf[p] == 'E') {
            var expOk = Span<u8>(stack: 1)
            parsedExp = ScalarCodec.parseExpPart(buf, from: p + 1, end: limit, &expOk)
            guard expOk[0] == 1 else { return nil }
            p = limit
        }
        guard p == limit else { return nil }
        st[2] = ((st[2] as i64) +% parsedExp) as u64
        let signBit: u64 = neg ? (isF32 ? 0x8000_0000 : 0x8000_0000_0000_0000) : 0
        ScalarCodec.resolveFloatBits(buf, mStart: mStart, mEnd: mEnd, st, rawExp10: parsedExp -% fracLen, signBit: signBit, isF32: isF32)
    }
    /// Parses a finite decimal `f64` from `buf[start..end)` with exact 0-ULP IEEE-754 rounding (`Eisel-Lemire` + exact fallback).
    pub static fun parseF64(_ buf: Span<u8>, start: usize, end limit: usize) -> f64?
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        let bitsOpt: u64? = ScalarCodec.parseFloatCore(buf, start: start, end: limit, isF32: false)
        guard bitsOpt != nil else { return nil }
        Math.bitsToF64(bitsOpt ?? 0)
    }
    /// Parses a finite decimal `f32` from `buf[start..end)` with exact single-rounded 0-ULP IEEE-754 precision (no `f64` double-rounding).
    pub static fun parseF32(_ buf: Span<u8>, start: usize, end limit: usize) -> f32?
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        let bitsOpt: u64? = ScalarCodec.parseFloatCore(buf, start: start, end: limit, isF32: true)
        guard bitsOpt != nil else { return nil }
        Math.bitsToF32((bitsOpt ?? 0) as u32)
    }
    private static fun pushDigits(tmp: inout Span<u8>, at start: usize, _ digs: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec { effects no_alloc, no_recursion; requires tmp.count == 28 && digs.count == 20 && start <= 28 && lo <= hi && hi <= 20; ensures result <= 28 } {
        var w: usize = start
        for i in lo..hi {
            if w < 28 { tmp[w] = digs[i] }
            if w < 28 { w += 1 }
        }
        w
    }
    private static fun pushZeros(tmp: inout Span<u8>, at start: usize, count n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires tmp.count == 28 && start <= 28 && n <= 20; ensures result <= 28 } {
        var w: usize = start
        for _ in 0..n {
            if w < 28 { tmp[w] = '0' }
            if w < 28 { w += 1 }
        }
        w
    }
    private static fun writeFixedF64(tmp: inout Span<u8>, at start: usize, _ digs: Span<u8>, digLen: usize, exp10: i64, decExp: i64) -> usize
    spec { effects no_alloc, no_recursion; requires tmp.count == 28 && digs.count == 20 && start <= 1 && digLen >= 1 && digLen <= 17 && decExp >= -4 && decExp <= 15; ensures result <= 28 } {
        var w: usize = start
        if exp10 >= 0 {
            w = ScalarCodec.pushDigits(&tmp, at: w, digs, from: 0, to: digLen)
            return ScalarCodec.pushZeros(&tmp, at: w, count: exp10 <= 16 ? (exp10 as usize) : 0)
        }
        if decExp >= 0 {
            let rawSplit = (decExp + 1) as usize
            let split: usize = rawSplit < digLen ? rawSplit : digLen
            w = ScalarCodec.pushDigits(&tmp, at: w, digs, from: 0, to: split)
            if w < 28 { tmp[w] = '.' }
            if w < 28 { w += 1 }
            return ScalarCodec.pushDigits(&tmp, at: w, digs, from: split, to: digLen)
        }
        tmp[w] = '0'
        tmp[w + 1] = '.'
        w = ScalarCodec.pushZeros(&tmp, at: w + 2, count: (-1 - decExp) as usize)
        ScalarCodec.pushDigits(&tmp, at: w, digs, from: 0, to: digLen)
    }
    private static fun pushExp3(tmp: inout Span<u8>, at start: usize, _ eMag: u64) -> usize
    spec { effects no_alloc, no_recursion; requires tmp.count == 28 && start <= 25; ensures result <= 28 } {
        var w: usize = start
        if eMag >= 100 {
            tmp[w] = ('0' as u8) +% ((eMag / 100) as u8)
            w += 1
        }
        if eMag >= 10 {
            tmp[w] = ('0' as u8) +% (((eMag / 10) % 10) as u8)
            w += 1
        }
        tmp[w] = ('0' as u8) +% ((eMag % 10) as u8)
        w + 1
    }
    private static fun writeSciF64(tmp: inout Span<u8>, at start: usize, _ digs: Span<u8>, digLen: usize, decExp: i64) -> usize
    spec { effects no_alloc, no_recursion; requires tmp.count == 28 && digs.count == 20 && start <= 1 && digLen >= 1 && digLen <= 17; ensures result <= 28 } {
        var w: usize = start
        tmp[w] = digs[0]
        w += 1
        if digLen > 1 {
            tmp[w] = '.'
            w = ScalarCodec.pushDigits(&tmp, at: w + 1, digs, from: 1, to: digLen)
        }
        tmp[w] = 'e'
        w += 1
        var eMag = decExp as u64
        if decExp < 0 {
            tmp[w] = '-'
            w += 1
            eMag = (0 -% decExp) as u64
        }
        w <= 25 ? ScalarCodec.pushExp3(&tmp, at: w, eMag) : 28
    }
    private static fun putZeroF64(out: inout Span<u8>, at cursor: usize, neg: bool) -> usize
    spec { effects no_alloc, no_recursion; requires cursor <= out.count && out.count <= 1_000_000_000; ensures result <= out.count + 1 } {
        let need: usize = neg ? 2 : 1
        if need > out.count - cursor { return out.count + 1 }
        if neg {
            out[cursor] = '-'
            out[cursor + 1] = '0'
            return cursor + 2
        }
        out[cursor] = '0'
        cursor + 1
    }
    /// Writes a finite `f64` in exact shortest-round-trip decimal form (`Schubfach`, zero `f64 as u64` casts) into `out[at..)`.
    /// Returns new cursor, or `out.count + 1` on `NaN`/`±Inf` or buffer overflow (exact-fit check).
    pub static fun putF64(out: inout Span<u8>, at cursor: usize, _ value: f64) -> usize
    spec { effects no_alloc, no_recursion; requires cursor <= out.count + 1 && out.count <= 1_000_000_000; ensures result <= out.count + 1 } {
        let bits: u64 = Math.f64ToBits(value)
        let mag: u64 = bits & 0x7FFF_FFFF_FFFF_FFFF
        if cursor > out.count || mag >= 0x7FF0_0000_0000_0000 { return out.count + 1 }
        let neg: bool = (bits >> 63) != 0
        if mag == 0 { return ScalarCodec.putZeroF64(&out, at: cursor, neg: neg) }
        let rep: DecimalRep = FloatCodec.schubfachF64(mag)
        var digs = Span<u8>(stack: 20)
        let digLen: usize = Bytes.putDecimal(&digs, at: 0, rep.digits)
        if digLen == 0 || digLen > 17 { return out.count + 1 }
        var tmp = Span<u8>(stack: 28)
        var w: usize = 0
        if neg {
            tmp[0] = '-'
            w = 1
        }
        let decExp: i64 = rep.exp10 + (digLen as i64) - 1
        w = (decExp >= -4 && decExp <= 15)
            ? ScalarCodec.writeFixedF64(&tmp, at: w, digs, digLen: digLen, exp10: rep.exp10, decExp: decExp)
            : ScalarCodec.writeSciF64(&tmp, at: w, digs, digLen: digLen, decExp: decExp)
        if w > out.count - cursor { return out.count + 1 }
        for i in 0..w { out[cursor + i] = tmp[i] }
        cursor + w
    }
    private static fun decodeEscapeByte(_ c: u8) -> u8 spec { effects no_alloc, no_recursion } {
        switch c {
            case 'n' { '\n' } case 'r' { '\r' } case 't' { '\t' }
            case '"' { '"' } case '\\' { '\\' } case 'b' { 8 } case 'f' { 12 } default { 0 }
        }
    }
    /// Unescapes a TOML/YAML basic (`"..."`) or literal (`'...'`) string into `out`; returns written byte count or `nil`.
    pub static fun parseQuotedString(_ buf: Span<u8>, start: usize, end limit: usize, out: inout Span<u8>) -> usize?
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        guard limit >= start +% 2 else { return nil }
        let q: u8 = buf[start]
        guard (q == '"' || q == '\'') && buf[limit -% 1] == q else { return nil }
        let innerEnd: usize = limit -% 1
        var p: usize = start +% 1
        var w: usize = 0
        while p < innerEnd limit innerEnd - p + 1 {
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
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        if limit >= start +% 2 && ((buf[start] == '"' && buf[limit -% 1] == '"') || (buf[start] == '\'' && buf[limit -% 1] == '\'')) {
            return CodingSlice(ok: true, start: start +% 1, end: limit -% 1)
        }
        CodingSlice(ok: true, start: start, end: limit)
    }
    /// Checked narrowing conversions (`nil` on overflow).
    pub static fun toI32(_ v: i64) -> i32? spec { effects no_alloc, no_recursion } {
        if v < -2_147_483_648 || v > 2_147_483_647 { return nil }
        v as i32
    }
    /// Checked narrowing conversion `i64 -> i16` (`nil` on overflow).
    pub static fun toI16(_ v: i64) -> i16? spec { effects no_alloc, no_recursion } {
        if v < -32_768 || v > 32_767 { return nil }
        v as i16
    }
    /// Checked narrowing conversion `i64 -> i8` (`nil` on overflow).
    pub static fun toI8(_ v: i64) -> i8? spec { effects no_alloc, no_recursion } {
        if v < -128 || v > 127 { return nil }
        v as i8
    }
    /// Checked narrowing conversion `u64 -> u32` (`nil` on overflow).
    pub static fun toU32(_ v: u64) -> u32? spec { effects no_alloc, no_recursion } {
        if v > 4_294_967_295 { return nil }
        v as u32
    }
    /// Checked narrowing conversion `u64 -> u16` (`nil` on overflow).
    pub static fun toU16(_ v: u64) -> u16? spec { effects no_alloc, no_recursion } {
        if v > 65_535 { return nil }
        v as u16
    }
    /// Checked narrowing conversion `u64 -> u8` (`nil` on overflow).
    pub static fun toU8(_ v: u64) -> u8? spec { effects no_alloc, no_recursion } {
        if v > 255 { return nil }
        v as u8
    }
}

suite "std.encoding.scalar_codec — CodingError, CodingSlice & 0-ULP ScalarCodec" {
    test "parses bool, i64, u64, exact f64/f32, and formats shortest round-trip f64" {
        expect((ScalarCodec.parseBool(b"true", start: 0, end: 4) ?? false) && !(ScalarCodec.parseBool(b"false", start: 0, end: 5) ?? true))
        let mnVal: i64 = ScalarCodec.parseI64(b"-9223372036854775808", start: 0, end: 20) ?? 0
        expect((mnVal as u64) == 0x8000_0000_0000_0000 && mnVal < 0)
        expect((ScalarCodec.parseU64(b"0xDEAD_BEEF", start: 0, end: 11, allowRadix: true) ?? 0) == 0xDEAD_BEEF)
        expect(ScalarCodec.parseU64(b"18446744073709551616", start: 0, end: 20) == nil)
        expect(Math.f64ToBits(ScalarCodec.parseF64(b"-0.0", start: 0, end: 4) ?? 1.0) == 0x8000_0000_0000_0000)
        expect(Math.f64ToBits(ScalarCodec.parseF64(b"1.7976931348623157e308", start: 0, end: 22) ?? 0.0) == 0x7FEF_FFFF_FFFF_FFFF)
        expect(ScalarCodec.parseF64(b"1e309", start: 0, end: 5) == nil)
        let f32v: f32 = ScalarCodec.parseF32(b"7.038531e-26", start: 0, end: 12) ?? (0.0 as f32)
        expect(Math.f32ToBits(f32v) == 0x15AE_43FD)
        var out = Span<u8>(stack: 32)
        let n1: usize = ScalarCodec.putF64(&out, at: 0, -125.25)
        expect(n1 == 7 && Bytes.equals(out, at: 0, len: n1, b"-125.25"))
        let n2: usize = ScalarCodec.putF64(&out, at: 0, Math.bitsToF64(0x4415_AF1D_78B5_8C40))
        expect(n2 == 4 && Bytes.equals(out, at: 0, len: n2, b"1e20"))
        var tiny3 = Span<u8>(stack: 3)
        expect(ScalarCodec.putF64(&tiny3, at: 0, 1.5) == 3 && Bytes.equals(tiny3, at: 0, len: 3, b"1.5"))
        expect(ScalarCodec.putF64(&out, at: 0, Math.bitsToF64(0x7FF8_0000_0000_0000)) == out.count + 1)
    }

    test "quoted strings and checked narrow conversions" {
        var dst = Span<u8>(stack: 32)
        let wn: usize = ScalarCodec.parseQuotedString(b"\"hi\\n\\\"al\\\"\"", start: 0, end: 12, &dst) ?? 0
        expect(wn == 7 && dst[0] == 'h' && dst[2] == '\n' && dst[3] == '"')
        expect((ScalarCodec.toU8(255) ?? 0) == 255 && ScalarCodec.toU8(256) == nil)
        expect((ScalarCodec.toI8(-128) ?? 0) == -128 && ScalarCodec.toI8(128) == nil)
        expect((ScalarCodec.toU32(4_294_967_295) ?? 0) == 4_294_967_295 && ScalarCodec.toU32(4_294_967_296) == nil)
        expect(CodingError.missingKey.errorCode() == 2)
    }
}

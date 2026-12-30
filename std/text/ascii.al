/// ASCII byte classification and single-proxy multi-ISA (`@target(simd|scalar)`) `Simd16<u8>`
/// bulk operations (`isAscii`, `toLowerAscii`, `toUpperAscii`, `eqIgnoreCaseAscii`) shared by every
/// text and wire-format parser (JSON, HTTP, URLs, hex, base64).
///
/// ```al
/// expect(ASCII.isDigit('7') && ASCII.hexValue('f') == 15 && ASCII.lower('A') == 'a')
/// ```
proven mod al.std.text.ascii

/// Locale-independent ASCII byte predicates and single-proxy SIMD conversions (`no_alloc`).
pub struct ASCII: Sendable {
    /// `'0'`-`'9'`.
    pub static fun isDigit(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c >= 48 && c <= 57)
    } {
        c >= '0' && c <= '9'
    }

    /// `'0'`-`'9'`, `'a'`-`'f'`, `'A'`-`'F'`.
    pub static fun isHexDigit(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= '0' && c <= '9') || (c >= 'A' && c <= 'F') || (c >= 'a' && c <= 'f')
    }

    /// Value 0...15 of a hex digit; 0 for a non-hex byte (check `isHexDigit` first).
    pub static fun hexValue(_ c: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } {
        if c >= '0' && c <= '9' { return (c - '0') as u32 }
        if c >= 'A' && c <= 'F' { return ((c - 'A') as u32) + 10 }
        if c >= 'a' && c <= 'f' { return ((c - 'a') as u32) + 10 }
        0
    }

    /// `'A'`-`'Z'`.
    pub static fun isUpper(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c >= 65 && c <= 90)
    } { c >= 'A' && c <= 'Z' }

    /// `'a'`-`'z'` or `'A'`-`'Z'`.
    pub static fun isAlpha(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
    }

    /// ASCII lowercase of one byte (non-letters unchanged).
    pub static fun lower(_ c: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (c >= 65 && c <= 90) ? result == c + 32 : result == c
    } { (c >= 'A' && c <= 'Z') ? (c + 32) : c }

    /// ASCII uppercase of one byte (non-letters unchanged).
    pub static fun upper(_ c: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (c >= 97 && c <= 122) ? result == c - 32 : result == c
    } { (c >= 'a' && c <= 'z') ? (c - 32) : c }

    /// JSON insignificant whitespace (RFC 8259 §2): space, HT, LF, CR.
    pub static fun isJSONSpace(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        c == ' ' || c == '\t' || c == '\n' || c == '\r'
    }

    /// HTTP optional whitespace (RFC 9110 §5.6.3): space or HT.
    pub static fun isHTTPSpace(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c == 32 || c == 9)
    } { c == ' ' || c == '\t' }

    /// Returns `0xFF` in lanes where `v[i]` is in `[lo..=hi]` (unsigned wrap trick: `min(v -% lo, span) != span`).
    private static fun rangeMask16(_ v: Simd16<u8>, lo: u8, span: u8) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        let vSpan = Simd16<u8>.splat(span)
        v.sub(Simd16<u8>.splat(lo)).min(vSpan).eqMask(vSpan).xor(Simd16<u8>.splat(0xFF))
    }

    private static fun lowerVec16(_ v: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        v.or(ASCII.rangeMask16(v, lo: 65, span: 26).and(Simd16<u8>.splat(0x20)))
    }

    private static fun upperVec16(_ v: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        v.xor(ASCII.rangeMask16(v, lo: 97, span: 26).and(Simd16<u8>.splat(0x20)))
    }

    /// Single-proxy 7-bit ASCII validator (`@target(simd)` 64B/16B `Simd16<u8>` high-bit OR-accumulate).
    pub @target(simd) static fun isAscii(_ bytes: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires bytes.count <= 1_000_000_000 } {
        let count: usize = bytes.count
        let hiMask = Simd16<u8>.splat(0x80)
        var acc = Simd16<u8>.zero()
        var i: usize = 0
        while i + 64 <= count invariant i <= count limit count - i {
            acc = acc | Simd16<u8>.load(bytes, at: i) | Simd16<u8>.load(bytes, at: i + 16)
                | Simd16<u8>.load(bytes, at: i + 32) | Simd16<u8>.load(bytes, at: i + 48)
            i += 64
        }
        while i + 16 <= count invariant i <= count limit count - i {
            acc = acc | Simd16<u8>.load(bytes, at: i)
            i += 16
        }
        if (acc & hiMask).anyNonzero() { return false }
        while i < count invariant i <= count limit 16 {
            if bytes[i] >= 0x80 { return false }
            i += 1
        }
        true
    }

    /// Single-proxy 7-bit ASCII validator (`@target(scalar)` reference).
    pub @target(scalar) static fun isAscii(_ bytes: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires bytes.count <= 1_000_000_000 } {
        for i in 0..bytes.count {
            if bytes[i] >= 0x80 { return false }
        }
        true
    }

    /// Returns the byte offset of the first non-ASCII byte (`>= 0x80`), or `bytes.count` if all 7-bit ASCII
    /// (`@target(simd)` 64B `anyNonzero + movemask64 + trailingZeros64` + 16B + scalar tail).
    pub @target(simd) static fun firstNonAscii(_ bytes: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires bytes.count <= 1_000_000_000
        ensures result <= bytes.count
    } {
        let count: usize = bytes.count
        let hiMask = Simd16<u8>.splat(0x80)
        var i: usize = 0
        while i + 64 <= count invariant i <= count limit count - i {
            let v0 = Simd16<u8>.load(bytes, at: i)
            let v1 = Simd16<u8>.load(bytes, at: i + 16)
            let v2 = Simd16<u8>.load(bytes, at: i + 32)
            let v3 = Simd16<u8>.load(bytes, at: i + 48)
            if ((v0 | v1 | v2 | v3) & hiMask).anyNonzero() {
                let hit: usize = i + (Bits.trailingZeros64(v0.movemask64(v1, v2, v3)) as usize)
                return hit <= count ? hit : count
            }
            i += 64
        }
        while i + 16 <= count invariant i <= count limit count - i {
            let v = Simd16<u8>.load(bytes, at: i)
            if (v & hiMask).anyNonzero() {
                let hit: usize = i + (Bits.trailingZeros32(v.movemask()) as usize)
                return hit <= count ? hit : count
            }
            i += 16
        }
        while i < count invariant i <= count limit 16 {
            if bytes[i] >= 0x80 { return i }
            i += 1
        }
        count
    }

    /// Returns the byte offset of the first non-ASCII byte (`>= 0x80`), or `bytes.count` if all 7-bit ASCII
    /// (`@target(scalar)` reference).
    pub @target(scalar) static fun firstNonAscii(_ bytes: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires bytes.count <= 1_000_000_000
        ensures result <= bytes.count
    } {
        for i in 0..bytes.count {
            if bytes[i] >= 0x80 { return i }
        }
        bytes.count
    }

    /// Single-proxy in-place ASCII lowercase (`@target(simd)` 64B/16B `Simd16<u8>`).
    pub @target(simd) static fun toLowerAscii(buf: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 } {
        let count: usize = buf.count
        var i: usize = 0
        while i + 64 <= count invariant i <= count limit count - i {
            ASCII.lowerVec16(Simd16<u8>.load(buf, at: i)).store(&buf, at: i)
            ASCII.lowerVec16(Simd16<u8>.load(buf, at: i + 16)).store(&buf, at: i + 16)
            ASCII.lowerVec16(Simd16<u8>.load(buf, at: i + 32)).store(&buf, at: i + 32)
            ASCII.lowerVec16(Simd16<u8>.load(buf, at: i + 48)).store(&buf, at: i + 48)
            i += 64
        }
        while i + 16 <= count invariant i <= count limit count - i {
            ASCII.lowerVec16(Simd16<u8>.load(buf, at: i)).store(&buf, at: i)
            i += 16
        }
        while i < count invariant i <= count limit 16 {
            buf[i] = ASCII.lower(buf[i])
            i += 1
        }
    }

    /// Single-proxy in-place ASCII lowercase (`@target(scalar)` reference).
    pub @target(scalar) static fun toLowerAscii(buf: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 } {
        for i in 0..buf.count { buf[i] = ASCII.lower(buf[i]) }
    }

    /// Single-proxy in-place ASCII uppercase (`@target(simd)` 64B/16B `Simd16<u8>`).
    pub @target(simd) static fun toUpperAscii(buf: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 } {
        let count: usize = buf.count
        var i: usize = 0
        while i + 64 <= count invariant i <= count limit count - i {
            ASCII.upperVec16(Simd16<u8>.load(buf, at: i)).store(&buf, at: i)
            ASCII.upperVec16(Simd16<u8>.load(buf, at: i + 16)).store(&buf, at: i + 16)
            ASCII.upperVec16(Simd16<u8>.load(buf, at: i + 32)).store(&buf, at: i + 32)
            ASCII.upperVec16(Simd16<u8>.load(buf, at: i + 48)).store(&buf, at: i + 48)
            i += 64
        }
        while i + 16 <= count invariant i <= count limit count - i {
            ASCII.upperVec16(Simd16<u8>.load(buf, at: i)).store(&buf, at: i)
            i += 16
        }
        while i < count invariant i <= count limit 16 {
            buf[i] = ASCII.upper(buf[i])
            i += 1
        }
    }

    /// Single-proxy in-place ASCII uppercase (`@target(scalar)` reference).
    pub @target(scalar) static fun toUpperAscii(buf: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires buf.count <= 1_000_000_000 } {
        for i in 0..buf.count { buf[i] = ASCII.upper(buf[i]) }
    }

    /// Single-proxy ASCII case-insensitive equality (`@target(simd)` 64B/16B `Simd16<u8>`).
    pub @target(simd) static fun eqIgnoreCaseAscii(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires a.count <= 1_000_000_000 && b.count <= 1_000_000_000 } {
        if a.count != b.count { return false }
        let count: usize = a.count
        var i: usize = 0
        while i + 64 <= count invariant i <= count limit count - i {
            let d0 = ASCII.lowerVec16(Simd16<u8>.load(a, at: i)) ^ ASCII.lowerVec16(Simd16<u8>.load(b, at: i))
            let d1 = ASCII.lowerVec16(Simd16<u8>.load(a, at: i + 16)) ^ ASCII.lowerVec16(Simd16<u8>.load(b, at: i + 16))
            let d2 = ASCII.lowerVec16(Simd16<u8>.load(a, at: i + 32)) ^ ASCII.lowerVec16(Simd16<u8>.load(b, at: i + 32))
            let d3 = ASCII.lowerVec16(Simd16<u8>.load(a, at: i + 48)) ^ ASCII.lowerVec16(Simd16<u8>.load(b, at: i + 48))
            if (d0 | d1 | d2 | d3).anyNonzero() { return false }
            i += 64
        }
        while i + 16 <= count invariant i <= count limit count - i {
            let la = ASCII.lowerVec16(Simd16<u8>.load(a, at: i))
            let lb = ASCII.lowerVec16(Simd16<u8>.load(b, at: i))
            if (la ^ lb).anyNonzero() { return false }
            i += 16
        }
        while i < count invariant i <= count limit 16 {
            if ASCII.lower(a[i]) != ASCII.lower(b[i]) { return false }
            i += 1
        }
        true
    }

    /// Single-proxy ASCII case-insensitive equality (`@target(scalar)` reference).
    pub @target(scalar) static fun eqIgnoreCaseAscii(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires a.count <= 1_000_000_000 && b.count <= 1_000_000_000 } {
        if a.count != b.count { return false }
        for i in 0..a.count {
            if ASCII.lower(a[i]) != ASCII.lower(b[i]) { return false }
        }
        true
    }

    /// Case-insensitive equality of `buf[at..at+len)` with the already-lowercase literal `lowerLiteral`.
    pub static fun equalsIgnoringCase(_ buf: Span<u8>, at position: usize, len count: usize, _ lowerLiteral: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && count <= 1_000_000_000 && buf.count <= 1_000_000_000
    } {
        if count != lowerLiteral.count || position + count > buf.count { return false }
        ASCII.eqIgnoreCaseAscii(buf[position..(position + count)], lowerLiteral)
    }
}

test "ASCII single-proxy SIMD parity across empty, unaligned, odd tails (0,1,15,16,17,31,32,33,63,64,65)" {
    let hex: Span<u8> = "09afAF"
    var ok = true
    for i in 0..hex.count { ok = ok && ASCII.isHexDigit(hex[i]) }
    ok = ok && !ASCII.isHexDigit('G') && !ASCII.isHexDigit('/') && !ASCII.isHexDigit(':')
    ok = ok && ASCII.hexValue('9') == 9 && ASCII.hexValue('a') == 10 && ASCII.hexValue('F') == 15
    ok = ok && ASCII.lower('A') == 'a' && ASCII.lower('[') == '[' && ASCII.lower('@') == '@'
    ok = ok && ASCII.upper('z') == 'Z' && ASCII.upper('{') == '{' && ASCII.upper('`') == '`'
    let h: Span<u8> = "Content-LENGTH"
    ok = ok && ASCII.equalsIgnoringCase(h, at: 0, len: h.count, "content-length")
    ok = ok && !ASCII.equalsIgnoringCase(h, at: 0, len: 7, "content-length")
    expect(ok && ASCII.isJSONSpace('\n') && !ASCII.isJSONSpace(11) && ASCII.isHTTPSpace('\t') && !ASCII.isHTTPSpace('\n'))

    let lengths: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65]
    var buf = Span<u8>(stack: 66)
    var lo = Span<u8>(stack: 66)
    var up = Span<u8>(stack: 66)
    for li in 0..lengths.count {
        let n: usize = lengths[li]
        for k in 0..n {
            // Mix '@', 'A'..'Z', '[', '`', 'a'..'z', '{', digits, and punctuation (boundary chars around A/Z/a/z!)
            let b: u8 = ((32 +% ((k *% 7 +% 1) % 95)) as u8)
            buf[k] = b
            lo[k] = b
            up[k] = b
        }
        let s: Span<u8> = buf[0..n]
        var sLo: Span<u8> = lo[0..n]
        var sUp: Span<u8> = up[0..n]
        expect(ASCII.isAscii(s))
        ASCII.toLowerAscii(&sLo)
        ASCII.toUpperAscii(&sUp)
        for k in 0..n {
            expect(sLo[k] == ASCII.lower(s[k]) && sUp[k] == ASCII.upper(s[k]))
        }
        expect(ASCII.eqIgnoreCaseAscii(s, sLo) && ASCII.eqIgnoreCaseAscii(s, sUp) && ASCII.eqIgnoreCaseAscii(sLo, sUp))
        if n > 0 {
            let saved: u8 = buf[n - 1]
            buf[n - 1] = 0x80
            expect(!ASCII.isAscii(buf[0..n]))
            buf[n - 1] = saved
            // Unaligned offset +1 slice test
            if n >= 2 {
                expect(ASCII.isAscii(buf[1..n]))
                expect(ASCII.eqIgnoreCaseAscii(buf[1..n], lo[1..n]))
            }
        }
    }
}

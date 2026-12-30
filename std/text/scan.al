/// High-performance portable SWAR + hardware 128-bit `Simd16<u8>` byte scanner (`al.std.text.scan`)
/// — ported and improved from `AemiKernel` (`SWAR.swift`, `ByteScan.swift`, `AemiKernels+Find.swift`,
/// `AemiKernels+UTF8.swift`) into pure native `al`!
///
/// Architecture (ADR 0031):
/// - **SWAR (`u64`, 8 bytes/op):** Zero-setup portable bit-twiddling byte predicates (`lessThan`,
///   `equals`, `nonASCII`, `nonZeroLanes`, `equalLanes`, `neitherLanes`) — ideal for short runs (`< 32B`).
/// - **Hardware `Simd16<u8>` (`NEON` / `SSE4` / `WASM v128`, 16 bytes/op):** Native `UnsafeRawBuffer.loadSIMD16`
///   + `eqMask` + `movemask` + `Bits.trailingZeros32` for blazing-fast scanning of XML/HTML/SVG/JSON/CSV
///   delimiters (`<`, `&`, quotes, `>`, whitespace) and SIMD-accelerated XML 1.0 §2.2 character validation.
proven mod al.std.text.scan

use al.std.text.substring

/// Portable 8-byte SIMD-Within-A-Register (SWAR) predicates over little-endian `u64` words
/// (ported from `AemiKernel.SWAR` with FormalSAT `spec` contracts).
pub struct SWAR: Sendable {
    /// Broadcasts `byte` across all 8 lanes of a `u64`.
    pub static fun splat(_ byte: u8) -> u64
    spec {
        ensures (result & 0xFF) == (byte as u64)
        ensures ((result >> 56) & 0xFF) == (byte as u64)
    } { 0x0101_0101_0101_0101 *% (byte as u64) }

    /// `0x80` in the lowest byte lane `< n` (`n <= 0x80`); zero iff no lane `< n`.
    pub static fun lessThan(_ v: u64, _ n: u8) -> u64
    spec { ensures (result & 0x7F7F_7F7F_7F7F_7F7F) == 0 } {
        (v -% SWAR.splat(n)) & (~v) & 0x8080_8080_8080_8080
    }

    /// `0x80` in the lowest byte lane equal to `c`; zero iff no lane equals `c`.
    pub static fun equals(_ v: u64, _ c: u8) -> u64
    spec { ensures (result & 0x7F7F_7F7F_7F7F_7F7F) == 0 } {
        let x: u64 = v ^ SWAR.splat(c)
        (x -% 0x0101_0101_0101_0101) & (~x) & 0x8080_8080_8080_8080
    }

    /// `0x80` in every non-ASCII lane (`>= 0x80`), exact across all 8 lanes.
    pub static fun nonASCII(_ v: u64) -> u64
    spec { ensures (result & 0x7F7F_7F7F_7F7F_7F7F) == 0 } { v & 0x8080_8080_8080_8080 }

    /// `0x80` in every non-zero byte lane, exact across all 8 lanes (zero cross-lane borrow).
    pub static fun nonZeroLanes(_ v: u64) -> u64
    spec {
        ensures (result & 0x7F7F_7F7F_7F7F_7F7F) == 0
        ensures (v == 0) == (result == 0)
    } {
        let low: u64 = 0x7F7F_7F7F_7F7F_7F7F
        (((v & low) +% low) | v) & 0x8080_8080_8080_8080
    }

    /// `0x80` in every lane equal to `c`, exact across all 8 lanes.
    ///
    /// ```al
    /// let diff: u64 = ((0x41 ^ 0x3C) as u64) << 16
    /// let word: u64 = SWAR.splat(0x41) ^ diff
    /// SWAR.firstLane(SWAR.equalLanes(word, 0x3C)) == 2
    /// ```
    pub static fun equalLanes(_ v: u64, _ c: u8) -> u64
    spec { ensures (result & 0x7F7F_7F7F_7F7F_7F7F) == 0 } {
        (~SWAR.nonZeroLanes(v ^ SWAR.splat(c))) & 0x8080_8080_8080_8080
    }

    /// `0x80` in every lane equal to neither `a` nor `b`, exact across all 8 lanes.
    pub static fun neitherLanes(_ v: u64, _ a: u8, _ b: u8) -> u64
    spec { ensures (result & 0x7F7F_7F7F_7F7F_7F7F) == 0 } {
        SWAR.nonZeroLanes(v ^ SWAR.splat(a)) & SWAR.nonZeroLanes(v ^ SWAR.splat(b))
    }

    /// Returns byte index (`0..7`) of the lowest set lane in a non-zero SWAR mask (`8` if zero).
    pub static fun firstLane(_ mask: u64) -> u64 {
        let lo = (mask & 0xFFFF_FFFF) as u32
        if lo != 0 {
            return (Bits.trailingZeros32(lo) >> 3) as u64
        }
        let hi = (mask >> 32) as u32
        if hi != 0 {
            return (4 +% (Bits.trailingZeros32(hi) >> 3)) as u64
        }
        8
    }
}

/// Hardware `Simd16<u8>` (16 bytes/cycle) + SWAR (8 bytes/op) byte scanner over raw immutable memory
/// (ported from `AemiKernel.ByteScan` + `AemiKernels+Find`).
pub struct ByteScan: Sendable {
    /// Finds the first offset `>= start` in `ptr[start..end)` equal to `needle`, or `end` if absent.
    /// Uses 64B `movemask64` + 16B `Simd16<u8>` fast loops with overflow-free bounds.
    pub static fun findByte(_ ptr: u64, from start: u64, to end: u64, needle: u8) -> u64
    spec { effects unsafe } {
        if ptr == 0 || start >= end {
            return end
        }
        var p: u64 = start
        let vn = Simd16<u8>.splat(needle)
        while end -% p >= 64 limit 4_194_304 {
            let m0 = UnsafeRawBuffer.loadSIMD16(ptr, at: p).eqMask(vn)
            let m1 = UnsafeRawBuffer.loadSIMD16(ptr, at: p +% 16).eqMask(vn)
            let m2 = UnsafeRawBuffer.loadSIMD16(ptr, at: p +% 32).eqMask(vn)
            let m3 = UnsafeRawBuffer.loadSIMD16(ptr, at: p +% 48).eqMask(vn)
            if (m0 | m1 | m2 | m3).anyNonzero() { return p +% Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) }
            p +%= 64
        }
        while end -% p >= 16 limit 4 {
            let m: u32 = UnsafeRawBuffer.loadSIMD16(ptr, at: p).eqMask(vn).movemask()
            if m != 0 { return p +% (Bits.trailingZeros32(m) as u64) }
            p +%= 16
        }
        if end -% p >= 16 { return p }
        let bytes: *u8 = ptr
        while p < end limit 16 {
            if bytes[p] == needle { return p }
            p +%= 1
        }
        end
    }

    /// Finds the first offset `>= start` in `ptr[start..end)` equal to `n0` or `n1`, or `end` if absent.
    pub static fun findAny2(_ ptr: u64, from start: u64, to end: u64, _ n0: u8, _ n1: u8) -> u64
    spec { effects unsafe } {
        if ptr == 0 || start >= end {
            return end
        }
        var p: u64 = start
        let v0 = Simd16<u8>.splat(n0)
        let v1 = Simd16<u8>.splat(n1)
        while end -% p >= 16 limit 16_777_216 {
            let c: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            let m: u32 = (c.eqMask(v0) | c.eqMask(v1)).movemask()
            if m != 0 {
                return p +% (Bits.trailingZeros32(m) as u64)
            }
            p +%= 16
        }
        if end -% p >= 16 {
            return p
        }
        let bytes: *u8 = ptr
        while p < end limit 16 {
            let b: u8 = bytes[p]
            if b == n0 || b == n1 {
                return p
            }
            p +%= 1
        }
        end
    }

    /// Finds the first offset `>= start` in `ptr[start..end)` matching any of 4 stop bytes (`n0..n3`), or `end`.
    /// Powers zero-copy XML/HTML/SVG text & attribute fast-path scans (`&`, `\r`, `\n`, `\t`, `]` / `<`).
    pub static fun findAny4(_ ptr: u64, from start: u64, to end: u64, _ n0: u8, _ n1: u8, _ n2: u8, _ n3: u8) -> u64
    spec { effects unsafe } {
        if ptr == 0 || start >= end {
            return end
        }
        var p: u64 = start
        let v0 = Simd16<u8>.splat(n0)
        let v1 = Simd16<u8>.splat(n1)
        let v2 = Simd16<u8>.splat(n2)
        let v3 = Simd16<u8>.splat(n3)
        while end -% p >= 16 limit 16_777_216 {
            let c: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            let hit: Simd16<u8> = c.eqMask(v0) | c.eqMask(v1) | c.eqMask(v2) | c.eqMask(v3)
            let m: u32 = hit.movemask()
            if m != 0 {
                return p +% (Bits.trailingZeros32(m) as u64)
            }
            p +%= 16
        }
        if end -% p >= 16 {
            return p
        }
        let bytes: *u8 = ptr
        while p < end limit 16 {
            let b: u8 = bytes[p]
            if b == n0 || b == n1 || b == n2 || b == n3 {
                return p
            }
            p +%= 1
        }
        end
    }

    /// Skips a contiguous run of ASCII whitespace (`SP`, `HT`, `LF`, `CR`) 16 bytes at a time via `Simd16<u8>`.
    /// Never silently skips past an un-scanned tail (returns exact scan cursor `p` on cap).
    pub static fun skipSpaces(_ ptr: u64, from start: u64, to end: u64) -> u64
    spec { effects unsafe } {
        if ptr == 0 || start >= end {
            return start
        }
        var p: u64 = start
        let vSP = Simd16<u8>.splat(' ')
        let vHT = Simd16<u8>.splat('\t')
        let vLF = Simd16<u8>.splat('\n')
        let vCR = Simd16<u8>.splat('\r')
        while end -% p >= 16 limit 16_777_216 {
            let c: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            let wsMask: u32 = (c.eqMask(vSP) | c.eqMask(vHT) | c.eqMask(vLF) | c.eqMask(vCR)).movemask()
            let nonWs: u32 = (wsMask ^ 0xFFFF) & 0xFFFF
            if nonWs != 0 {
                return p +% (Bits.trailingZeros32(nonWs) as u64)
            }
            p +%= 16
        }
        if end -% p >= 16 {
            return p
        }
        let bytes: *u8 = ptr
        while p < end limit 16 {
            let b: u8 = bytes[p]
            if b != ' ' && b != '\t' && b != '\n' && b != '\r' {
                return p
            }
            p +%= 1
        }
        end
    }

    /// Scans 16 bytes at a time for any non-ASCII (`>= 0x80`) OR control byte (`< 0x20`) in `ptr[start..end)`.
    /// Uses a single unsigned range test `(c -% 0x20) >= 0x60` (`c.sub(0x20).min(0x60).eqMask(0x60)`), halving
    /// NEON horizontal reductions per 16-byte iteration vs separate `< 0x20` + `>= 0x80` passes.
    /// Used by `MarkupCodec.validateXML10` to validate pure-ASCII XML/SVG at ~16 bytes/cycle.
    pub static fun findControlOrNonASCII(_ ptr: u64, from start: u64, to end: u64) -> u64
    spec { effects unsafe } {
        if ptr == 0 || start >= end {
            return end
        }
        var p: u64 = start
        let v20 = Simd16<u8>.splat(0x20)
        let v60 = Simd16<u8>.splat(0x60)
        while end -% p >= 16 limit 16_777_216 {
            let c: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            // Byte `b` is printable ASCII (`0x20..0x7F`) iff `(b -% 0x20) < 0x60`,
            // i.e. `min(b -% 0x20, 0x60) != 0x60`. Single horizontal `umaxv` per 16 bytes.
            let badMask: u32 = c.sub(v20).min(v60).eqMask(v60).movemask()
            if badMask != 0 {
                return p +% (Bits.trailingZeros32(badMask) as u64)
            }
            p +%= 16
        }
        if end -% p >= 16 {
            return p
        }
        let bytes: *u8 = ptr
        while p < end limit 16 {
            let b: u8 = bytes[p]
            if b < 0x20 || b >= 0x80 {
                return p
            }
            p +%= 1
        }
        end
    }

    /// Safe zero-copy `Substring` slicing `src[start..end)` (bounds-clamped to `src.count`, `no_alloc`).
    pub static fun slice(_ src: Span<u8>, start: usize, end: usize) -> Substring
    spec { effects no_alloc, no_recursion } {
        let hi: usize = end <= src.count ? end : src.count
        let lo: usize = start <= hi ? start : hi
        Substring.fromRange(src, from: lo, to: hi)
    }

    /// Safe zero-copy `Substring` from `start` through the end of `src` (`no_alloc`).
    pub static fun restSlice(_ src: Span<u8>, from start: usize) -> Substring
    spec { effects no_alloc, no_recursion } {
        ByteScan.slice(src, start: start, end: src.count)
    }

    /// Safe single-proxy `@target(simd)` 64B `movemask64` + 16B `Simd16<u8>` byte search (`memchr`).
    pub @target(simd) static fun findByteSpan(_ src: Span<u8>, from start: usize, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000_000; ensures result <= src.count } {
        let count: usize = src.count
        var i: usize = start
        let vn = Simd16<u8>.splat(needle)
        while i + 64 <= count invariant i <= count limit count - i {
            let m0 = Simd16<u8>.load(src, at: i).eqMask(vn)
            let m1 = Simd16<u8>.load(src, at: i + 16).eqMask(vn)
            let m2 = Simd16<u8>.load(src, at: i + 32).eqMask(vn)
            let m3 = Simd16<u8>.load(src, at: i + 48).eqMask(vn)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let hit: usize = i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return hit <= count ? hit : count
            }
            i += 64
        }
        while i + 16 <= count invariant i <= count limit 4 {
            let m: u32 = Simd16<u8>.load(src, at: i).eqMask(vn).movemask()
            if m != 0 {
                let hit: usize = i +% (Bits.trailingZeros32(m) as usize)
                return hit <= count ? hit : count
            }
            i += 16
        }
        while i < count invariant i <= count limit 16 {
            if src[i] == needle { return i }
            i += 1
        }
        count
    }

    /// Safe single-proxy `@target(scalar)` fallback for `findByteSpan`.
    pub @target(scalar) static fun findByteSpan(_ src: Span<u8>, from start: usize, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000_000; ensures result <= src.count } {
        var i: usize = start
        while i < src.count invariant i <= src.count limit src.count - i {
            if src[i] == needle { return i }
            i += 1
        }
        src.count
    }

    /// Safe single-proxy `@target(simd)` 64B `movemask64` + 16B `Simd16<u8>` ASCII whitespace skipper (`SP`, `HT`, `LF`, `CR`).
    pub @target(simd) static fun skipWhitespace(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000_000; ensures result <= src.count } {
        let count: usize = src.count
        var i: usize = start
        let vSP = Simd16<u8>.splat(' ')
        let vHT = Simd16<u8>.splat('\t')
        let vLF = Simd16<u8>.splat('\n')
        let vCR = Simd16<u8>.splat('\r')
        let vFF = Simd16<u8>.splat(0xFF)
        while i + 64 <= count invariant i <= count limit count - i {
            let c0 = Simd16<u8>.load(src, at: i)
            let c1 = Simd16<u8>.load(src, at: i + 16)
            let c2 = Simd16<u8>.load(src, at: i + 32)
            let c3 = Simd16<u8>.load(src, at: i + 48)
            let n0 = (c0.eqMask(vSP) | c0.eqMask(vHT) | c0.eqMask(vLF) | c0.eqMask(vCR)) ^ vFF
            let n1 = (c1.eqMask(vSP) | c1.eqMask(vHT) | c1.eqMask(vLF) | c1.eqMask(vCR)) ^ vFF
            let n2 = (c2.eqMask(vSP) | c2.eqMask(vHT) | c2.eqMask(vLF) | c2.eqMask(vCR)) ^ vFF
            let n3 = (c3.eqMask(vSP) | c3.eqMask(vHT) | c3.eqMask(vLF) | c3.eqMask(vCR)) ^ vFF
            if (n0 | n1 | n2 | n3).anyNonzero() {
                let hit: usize = i +% (Bits.trailingZeros64(n0.movemask64(n1, n2, n3)) as usize)
                return hit <= count ? hit : count
            }
            i += 64
        }
        while i + 16 <= count invariant i <= count limit 4 {
            let c = Simd16<u8>.load(src, at: i)
            let wsMask: u32 = (c.eqMask(vSP) | c.eqMask(vHT) | c.eqMask(vLF) | c.eqMask(vCR)).movemask()
            let nonWs: u32 = (wsMask ^ 0xFFFF) & 0xFFFF
            if nonWs != 0 {
                let hit: usize = i +% (Bits.trailingZeros32(nonWs) as usize)
                return hit <= count ? hit : count
            }
            i += 16
        }
        while i < count invariant i <= count limit 16 {
            let b: u8 = src[i]
            if b != ' ' && b != '\t' && b != '\n' && b != '\r' { return i }
            i += 1
        }
        count
    }

    /// Safe single-proxy `@target(scalar)` fallback for `skipWhitespace`.
    pub @target(scalar) static fun skipWhitespace(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000_000; ensures result <= src.count } {
        var i: usize = start
        while i < src.count invariant i <= src.count limit src.count - i {
            let b: u8 = src[i]
            if b != ' ' && b != '\t' && b != '\n' && b != '\r' { return i }
            i += 1
        }
        src.count
    }

    /// Safe single-proxy `@target(simd)` 64B `movemask64` + 16B `Simd16<u8>` byte counter (`popcount64`).
    pub @target(simd) static fun countByte(_ src: Span<u8>, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000; ensures result <= src.count } {
        let count: usize = src.count
        var hits: usize = 0
        var i: usize = 0
        let vn = Simd16<u8>.splat(needle)
        while i + 64 <= count invariant i <= count && hits <= i limit count - i {
            let m: u64 = Simd16<u8>.load(src, at: i).eqMask(vn).movemask64(
                Simd16<u8>.load(src, at: i + 16).eqMask(vn),
                Simd16<u8>.load(src, at: i + 32).eqMask(vn),
                Simd16<u8>.load(src, at: i + 48).eqMask(vn)
            )
            let c = Bits.popcount64(m) as usize
            hits += c <= 64 ? c : 64
            i += 64
        }
        while i + 16 <= count invariant i <= count && hits <= i limit 4 {
            let c = Bits.popcount32(Simd16<u8>.load(src, at: i).eqMask(vn).movemask() & 0xFFFF) as usize
            hits += c <= 16 ? c : 16
            i += 16
        }
        while i < count invariant i <= count && hits <= i limit 16 {
            if src[i] == needle { hits += 1 }
            i += 1
        }
        hits
    }

    /// Safe single-proxy `@target(scalar)` fallback for `countByte`.
    pub @target(scalar) static fun countByte(_ src: Span<u8>, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000; ensures result <= src.count } {
        var hits: usize = 0
        for i in 0..src.count {
            if src[i] == needle { hits += 1 }
        }
        hits
    }

    /// Safe `Simd16<u8>`-accelerated zero-copy `Substring` from `start` up to the first `needle` byte (or end of `src`).
    pub static fun takeUntilByte(_ src: Span<u8>, from start: usize, needle: u8) -> Substring
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 } {
        let lo: usize = start <= src.count ? start : src.count
        let hit: usize = ByteScan.findByteSpan(src, from: lo, needle: needle)
        ByteScan.slice(src, start: lo, end: hit)
    }

    /// Safe `Simd16<u8>`-accelerated zero-copy `Substring` from `start` up to the first `n0` or `n1` byte (or end of `src`).
    pub static fun takeUntilAny2(_ src: Span<u8>, from start: usize, _ n0: u8, _ n1: u8) -> Substring
    spec { effects no_alloc, no_recursion } {
        let lo: usize = start <= src.count ? start : src.count
        if lo >= src.count { return Substring.fromRange(src, from: lo, to: lo) }
        let hit = unsafe { ByteScan.findAny2(src.rawPtr as u64, from: lo as u64, to: src.count as u64, n0, n1) } as usize
        ByteScan.slice(src, start: lo, end: hit)
    }

    /// Safe `Simd16<u8>`-accelerated whitespace skipper returning the zero-copy trailing `Substring` after leading ASCII spaces.
    pub static fun skipSpacesSlice(_ src: Span<u8>, from start: usize) -> Substring
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 } {
        let lo: usize = start <= src.count ? start : src.count
        let next: usize = ByteScan.skipWhitespace(src, from: lo)
        ByteScan.restSlice(src, from: next)
    }
}

suite "al.std.text.scan SWAR and Simd16<u8> high-performance byte scanners" {
    test "Simd16 findByte, findByteSpan, skipWhitespace, countByte, findAny4, findControlOrNonASCII & odd-tail parity" {
        var data = Span<u8>(stack: 96)
        for i in 0..96 { data[i] = 'A' }
        for i in 0..20 { data[i] = ' ' }
        data[37] = '<'
        data[53] = '&'
        data[79] = 0x07
        let buf: u64 = data.rawPtr
        let s0: u64 = unsafe { ByteScan.skipSpaces(buf, from: 0, to: 96) }
        let f1: u64 = unsafe { ByteScan.findByte(buf, from: 0, to: 96, needle: '<') }
        let f2: u64 = unsafe { ByteScan.findAny4(buf, from: 38, to: 96, '&', '\r', '\n', '\t') }
        let f3: u64 = unsafe { ByteScan.findControlOrNonASCII(buf, from: 0, to: 96) }
        let sw: u64 = SWAR.equals(0x4141_3C41_4141_4141, '<')
        expect(s0 == 20 && f1 == 37 && f2 == 53 && f3 == 79 && SWAR.firstLane(sw) == 5)

        // Single-proxy 64B movemask64 parity across all chunk boundaries (0..257) + unaligned slices
        let lens: Span<usize> = [0, 1, 15, 16, 31, 32, 63, 64, 65, 127, 128, 129, 257]
        var scratch = Span<u8>(stack: 257)
        for li in 0..lens.count {
            let n: usize = lens[li]
            for k in 0..n { scratch[k] = (k % 5 == 0) ? 'x' : ' ' }
            let s: Span<u8> = scratch[0..n]
            var refCount: usize = 0
            for k in 0..n { if s[k] == 'x' { refCount += 1 } }
            expect(ByteScan.countByte(s, needle: 'x') == refCount)
            expect(ByteScan.findByteSpan(s, from: 0, needle: 'z') == n)
            if n > 0 {
                expect(ByteScan.findByteSpan(s, from: 0, needle: 'x') == 0)
                expect(ByteScan.skipWhitespace(s, from: 0) == 0)
                if n >= 2 {
                    let expectedWs: usize = n > 5 ? 5 : n
                    expect(ByteScan.skipWhitespace(s, from: 1) == expectedWs)
                    expect(ByteScan.findByteSpan(s, from: 1, needle: 'x') == expectedWs)
                }
            }
            // All-spaces buffer up to n-1 with marker at n-1 tests 64B/128B/256B skipWhitespace crossing
            for k in 0..n { scratch[k] = (k + 1 == n) ? '!' : ' ' }
            let wsSpan: Span<u8> = scratch[0..n]
            expect(ByteScan.skipWhitespace(wsSpan, from: 0) == (n > 0 ? (n - 1) : 0))
            expect(ByteScan.findByteSpan(wsSpan, from: 0, needle: '!') == (n > 0 ? (n - 1) : 0))
        }
    }
}

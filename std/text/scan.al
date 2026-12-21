/// High-performance portable SWAR + hardware 128-bit `Simd16<u8>` byte scanner (`al.std.text.scan`)
/// — ported and improved from `AemiKernel` (`SWAR.swift`, `ByteScan.swift`, `AemiKernels+Find.swift`,
/// `AemiKernels+UTF8.swift`) into pure native `al`!
///
/// Architecture (ADR 0031):
/// - **SWAR (`u64`, 8 bytes/op):** Zero-setup portable bit-twiddling byte predicates (`lessThan`,
///   `equals`, `nonASCII`, `nonZeroLanes`, `equalLanes`, `neitherLanes`) — ideal for short runs (`< 32B`).
/// - **Hardware `Simd16<u8>` (`NEON` / `SSE4` / `WASM v128`, 16 bytes/op):** Native `UnsafeRawBuffer.loadSIMD16`
///   + `eq_mask` + `movemask` + `Bits.trailingZeros32` for blazing-fast scanning of XML/HTML/SVG/JSON/CSV
///   delimiters (`<`, `&`, quotes, `>`, whitespace) and SIMD-accelerated XML 1.0 §2.2 character validation!
mod al.std.text.scan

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

    /// `0x80` in every non-zero byte lane, exact across all 8 lanes (zero cross-lane borrow!).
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
        let lo: u32 = (mask & 0xFFFF_FFFF) as u32
        if lo != 0 {
            return (Bits.trailingZeros32(lo) >> 3) as u64
        }
        let hi: u32 = (mask >> 32) as u32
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
    /// Uses overflow-free `end -% p >= 16` and never silently skips past loop cap (returns `p` on cap).
    pub static fun findByte(_ ptr: u64, from start: u64, to end: u64, needle: u8) -> u64
    spec { effects unsafe } {
        if ptr == 0 || start >= end {
            return end
        }
        var p: u64 = start
        let vn: Simd16<u8> = Simd16<u8>.splat(needle)
        for end -% p >= 16 limit 16_777_216 {
            let chunk: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            let m: u32 = chunk.eq_mask(vn).movemask()
            if m != 0 {
                return p +% (Bits.trailingZeros32(m) as u64)
            }
            p = p +% 16
        }
        if end -% p >= 16 {
            return p
        }
        for p < end limit 16 {
            if UnsafeRawBuffer.load<u8>(ptr, at: p) == needle {
                return p
            }
            p = p +% 1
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
        let v0: Simd16<u8> = Simd16<u8>.splat(n0)
        let v1: Simd16<u8> = Simd16<u8>.splat(n1)
        for end -% p >= 16 limit 16_777_216 {
            let c: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            let m: u32 = (c.eq_mask(v0) | c.eq_mask(v1)).movemask()
            if m != 0 {
                return p +% (Bits.trailingZeros32(m) as u64)
            }
            p = p +% 16
        }
        if end -% p >= 16 {
            return p
        }
        for p < end limit 16 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: p)
            if b == n0 || b == n1 {
                return p
            }
            p = p +% 1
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
        let v0: Simd16<u8> = Simd16<u8>.splat(n0)
        let v1: Simd16<u8> = Simd16<u8>.splat(n1)
        let v2: Simd16<u8> = Simd16<u8>.splat(n2)
        let v3: Simd16<u8> = Simd16<u8>.splat(n3)
        for end -% p >= 16 limit 16_777_216 {
            let c: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            let hit: Simd16<u8> = c.eq_mask(v0) | c.eq_mask(v1) | c.eq_mask(v2) | c.eq_mask(v3)
            let m: u32 = hit.movemask()
            if m != 0 {
                return p +% (Bits.trailingZeros32(m) as u64)
            }
            p = p +% 16
        }
        if end -% p >= 16 {
            return p
        }
        for p < end limit 16 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: p)
            if b == n0 || b == n1 || b == n2 || b == n3 {
                return p
            }
            p = p +% 1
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
        let vSP: Simd16<u8> = Simd16<u8>.splat(0x20)
        let vHT: Simd16<u8> = Simd16<u8>.splat(0x09)
        let vLF: Simd16<u8> = Simd16<u8>.splat(0x0A)
        let vCR: Simd16<u8> = Simd16<u8>.splat(0x0D)
        for end -% p >= 16 limit 16_777_216 {
            let c: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            let wsMask: u32 = (c.eq_mask(vSP) | c.eq_mask(vHT) | c.eq_mask(vLF) | c.eq_mask(vCR)).movemask()
            let nonWs: u32 = (wsMask ^ 0xFFFF) & 0xFFFF
            if nonWs != 0 {
                return p +% (Bits.trailingZeros32(nonWs) as u64)
            }
            p = p +% 16
        }
        if end -% p >= 16 {
            return p
        }
        for p < end limit 16 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: p)
            if b != 0x20 && b != 0x09 && b != 0x0A && b != 0x0D {
                return p
            }
            p = p +% 1
        }
        end
    }

    /// Scans 16 bytes at a time for any non-ASCII (`>= 0x80`) OR control byte (`< 0x20`) in `ptr[start..end)`.
    /// Uses a single unsigned range test `(c -% 0x20) >= 0x60` (`c.sub(0x20).min(0x60).eq_mask(0x60)`), halving
    /// NEON horizontal reductions per 16-byte iteration vs separate `< 0x20` + `>= 0x80` passes!
    /// Used by `MarkupCodec.validateXML10` to validate pure-ASCII XML/SVG at ~16 bytes/cycle!
    pub static fun findControlOrNonASCII(_ ptr: u64, from start: u64, to end: u64) -> u64
    spec { effects unsafe } {
        if ptr == 0 || start >= end {
            return end
        }
        var p: u64 = start
        let v20: Simd16<u8> = Simd16<u8>.splat(0x20)
        let v60: Simd16<u8> = Simd16<u8>.splat(0x60)
        for end -% p >= 16 limit 16_777_216 {
            let c: Simd16<u8> = UnsafeRawBuffer.loadSIMD16(ptr, at: p)
            // Byte `b` is printable ASCII (`0x20..0x7F`) iff `(b -% 0x20) < 0x60`,
            // i.e. `min(b -% 0x20, 0x60) != 0x60`. Single horizontal `umaxv` per 16 bytes!
            let badMask: u32 = c.sub(v20).min(v60).eq_mask(v60).movemask()
            if badMask != 0 {
                return p +% (Bits.trailingZeros32(badMask) as u64)
            }
            p = p +% 16
        }
        if end -% p >= 16 {
            return p
        }
        for p < end limit 16 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: p)
            if b < 0x20 || b >= 0x80 {
                return p
            }
            p = p +% 1
        }
        end
    }
}

suite "al.std.text.scan SWAR and Simd16<u8> high-performance byte scanners" {
    test "Simd16 findByte, findAny4, skipSpaces, findControlOrNonASCII, and SWAR match exact offsets" {
        let buf: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 96) }
        defer {
            unsafe { UnsafeRawBuffer.free(buf) }
        }
        for i in 0..96 {
            unsafe { UnsafeRawBuffer.store<u8>(buf, at: i as u64, 65) }
        }
        for i in 0..20 {
            unsafe { UnsafeRawBuffer.store<u8>(buf, at: i as u64, 32) }
        }
        unsafe { UnsafeRawBuffer.store<u8>(buf, at: 37, 60) }
        unsafe { UnsafeRawBuffer.store<u8>(buf, at: 53, 38) }
        unsafe { UnsafeRawBuffer.store<u8>(buf, at: 79, 0x07) }
        let s0: u64 = unsafe { ByteScan.skipSpaces(buf, from: 0, to: 96) }
        let f1: u64 = unsafe { ByteScan.findByte(buf, from: 0, to: 96, needle: 60) }
        let f2: u64 = unsafe { ByteScan.findAny4(buf, from: 38, to: 96, 38, 13, 10, 9) }
        let f3: u64 = unsafe { ByteScan.findControlOrNonASCII(buf, from: 0, to: 96) }
        let sw: u64 = SWAR.equals(0x4141_3C41_4141_4141, 0x3C)
        expect(s0 == 20)
        expect(f1 == 37)
        expect(f2 == 53)
        expect(f3 == 79)
        expect(SWAR.firstLane(sw) == 5)
    }
}

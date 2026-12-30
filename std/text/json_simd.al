/// `al` **Hardware-SIMD 64-Byte `vqtbl1q` + `movemask64` + `PMULL` (`Bits.clmul64`) JSON Structural Scanner
/// & Streaming `JSONBitmaskCursor`** (`std/text/json_simd.al`, `proven mod`, `effects no_alloc, no_recursion`).
///
/// Implements Langdale & Lemire's (`simdjson`, VLDB 2019) branchless 64-byte SIMD JSON pipeline:
///   - **Zero-collision 7-bit 2-`vqtbl1q` nibble classification** simultaneously classifies `"`, `\`,
///     `{ } [ ] : ,`, and RFC 8259 whitespace (`SP`, `HTAB`, `LF`, `CR`), plus control `< 0x20` and non-ASCII.
///   - **Fused Stage-1 `nextBlock`:** emits `tokBits` (every token start `{ } [ ] : ,`, opening `"`, scalar start),
///     `closeQt`, `bsInStr`, `hasBadCtrl`, and `sawNonAscii` per 64-byte window in registers (zero `u32[]` staging!).
///   - **Guard-page-safe tail staging:** copies `< 64 B` final tails into a zeroed `Span<u8>(stack: 64)`
///     so unpadded buffers ending at `mmap` guard pages NEVER over-read or fault.
///
/// ```al
/// let sample: Span<u8> = b"{\"k\":\"a\\\"b\",\"n\":1}"
/// let fast: u64 = JsonBitmaskScanner.scanBitmask64(sample, salt: 7)
/// let refV: u64 = JsonBitmaskScanner.scanScalarRef(sample, salt: 7)
/// expect(fast == refV)
/// ```
proven mod al.std.text.json_simd

/// Streaming 64-byte Stage-1 SIMD structural cursor (`proven`, `no_alloc`, `mmap` guard-page safe).
pub struct JSONBitmaskCursor: Sendable {
    /// EDP-calibrated crossover below which tiny payloads stay on the zero-setup scalar/SWAR path.
    pub static let simdMinBytes: usize = 64
    /// Inclusive start byte offset of the current 64-byte window.
    pub var blockBase: usize
    /// Exclusive end byte offset of the current window (`<= limit`).
    pub var blockEnd: usize
    /// Token-start bitmask in `[blockBase..blockEnd)`: `{ } [ ] : ,`, opening `"`, and scalar starts outside strings.
    pub var tokBits: u64
    /// Unescaped closing quote `"` positions inside `[blockBase..blockEnd)`.
    pub var closeQt: u64
    /// Backslash `\` positions inside strings within `[blockBase..blockEnd)`.
    pub var bsInStr: u64
    /// Carry bitmask (`0` or `~0`) indicating whether byte 63 of the previous block ended inside a string.
    pub var prevInStr: u64
    /// Carry bit (`0` or `1`) indicating whether byte 63 of the previous block ended an odd backslash run.
    pub var prevEsc: u64
    /// Carry bit (`0` or `1`) indicating whether byte 63 of the previous block was a non-quoted scalar byte.
    pub var prevScalar: u64
    /// `true` iff any raw control byte `< 0x20` occurred inside a string in the current window.
    pub var hasBadCtrl: bool
    /// Sticky `true` iff any byte `>= 0x80` was encountered in any refilled window.
    pub var sawNonAscii: bool

    /// Initializes an empty cursor positioned at offset `0`.
    pub static fun begin() -> JSONBitmaskCursor
    spec { effects no_alloc, no_recursion } {
        JSONBitmaskCursor(
            blockBase: 0, blockEnd: 0, tokBits: 0, closeQt: 0, bsInStr: 0,
            prevInStr: 0, prevEsc: 0, prevScalar: 0, hasBadCtrl: false, sawNonAscii: false
        )
    }

    @inline(always)
    private static fun classify7(_ v: Simd16<u8>, _ loLut: Simd16<u8>, _ hiLut: Simd16<u8>, _ loMask: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        loLut.tbl(v.and(loMask)).and(hiLut.tbl(v.shr(4)))
    }

    @inline(always)
    private mutating fun loadFourVectors(
        _ v0: Simd16<u8>,
        _ v1: Simd16<u8>,
        _ v2: Simd16<u8>,
        _ v3: Simd16<u8>,
        validMask: u64
    )
    spec { effects no_alloc, no_recursion } {
        // Zero-collision 7-bit nibble LUT across all 256 bytes:
        //   0x80='"', 0x40='\', 0x20=',', 0x10=':', 0x08='[]{}', 0x04='\t\n\r', 0x02=' '
        let loLutBytes: Span<u8> = [0x02, 0, 0x80, 0, 0, 0, 0, 0, 0, 0x04, 0x14, 0x08, 0x60, 0x0C, 0, 0]
        let hiLutBytes: Span<u8> = [0x04, 0, 0xA2, 0x10, 0, 0x48, 0, 0x08, 0, 0, 0, 0, 0, 0, 0, 0]
        let loLut: Simd16<u8> = Simd16<u8>.load(loLutBytes, at: 0)
        let hiLut: Simd16<u8> = Simd16<u8>.load(hiLutBytes, at: 0)
        let loMask: Simd16<u8> = Simd16<u8>.splat(0x0F)
        let vE0: Simd16<u8> = Simd16<u8>.splat(0xE0)
        let vZero: Simd16<u8> = Simd16<u8>.zero()
        let c0: Simd16<u8> = JSONBitmaskCursor.classify7(v0, loLut, hiLut, loMask)
        let c1: Simd16<u8> = JSONBitmaskCursor.classify7(v1, loLut, hiLut, loMask)
        let c2: Simd16<u8> = JSONBitmaskCursor.classify7(v2, loLut, hiLut, loMask)
        let c3: Simd16<u8> = JSONBitmaskCursor.classify7(v3, loLut, hiLut, loMask)
        let qt: u64 = c0.movemask64(c1, c2, c3)
        let bs: u64 = c0.shl(1).movemask64(c1.shl(1), c2.shl(1), c3.shl(1))
        let sm: u64 = c0.shl(2).or(c0.shl(3)).or(c0.shl(4)).movemask64(
            c1.shl(2).or(c1.shl(3)).or(c1.shl(4)),
            c2.shl(2).or(c2.shl(3)).or(c2.shl(4)),
            c3.shl(2).or(c3.shl(3)).or(c3.shl(4))
        )
        let ws: u64 = c0.shl(5).or(c0.shl(6)).movemask64(
            c1.shl(5).or(c1.shl(6)),
            c2.shl(5).or(c2.shl(6)),
            c3.shl(5).or(c3.shl(6))
        )
        var escMask: u64 = self.prevEsc & 1
        var nextEscVal: u64 = 0
        if bs != 0 {
            var nextEsc: Span<u64> = [0]
            escMask = JsonBitmaskScanner.computeEscapedMask(bs: bs, prevEscaped: self.prevEsc, &nextEsc)
            nextEscVal = nextEsc[0]
        }
        let unescQt: u64 = qt & (~escMask)
        let inStr: u64 = Bits.clmul64(unescQt, 0xFFFF_FFFF_FFFF_FFFF) ^ self.prevInStr
        let scalar: u64 = (~(sm | ws)) & (~inStr) & (~unescQt)
        let scalarStart: u64 = scalar & (~((scalar << 1) | self.prevScalar))
        let ctrlAny: bool = v0.and(vE0).eqMask(vZero).or(v1.and(vE0).eqMask(vZero))
            .or(v2.and(vE0).eqMask(vZero)).or(v3.and(vE0).eqMask(vZero)).anyNonzero()
        var badCtrl = false
        if ctrlAny {
            let ctrl: u64 = v0.and(vE0).eqMask(vZero).movemask64(
                v1.and(vE0).eqMask(vZero), v2.and(vE0).eqMask(vZero), v3.and(vE0).eqMask(vZero)
            )
            badCtrl = ((ctrl & inStr) & validMask) != 0
        }
        if v0.or(v1).or(v2).or(v3).and(Simd16<u8>.splat(0x80)).anyNonzero() {
            self.sawNonAscii = true
        }
        self.tokBits = ((sm & (~inStr)) | (unescQt & inStr) | scalarStart) & validMask
        self.closeQt = (unescQt & (~inStr)) & validMask
        self.bsInStr = (bs & inStr) & validMask
        self.hasBadCtrl = badCtrl
        self.prevScalar = scalar >> 63
        self.prevInStr = ((inStr as i64) >> 63) as u64
        self.prevEsc = nextEscVal
    }

    /// Refills the cursor with the 64-byte block starting at `base` (`<= limit`).
    /// Stages `< 64 B` final tails into a zeroed `Span<u8>(stack: 64)` — zero over-read past `buf.count`.
    @inline(always)
    pub mutating fun refill(_ buf: Span<u8>, at base: usize, end limit: usize)
    spec {
        effects no_alloc, no_recursion
        requires base <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        self.blockBase = base
        if base >= limit {
            self.blockEnd = base
            self.tokBits = 0
            self.closeQt = 0
            self.bsInStr = 0
            self.hasBadCtrl = false
            return
        }
        let rem: usize = limit - base
        if rem >= 64 {
            self.blockEnd = base + 64
            let v0: Simd16<u8> = Simd16<u8>.load(buf, at: base)
            let v1: Simd16<u8> = Simd16<u8>.load(buf, at: base + 16)
            let v2: Simd16<u8> = Simd16<u8>.load(buf, at: base + 32)
            let v3: Simd16<u8> = Simd16<u8>.load(buf, at: base + 48)
            self.loadFourVectors(v0, v1, v2, v3, validMask: 0xFFFF_FFFF_FFFF_FFFF)
            return
        }
        self.blockEnd = limit
        var tail = Span<u8>(stack: 64)
        for i in 0..rem { tail[i] = buf[base + i] }
        for i in rem..64 { tail[i] = 0 }
        let v0: Simd16<u8> = Simd16<u8>.load(tail, at: 0)
        let v1: Simd16<u8> = Simd16<u8>.load(tail, at: 16)
        let v2: Simd16<u8> = Simd16<u8>.load(tail, at: 32)
        let v3: Simd16<u8> = Simd16<u8>.load(tail, at: 48)
        self.loadFourVectors(v0, v1, v2, v3, validMask: (1 << (rem as u64)) -% 1)
    }

    /// Returns the exact closing `"` offset of an unescaped, control-free in-block string opening at `quotePos`, or `0`.
    @inline(always)
    pub fun findPlainStringEnd(at quotePos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if self.hasBadCtrl || quotePos < self.blockBase || quotePos >= self.blockEnd { return 0 }
        let bit = (quotePos -% self.blockBase) as u64
        if bit >= 63 { return 0 }
        let afterOpen: u64 = 0xFFFF_FFFF_FFFF_FFFF << (bit +% 1)
        let nc: u64 = self.closeQt & afterOpen
        if nc == 0 || (self.bsInStr & ((nc -% 1) & afterOpen)) != 0 { return 0 }
        self.blockBase +% (Bits.trailingZeros64(nc) as usize)
    }

    /// Extracts structural token offsets (`{ } [ ] : ,`, opening `"`, scalar starts) into `outIdx[0..cap)`.
    /// Uses guard-page-safe 64-byte tail staging. Returns total indices written (or `cap + 1` on overflow).
    pub static fun indexStructurals(_ buf: Span<u8>, outIdx: inout Span<u32>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires buf.count <= 1_000_000_000 && outIdx.count <= 1_000_000_000
    } {
        let n: usize = buf.count
        var cur: JSONBitmaskCursor = JSONBitmaskCursor.begin()
        var outCount: usize = 0
        var base: usize = 0
        let blocks: usize = n / 64 + 1
        for _ in 0..blocks {
            if base >= n { break }
            cur.refill(buf, at: base, end: n)
            var bits: u64 = cur.tokBits
            for _s in 0..64 {
                if bits == 0 { break }
                if outCount >= outIdx.count { return outIdx.count + 1 }
                outIdx[outCount] = (base +% (Bits.trailingZeros64(bits) as usize)) as u32
                outCount += 1
                bits &= bits -% 1
            }
            base += 64
        }
        outCount
    }
}

/// Hardware-SIMD 64-byte `tbl` + `movemask64` + `PMULL` JSON structural scanner (`proven`, zero heap).
pub struct JsonBitmaskScanner: Sendable {
    /// Returns `true` iff `b` is one of the 6 JSON structural punctuation bytes `{ } [ ] : ,`.
    pub static fun isStructural(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        b == '{' || b == '}' || b == '[' || b == ']' || b == ':' || b == ','
    }

    /// Computes prefix-XOR of a 64-bit quote bitmask via 1-instruction `Bits.clmul64` (`PMULL` / `PCLMULQDQ`).
    pub static fun prefixXor64(_ mask: u64) -> u64 spec { effects no_alloc, no_recursion } {
        Bits.clmul64(mask, 0xFFFF_FFFF_FFFF_FFFF)
    }

    /// Computes the exact bitmask of **escaped byte positions** inside a 64-byte block given the
    /// backslash bitmask `bs` and `prevEscaped` (`0` or `1` carry from byte 63 of the prior block).
    pub static fun computeEscapedMask(bs: u64, prevEscaped: u64, outNextEsc: inout Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires outNextEsc.count >= 1 } {
        if bs == 0 {
            outNextEsc[0] = 0
            return prevEscaped & 1
        }
        let bsUnesc: u64 = bs & (~(prevEscaped & 1))
        let starts: u64 = bsUnesc & (~(bsUnesc << 1))
        let evenBits: u64 = 0x5555_5555_5555_5555
        let oddBits: u64 = 0xAAAA_AAAA_AAAA_AAAA
        let evenCarries: u64 = bsUnesc +% (starts & evenBits)
        let oddCarries: u64 = bsUnesc +% (starts & oddBits)
        let oddLenEnds: u64 = ((evenCarries & (~bsUnesc)) & oddBits) | ((oddCarries & (~bsUnesc)) & evenBits)
        outNextEsc[0] = oddCarries < bsUnesc ? 1 : 0
        oddLenEnds | (prevEscaped & 1)
    }

    private static fun scanScalarRange(_ buf: Span<u8>, from: usize, to: usize, st: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires from <= to && to <= buf.count && st.count >= 5 } {
        var inS: bool = (st[3] & 1) != 0
        var esc: bool = (st[4] & 1) != 0
        for p in from..to {
            let b: u8 = buf[p]
            if inS {
                if esc {
                    esc = false
                } else if b == '\\' {
                    esc = true
                } else if b == '"' {
                    inS = false
                    st[1] +%= 1
                }
            } else if b == '"' {
                inS = true
            } else if JsonBitmaskScanner.isStructural(b) {
                st[0] +%= 1
                st[2] = (st[2] *% 31) +% (b as u64) +% (p as u64)
            }
        }
        st[3] = inS ? 0xFFFF_FFFF_FFFF_FFFF : 0
        st[4] = esc ? 1 : 0
    }

    /// Exact scalar reference scanner matching `Benchmarks/cross_lang/bench.al` `scanJson` bit-for-bit.
    pub static fun scanScalarRef(_ buf: Span<u8>, salt: u64) -> u64 spec { effects no_alloc, no_recursion } {
        var st: Span<u64> = [0, 0, salt, 0, 0]
        JsonBitmaskScanner.scanScalarRange(buf, from: 0, to: buf.count, &st)
        (st[0] << 32) ^ (st[1] << 16) ^ (st[2] & 0xFFFF)
    }

    private static fun classify16(_ v: Simd16<u8>, _ loLut: Simd16<u8>, _ hiLut: Simd16<u8>, _ loMask: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        loLut.tbl(v.and(loMask)).and(hiLut.tbl(v.shr(4)))
    }

    private static fun processBlock64(_ buf: Span<u8>, base: usize, _ loLut: Simd16<u8>, _ hiLut: Simd16<u8>, _ loMask: Simd16<u8>, st: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires base +% 64 <= buf.count && st.count >= 5 } {
        let c0: Simd16<u8> = JsonBitmaskScanner.classify16(Simd16<u8>.load(buf, at: base), loLut, hiLut, loMask)
        let c1: Simd16<u8> = JsonBitmaskScanner.classify16(Simd16<u8>.load(buf, at: base +% 16), loLut, hiLut, loMask)
        let c2: Simd16<u8> = JsonBitmaskScanner.classify16(Simd16<u8>.load(buf, at: base +% 32), loLut, hiLut, loMask)
        let c3: Simd16<u8> = JsonBitmaskScanner.classify16(Simd16<u8>.load(buf, at: base +% 48), loLut, hiLut, loMask)
        let qt: u64 = c0.movemask64(c1, c2, c3)
        let bs: u64 = c0.shl(1).movemask64(c1.shl(1), c2.shl(1), c3.shl(1))
        let sm: u64 = c0.shl(2).or(c0.shl(3)).or(c0.shl(4)).movemask64(
            c1.shl(2).or(c1.shl(3)).or(c1.shl(4)),
            c2.shl(2).or(c2.shl(3)).or(c2.shl(4)),
            c3.shl(2).or(c3.shl(3)).or(c3.shl(4))
        )
        var nextEsc: Span<u64> = [0]
        let escMask: u64 = JsonBitmaskScanner.computeEscapedMask(bs: bs, prevEscaped: st[4], &nextEsc)
        let unescQt: u64 = qt & (~escMask)
        let inStrMask: u64 = Bits.clmul64(unescQt, 0xFFFF_FFFF_FFFF_FFFF) ^ st[3]
        if (bs & (~inStrMask)) != 0 {
            JsonBitmaskScanner.scanScalarRange(buf, from: base, to: base +% 64, &st)
            return
        }
        st[1] +%= Bits.popcount64(unescQt & (~inStrMask))
        var validSt: u64 = sm & (~inStrMask)
        st[0] +%= Bits.popcount64(validSt)
        for _s in 0..64 {
            if validSt == 0 { break }
            let pos: usize = base +% (Bits.trailingZeros64(validSt) as usize)
            st[2] = (st[2] *% 31) +% (buf[pos] as u64) +% (pos as u64)
            validSt &= validSt -% 1
        }
        st[3] = ((inStrMask as i64) >> 63) as u64
        st[4] = nextEsc[0]
    }

    /// Single-proxy `@target(simd)` 64-byte hardware SIMD structural scanner (`tbl` + `movemask64` + `PMULL`).
    pub @target(simd) static fun scanBitmask64(_ buf: Span<u8>, salt: u64) -> u64 spec { effects no_alloc, no_recursion } {
        let loLutBytes: Span<u8> = [0, 0, 0x80, 0, 0, 0, 0, 0, 0, 0, 0x10, 0x08, 0x60, 0x08, 0, 0]
        let hiLutBytes: Span<u8> = [0, 0, 0xA0, 0x10, 0, 0x48, 0, 0x08, 0, 0, 0, 0, 0, 0, 0, 0]
        let loLut: Simd16<u8> = Simd16<u8>.load(loLutBytes, at: 0)
        let hiLut: Simd16<u8> = Simd16<u8>.load(hiLutBytes, at: 0)
        let loMask: Simd16<u8> = Simd16<u8>.splat(0x0F)
        var st: Span<u64> = [0, 0, salt, 0, 0]
        var i: usize = 0
        let blocks: usize = buf.count / 64
        for _b in 0..blocks {
            if i +% 64 <= buf.count { JsonBitmaskScanner.processBlock64(buf, base: i, loLut, hiLut, loMask, &st) }
            i +%= 64
        }
        if i <= buf.count { JsonBitmaskScanner.scanScalarRange(buf, from: i, to: buf.count, &st) }
        (st[0] << 32) ^ (st[1] << 16) ^ (st[2] & 0xFFFF)
    }

    /// Single-proxy `@target(scalar)` fallback for `scanBitmask64` (exact bit-for-bit parity).
    pub @target(scalar) static fun scanBitmask64(_ buf: Span<u8>, salt: u64) -> u64 spec { effects no_alloc, no_recursion } {
        JsonBitmaskScanner.scanScalarRef(buf, salt: salt)
    }
}

suite "std.text.json_simd — Hardware SIMD Scanner & Guard-Page-Safe JSONBitmaskCursor" {
    test "bit-exact parity on escaped quotes, 64B boundaries, odd tails (0,1,15,16,17,31,32,33,63,64,65) & structural index" {
        let s1: Span<u8> = b"{\"id\":1,\"msg\":\"escaped \\\"quote\\\" and \\\\ slash and \\\\\\\"triple\\\\\\\"\",\"ok\":true}\n"
        expect(JsonBitmaskScanner.scanBitmask64(s1, salt: 7) == JsonBitmaskScanner.scanScalarRef(s1, salt: 7))
        var idx = Span<u32>(stack: 64)
        let cnt: usize = JSONBitmaskCursor.indexStructurals(s1, &idx)
        expect(cnt == 13 && idx[0] == 0 && idx[1] == 1 && idx[2] == 5 && idx[3] == 6)
        let tiny: Span<u8> = b"  {\"abc\":\"xyz\"}"
        var cur2: JSONBitmaskCursor = JSONBitmaskCursor.begin()
        cur2.refill(tiny, at: 0, end: tiny.count)
        expect(cur2.findPlainStringEnd(at: 3) == 7 && cur2.findPlainStringEnd(at: 9) == 13 && !cur2.sawNonAscii)

        // Differential parity across odd prefix lengths (0,1,15,16,17,31,32,33,63,64,65) and escaped quotes
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65]
        for li in 0..lens.count {
            let n: usize = lens[li]
            let sub: Span<u8> = s1[0..n]
            expect(JsonBitmaskScanner.scanBitmask64(sub, salt: 13) == JsonBitmaskScanner.scanScalarRef(sub, salt: 13))
            if n >= 2 {
                let unaligned: Span<u8> = s1[1..n]
                expect(JsonBitmaskScanner.scanBitmask64(unaligned, salt: 19) == JsonBitmaskScanner.scanScalarRef(unaligned, salt: 19))
            }
        }
    }
}

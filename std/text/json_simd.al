/// Pure-`al` **Hardware-SIMD 64-Byte `vqtbl1q` + `movemask64` + `PMULL` (`Simd.clmul64`) JSON Structural Scanner**
/// (`std/text/json_simd.al`, `proven mod`, `effects no_alloc, no_recursion`).
///
/// Implements Langdale & Lemire's (`simdjson`, VLDB 2019) branchless 64-byte SIMD JSON pipeline using
/// Phase 31A hardware intrinsics (`Simd16<u8>.tbl`, `Simd16<u8>.movemask64`, `Simd.clmul64`,
/// `Bits.trailingZeros64`, `Bits.popcount64`):
///   - **Zero-branch 16-byte nibble classification (`vqtbl1q` / `pshufb`)** simultaneously classifies
///     quotes `"` (`0x22`), backslashes `\` (`0x5C`), and all 6 structural punctuation bytes `{ } [ ] : ,`
///     using bit-packed MSB masks (`bit 7 = 0x80`) fed directly into `movemask64`!
///   - **Branchless `u64` carry-add escaped-quote bitmask (`computeEscapedMask`)** keeps JSON with `\"`
///     escapes on every 64-byte row 100% on the hardware SIMD fast path.
///   - **1-instruction `Simd.clmul64(unescQt, ~0)` (`PMULL` / `PCLMULQDQ`)** computes the 64-byte
///     `in_string` prefix-XOR mask in a single cycle.
///
/// ```al
/// let sample: Span<u8> = b"{\"k\":\"a\\\"b\",\"n\":1}"
/// let fast: u64 = JsonBitmaskScanner.scanBitmask64(sample, salt: 7)
/// let refV: u64 = JsonBitmaskScanner.scanScalarRef(sample, salt: 7)
/// expect(fast == refV)
/// ```
proven mod al.std.text.json_simd

/// Hardware-SIMD 64-byte `tbl` + `movemask64` + `PMULL` JSON structural scanner (`proven`, zero heap).
pub struct JsonBitmaskScanner: Sendable {
    /// Returns `true` iff `b` is one of the 6 JSON structural punctuation bytes `{ } [ ] : ,`.
    pub static fun isStructural(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == '{' || b == '}' || b == '[' || b == ']' || b == ':' || b == ','
    }

    /// Computes prefix-XOR of a 64-bit quote bitmask via 1-instruction `Bits.clmul64` (`PMULL` / `PCLMULQDQ`).
    pub static fun prefixXor64(_ mask: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        Bits.clmul64(mask, 0xFFFF_FFFF_FFFF_FFFF)
    }

    /// Computes the exact bitmask of **escaped byte positions** inside a 64-byte block given the
    /// backslash bitmask `bs` and `prevEscaped` (`0` or `1` carry from byte 63 of the prior block),
    /// updating `outNextEsc[0]` (`0` or `1` carry into byte 0 of the next block).
    ///
    /// Uses Langdale & Lemire's exact O(1) branchless carry-add odd-length backslash-run formula.
    pub static fun computeEscapedMask(
        bs: u64,
        prevEscaped: u64,
        outNextEsc: inout Span<u64>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires outNextEsc.count >= 1
    } {
        if bs == 0 {
            outNextEsc[0] = 0
            return prevEscaped & 1
        }
        let bsUnesc: u64 = bs & (~(prevEscaped & 1))
        let starts: u64 = bsUnesc & (~(bsUnesc << 1))
        let evenBits: u64 = 0x5555_5555_5555_5555
        let oddBits: u64 = 0xAAAA_AAAA_AAAA_AAAA
        let evenStarts: u64 = starts & evenBits
        let oddStarts: u64 = starts & oddBits
        let evenCarries: u64 = bsUnesc +% evenStarts
        let oddCarries: u64 = bsUnesc +% oddStarts
        let evenEnds: u64 = evenCarries & (~bsUnesc)
        let oddEnds: u64 = oddCarries & (~bsUnesc)
        let oddLenEnds: u64 = (evenEnds & oddBits) | (oddEnds & evenBits)
        let oddOverflow: u64 = oddCarries < bsUnesc ? 1 : 0
        outNextEsc[0] = oddOverflow
        oddLenEnds | (prevEscaped & 1)
    }

    /// Exact scalar step over `buf[from..to)` updating `st = [structural, strings, hash, prevInStr, prevEsc]`.
    private static fun scanScalarRange(_ buf: Span<u8>, from: usize, to: usize, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires from <= to && to <= buf.count && st.count >= 5
    } {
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
    pub static fun scanScalarRef(_ buf: Span<u8>, salt: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        var st: Span<u64> = [0, 0, salt, 0, 0]
        JsonBitmaskScanner.scanScalarRange(buf, from: 0, to: buf.count, &st)
        (st[0] << 32) ^ (st[1] << 16) ^ (st[2] & 0xFFFF)
    }

    /// Classifies 16 bytes into MSB-set (`0x80`) bit-lanes using 2 `vqtbl1q` (`tbl`) nibble lookups:
    ///   - Bit 7 (`0x80`): `"` (`0x22`)
    ///   - Bit 6 (`0x40`): `\` (`0x5C`) -> `shl(1)` puts it in bit 7 for `movemask64`
    ///   - Bit 5 (`0x20`): `,` (`0x2C`), `:` (`0x3A`) -> `shl(2)` puts it in bit 7
    ///   - Bit 4 (`0x10`): `[` (`0x5B`), `]` (`0x5D`), `{` (`0x7B`), `}` (`0x7D`) -> `shl(3)` puts it in bit 7
    /// Note: every lane with `hi >= 8` (`b >= 0x80`) yields `0` in `hiLut.tbl(...)` automatically!
    private static fun classify16(
        _ v: Simd16<u8>,
        _ loLut: Simd16<u8>,
        _ hiLut: Simd16<u8>,
        _ loMask: Simd16<u8>
    ) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        let loN: Simd16<u8> = v.and(loMask)
        let hiN: Simd16<u8> = v.shr(4)
        loLut.tbl(loN).and(hiLut.tbl(hiN))
    }

    /// Processes a single 64-byte block using hardware `vqtbl1q` + 3× `movemask64` + `PMULL` (`Simd.clmul64`).
    /// Combines all 6 structural chars `{ } [ ] : ,` into a single `0x20` class bit via exact nibble mapping!
    private static fun processBlock64(
        _ buf: Span<u8>,
        base: usize,
        _ loLut: Simd16<u8>,
        _ hiLut: Simd16<u8>,
        _ loMask: Simd16<u8>,
        st: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires base +% 64 <= buf.count && st.count >= 5
    } {
        let c0: Simd16<u8> = JsonBitmaskScanner.classify16(Simd16<u8>.load(buf, at: base), loLut, hiLut, loMask)
        let c1: Simd16<u8> = JsonBitmaskScanner.classify16(Simd16<u8>.load(buf, at: base +% 16), loLut, hiLut, loMask)
        let c2: Simd16<u8> = JsonBitmaskScanner.classify16(Simd16<u8>.load(buf, at: base +% 32), loLut, hiLut, loMask)
        let c3: Simd16<u8> = JsonBitmaskScanner.classify16(Simd16<u8>.load(buf, at: base +% 48), loLut, hiLut, loMask)
        // Extract ONLY 3 bitmasks (not 5!) by folding `{ } [ ] : ,` into a single MSB-testable bit via `or`!
        //   bit 7 (0x80): `"` (0x22)
        //   bit 6 (0x40): `\` (0x5C)
        //   bits 5/4/3 (0x20|0x10|0x08): `,`, `:`, `{ } [ ]` -> `(c<<2)|(c<<3)|(c<<4)` puts ALL 6 structurals in bit 7!
        let qt: u64 = c0.movemask64(c1, c2, c3)
        let bs: u64 = c0.shl(1).movemask64(c1.shl(1), c2.shl(1), c3.shl(1))
        let s0: Simd16<u8> = c0.shl(2).or(c0.shl(3)).or(c0.shl(4))
        let s1: Simd16<u8> = c1.shl(2).or(c1.shl(3)).or(c1.shl(4))
        let s2: Simd16<u8> = c2.shl(2).or(c2.shl(3)).or(c2.shl(4))
        let s3: Simd16<u8> = c3.shl(2).or(c3.shl(3)).or(c3.shl(4))
        let sm: u64 = s0.movemask64(s1, s2, s3)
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
            if validSt == 0 {
                break
            }
            let tz: u64 = Bits.trailingZeros64(validSt)
            let pos: usize = base +% (tz as usize)
            st[2] = (st[2] *% 31) +% (buf[pos] as u64) +% (pos as u64)
            validSt &= validSt -% 1
        }
        st[3] = ((inStrMask as i64) >> 63) as u64
        st[4] = nextEsc[0]
    }

    /// Scans `buf` in 64-byte hardware SIMD blocks (`tbl` + `movemask64` + `PMULL`), exact parity with `scanScalarRef`.
    pub static fun scanBitmask64(_ buf: Span<u8>, salt: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        // Exact disjoint 5-bit nibble LUTs:
        //   lo nibble: 0x2->0x80 (`"`), 0xA->0x10 (`:`), 0xB->0x08 (`[`,`{`), 0xC->0x60 (`\`,`,`), 0xD->0x08 (`]`,`}`)
        //   hi nibble: 0x2->0xA0 (`"`,`,`), 0x3->0x10 (`:`), 0x5->0x48 (`\`,`[`,`]`), 0x7->0x08 (`{`,`}`)
        let loLutBytes: Span<u8> = [0, 0, 0x80, 0, 0, 0, 0, 0, 0, 0, 0x10, 0x08, 0x60, 0x08, 0, 0]
        let hiLutBytes: Span<u8> = [0, 0, 0xA0, 0x10, 0, 0x48, 0, 0x08, 0, 0, 0, 0, 0, 0, 0, 0]
        let loLut: Simd16<u8> = Simd16<u8>.load(loLutBytes, at: 0)
        let hiLut: Simd16<u8> = Simd16<u8>.load(hiLutBytes, at: 0)
        let loMask: Simd16<u8> = Simd16<u8>.splat(0x0F)
        var st: Span<u64> = [0, 0, salt, 0, 0]
        var i: usize = 0
        let blocks: usize = buf.count / 64
        for _b in 0..blocks {
            if i +% 64 <= buf.count {
                JsonBitmaskScanner.processBlock64(buf, base: i, loLut, hiLut, loMask, &st)
            }
            i +%= 64
        }
        if i <= buf.count {
            JsonBitmaskScanner.scanScalarRange(buf, from: i, to: buf.count, &st)
        }
        (st[0] << 32) ^ (st[1] << 16) ^ (st[2] & 0xFFFF)
    }
}

suite "std.text.json_simd — Hardware SIMD (tbl + movemask64 + PMULL) JSON Scanner" {
    test "bit-exact parity on escaped quotes, double/triple backslashes, 64B chunk boundaries & bench.al rows" {
        let s1: Span<u8> = b"{\"id\":1,\"msg\":\"escaped \\\"quote\\\" and \\\\ slash and \\\\\\\"triple\\\\\\\"\",\"ok\":true}\n"
        expect(JsonBitmaskScanner.scanBitmask64(s1, salt: 7) == JsonBitmaskScanner.scanScalarRef(s1, salt: 7))
        var buf = Span<u8>(stack: 192)
        for i in 0..192 {
            buf[i] = 'a'
        }
        buf[0] = '{'
        buf[1] = '"'
        buf[63] = '\\'
        buf[64] = '"'
        buf[65] = ','
        buf[66] = '"'
        buf[126] = '\\'
        buf[127] = '\\'
        buf[128] = '"'
        buf[129] = ':'
        buf[130] = '1'
        buf[191] = '}'
        expect(JsonBitmaskScanner.scanBitmask64(buf, salt: 13) == JsonBitmaskScanner.scanScalarRef(buf, salt: 13))
        buf[61] = '\\'
        buf[62] = '\\'
        buf[63] = '\\'
        buf[64] = '"'
        expect(JsonBitmaskScanner.scanBitmask64(buf, salt: 29) == JsonBitmaskScanner.scanScalarRef(buf, salt: 29))
    }
}

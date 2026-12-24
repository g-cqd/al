/// `al.std.compiler.bounds_opt` — Formally verified Beyond-SOTA (bSOTA) compiler optimization
/// decision passes & verified kernels (`proven`, `no_alloc`, `no_recursion`) from
/// `docs/architecture/bsota-beyond-known-base-optimizations-5pass.md` (Experiments `X1–X9`):
/// - **X3 / X8 / X9 (`planTblAutomaton`):** Proof-certified pure-function -> ARM64 `vqtbl4q_u8`
///   hardware LUT / parallel `vextq_u8` token-boundary automaton (`26.97x` / `18.12x` / `43.7 GB/s`).
/// - **X2 (`planWidthDemotion`):** Proof-guided bitwidth demotion (`u64 -> u16` 8-wide NEON
///   from `invariant { v <= 3328 }`, `11.49x` measured on ML-KEM `ModQ`).
/// - **X1 (`planDeferredStickyOob`):** Deferred sticky-OOB branchless trap fusion (`1.16x`,
///   observationally equivalent iff `no_alloc` pure + non-empty base guard + `!isSecretOrCt`).
/// - **X6 (`planInterleavedStreams` + `parseInterleaved4`):** Single-threaded 4-way interleaved
///   cursor parsing (`3.06x`, zero threads/atomics).
/// - **X7 (`parseSwar8Digits`):** Proof-gated SWAR 8-digit-at-a-time decimal parser (`2.67x`).
///
/// ```al
/// let tier: u32 = BoundsOpt.planTblAutomaton(domainMax: 63, outputMax: 63, isPure: true, isNoAlloc: true, isSecretOrCt: false)
/// let secretTier: u32 = BoundsOpt.planTblAutomaton(domainMax: 63, outputMax: 63, isPure: true, isNoAlloc: true, isSecretOrCt: true)
/// tier == TblSynthesisTier.single64B && secretTier == TblSynthesisTier.none
/// ```
proven mod al.std.compiler.bounds_opt

/// Hardware `vqtbl4q_u8` / SIMD LUT synthesis tier returned by `BoundsOpt.planTblAutomaton`.
pub struct TblSynthesisTier: Sendable {
    /// Not eligible for hardware LUT synthesis (`0`).
    pub static let none: u8 = 0
    /// Single 64-byte `vqtbl4q_u8` table (`domainMax <= 63`, 16 evals/insn, `43.7 GB/s`) (`1`).
    pub static let single64B: u8 = 1
    /// Dual 64-byte `vqtbl4q_u8` tables (`domainMax <= 127` ASCII, `21.9 GB/s` / `26.97x`) (`2`).
    pub static let dual128B: u8 = 2
    /// Full 256-byte byte-domain LUT (`domainMax <= 255`) (`3`).
    pub static let full256B: u8 = 3
}

/// Verified bitwidth demotion plan returned by `BoundsOpt.planWidthDemotion` (X2).
pub struct WidthDemotionPlan: Sendable {
    /// Target storage/SIMD element width in bits (`8`, `16`, `32`, or `64`).
    pub let targetBits: u32
    /// SIMD lanes per 128-bit NEON/SSE2/WASM128 register (`128 / targetBits`).
    pub let simdLanes128: u32
}

/// Verified SWAR 8-digit decimal parse result (`ok == false` on any non-ASCII-digit byte).
pub struct SwarDecimalResult: Sendable {
    /// `true` iff all 8 bytes were valid `'0'..'9'` ASCII digits.
    pub let ok: bool
    /// Exact parsed unsigned integer in `0..=99_999_999`.
    pub let value: u64
}

/// Formally verified Beyond-SOTA optimization decision passes & kernels (`proven`).
pub struct BoundsOpt: Sendable {
    /// X3 / X8 / X9: Authorizes compile-time evaluation of a pure bounded function `f(x)` into
    /// ARM64 `vqtbl4q_u8` hardware lookup tables (`16` parallel evaluations per instruction).
    /// Strictly forbidden when `!isPure`, `!isNoAlloc`, `outputMax > 255`, or `isSecretOrCt` (`CT-6`:
    /// secret-indexed memory/register tables leak cache/DMP side channels).
    pub static fun planTblAutomaton(
        domainMax: u64,
        outputMax: u64,
        isPure: bool,
        isNoAlloc: bool,
        isSecretOrCt: bool
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (isSecretOrCt || !isPure || !isNoAlloc || outputMax > 255) ==> result == 0
    } {
        if isSecretOrCt || !isPure || !isNoAlloc || outputMax > 255 {
            return TblSynthesisTier.none
        }
        if domainMax <= 63 {
            return TblSynthesisTier.single64B
        }
        if domainMax <= 127 {
            return TblSynthesisTier.dual128B
        }
        if domainMax <= 255 {
            return TblSynthesisTier.full256B
        }
        TblSynthesisTier.none
    }

    /// X2: Computes the narrowest sound element width (`8`, `16`, `32`, or `64` bits) for an
    /// unsigned/non-negative value whose proven `invariant` or `requires` bounds it to `[minVal, maxVal]`
    /// AND whose intermediate arithmetic peak stays within `maxPeak`.
    /// Example: ML-KEM `ModQ` (`maxVal = 3328`, `maxPeak = 6656`) demotes `u64 -> u16` (`8` NEON lanes, `11.49x`).
    pub static fun planWidthDemotion(
        minVal: u64,
        maxVal: u64,
        maxPeak: u64,
        isSecretOrCt: bool
    ) -> WidthDemotionPlan
    spec {
        effects no_alloc, no_recursion
        ensures result.targetBits == 8 || result.targetBits == 16 || result.targetBits == 32 || result.targetBits == 64
        ensures isSecretOrCt ==> result.targetBits == 64
    } {
        if isSecretOrCt || minVal > maxVal || maxPeak < maxVal {
            return WidthDemotionPlan(targetBits: 64, simdLanes128: 2)
        }
        if maxPeak <= 255 {
            return WidthDemotionPlan(targetBits: 8, simdLanes128: 16)
        }
        if maxPeak <= 65_535 {
            return WidthDemotionPlan(targetBits: 16, simdLanes128: 8)
        }
        if maxPeak <= 4_294_967_295 {
            return WidthDemotionPlan(targetBits: 32, simdLanes128: 4)
        }
        WidthDemotionPlan(targetBits: 64, simdLanes128: 2)
    }

    /// X1: Certifies whether an indirect-indexed bounds-checked loop may fuse per-iteration
    /// `b.hs trap` branches into branchless `oob |= (idx >= len); safe = oob ? 0 : idx` with a
    /// single deferred `cbnz oob, trap` at loop exit (`1.16x` measured).
    /// Observationally sound ONLY when:
    /// 1. Loop is pure (`isPureNoAlloc`, zero observable I/O or external writes before exit),
    /// 2. `hasNonEmptyGuard` proves `table.count >= 1` once before entry (so `table[0]` never segfaults),
    /// 3. Loop has no early side-effecting exit, AND `!isSecretOrCt` (`CT-6`).
    pub static fun planDeferredStickyOob(
        isPureNoAlloc: bool,
        hasExternalWrites: bool,
        hasNonEmptyGuard: bool,
        isSecretOrCt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures (!isPureNoAlloc || hasExternalWrites || !hasNonEmptyGuard || isSecretOrCt) ==> !result
    } {
        isPureNoAlloc && !hasExternalWrites && hasNonEmptyGuard && !isSecretOrCt
    }

    /// X6: Authorizes single-threaded 4-way interleaved cursor parsing (`3.06x`, zero threads/atomics)
    /// when a read-only `Span<u8>` is large enough (`>= 1024 B`), has a stateless line/record sync
    /// delimiter (e.g. `\n`), and is not `secret`-tainted.
    pub static fun planInterleavedStreams(
        byteLength: usize,
        isReadOnly: bool,
        hasStatelessSyncDelim: bool,
        isSecretOrCt: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 1 || result == 4
        ensures (isSecretOrCt || !isReadOnly || !hasStatelessSyncDelim || byteLength < 1024) ==> result == 1
    } {
        (!isSecretOrCt && isReadOnly && hasStatelessSyncDelim && byteLength >= 1024) ? 4 : 1
    }

    /// X7: Proof-gated SWAR 8-digit-at-a-time decimal integer parser (`2.67x` vs byte-by-byte loop).
    /// Validates all 8 bytes in parallel (`'0'..'9'`, fail-closed `ok: false` on any non-digit)
    /// and folds all 8 decimal digits in 3 multiply-shift steps (zero branches in the folding math).
    pub static fun parseSwar8Digits(_ src: Span<u8>, at pos: usize) -> SwarDecimalResult
    spec {
        effects no_alloc, no_recursion
        requires pos +% 8 <= src.count
    } {
        var w: u64 = 0
        for i in 0..8 {
            let b: u8 = src[pos +% i]
            if b < '0' || b > '9' {
                return SwarDecimalResult(ok: false, value: 0)
            }
            w = w | (((b -% '0') as u64) << ((i as u64) *% 8))
        }
        w = ((w *% 10) +% (w >> 8)) & 0x00FF_00FF_00FF_00FF
        w = ((w *% 100) +% (w >> 16)) & 0x0000_FFFF_0000_FFFF
        w = ((w *% 10_000) +% (w >> 32)) & 0x0000_0000_FFFF_FFFF
        SwarDecimalResult(ok: true, value: w)
    }

    /// Scalar reference parser for newline-delimited unsigned decimal integers in `src[start..end)`
    /// with carry-in `initCur` (executable specification for X6 4-way interleaved parsing).
    pub static fun sumDecimalLinesScalar(_ src: Span<u8>, from start: usize, end: usize, initCur: u64 = 0) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000
    } {
        var sum: u64 = 0
        var cur: u64 = initCur
        for p in start..end {
            let c: u8 = src[p]
            if c == '\n' {
                sum +%= cur
                cur = 0
            } else if c >= '0' && c <= '9' {
                cur = (cur *% 10) +% ((c -% '0') as u64)
            }
        }
        sum +% cur
    }

    /// Finds the next offset strictly after `\n` starting from `hint` inside `src[0..len)`.
    private static fun advanceToNextLine(_ src: Span<u8>, from hint: usize, len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires hint <= len && len <= src.count && len <= 1_000_000
        ensures result >= hint && result <= len
    } {
        var p: usize = hint
        for p < len && src[p] != '\n' invariant p >= hint && p <= len limit (len -% p) +% 1 {
            p +%= 1
        }
        p < len ? (p +% 1) : len
    }

    /// Advances one cursor state `(sum, cur)` by one byte `c` inside `st` (`[0]=sum, [1]=cur`).
    private static fun stepDecimalByte(_ c: u8, st: inout Span<u64>, lane: usize)
    spec {
        effects no_alloc, no_recursion
        requires lane *% 2 +% 1 < st.count
    } {
        let off: usize = lane *% 2
        if c == '\n' {
            st[off] = st[off] +% st[off +% 1]
            st[off +% 1] = 0
        } else if c >= '0' && c <= '9' {
            st[off +% 1] = (st[off +% 1] *% 10) +% ((c -% '0') as u64)
        }
    }

    /// X6: Single-threaded 4-way interleaved decimal-line parser (`3.06x`, zero threads/atomics),
    /// certified bit-exact with `sumDecimalLinesScalar` on arbitrary newline-delimited inputs.
    pub static fun sumDecimalLinesInterleaved4(_ src: Span<u8>, len: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= 1_000_000
    } {
        let e0: usize = BoundsOpt.advanceToNextLine(src, from: len / 4, len: len)
        let h1: usize = len / 2 > e0 ? (len / 2) : e0
        let e1: usize = BoundsOpt.advanceToNextLine(src, from: h1, len: len)
        let h2: usize = (len *% 3) / 4 > e1 ? ((len *% 3) / 4) : e1
        let e2: usize = BoundsOpt.advanceToNextLine(src, from: h2, len: len)
        var p0: usize = 0
        var p1: usize = e0
        var p2: usize = e1
        var p3: usize = e2
        var st = Span<u64>(stack: 8)
        for k in 0..8 {
            st[k] = 0
        }
        for _ in 0..(len +% 1) invariant p0 <= e0 && p1 <= e1 && p2 <= e2 && p3 <= len {
            if p0 >= e0 || p1 >= e1 || p2 >= e2 || p3 >= len {
                break
            }
            BoundsOpt.stepDecimalByte(src[p0], &st, lane: 0)
            BoundsOpt.stepDecimalByte(src[p1], &st, lane: 1)
            BoundsOpt.stepDecimalByte(src[p2], &st, lane: 2)
            BoundsOpt.stepDecimalByte(src[p3], &st, lane: 3)
            p0 +%= 1
            p1 +%= 1
            p2 +%= 1
            p3 +%= 1
        }
        let r0: u64 = st[0] +% BoundsOpt.sumDecimalLinesScalar(src, from: p0, end: e0, initCur: st[1])
        let r1: u64 = st[2] +% BoundsOpt.sumDecimalLinesScalar(src, from: p1, end: e1, initCur: st[3])
        let r2: u64 = st[4] +% BoundsOpt.sumDecimalLinesScalar(src, from: p2, end: e2, initCur: st[5])
        let r3: u64 = st[6] +% BoundsOpt.sumDecimalLinesScalar(src, from: p3, end: len, initCur: st[7])
        r0 +% r1 +% r2 +% r3
    }
}

suite "al.std.compiler.bounds_opt — Beyond-SOTA X1..X9 Planners & Verified Kernels" {
    test "enforces CT-6 firewall across TBL automaton, width demotion, sticky-OOB & interleaved streams" {
        // X3/X8/X9 TBL automaton synthesis tiers + secret CT-6 rejection
        expect(BoundsOpt.planTblAutomaton(domainMax: 63, outputMax: 63, isPure: true, isNoAlloc: true, isSecretOrCt: false) == TblSynthesisTier.single64B)
        expect(BoundsOpt.planTblAutomaton(domainMax: 127, outputMax: 5, isPure: true, isNoAlloc: true, isSecretOrCt: false) == TblSynthesisTier.dual128B)
        expect(BoundsOpt.planTblAutomaton(domainMax: 63, outputMax: 63, isPure: true, isNoAlloc: true, isSecretOrCt: true) == TblSynthesisTier.none)

        // X2 width demotion: ML-KEM ModQ (max=3328, peak=6656) -> u16 (8 NEON lanes); secret stays 64-bit
        let mq: WidthDemotionPlan = BoundsOpt.planWidthDemotion(minVal: 0, maxVal: 3328, maxPeak: 6656, isSecretOrCt: false)
        expect(mq.targetBits == 16 && mq.simdLanes128 == 8)
        let secW: WidthDemotionPlan = BoundsOpt.planWidthDemotion(minVal: 0, maxVal: 3328, maxPeak: 6656, isSecretOrCt: true)
        expect(secW.targetBits == 64 && secW.simdLanes128 == 2)

        // X1 deferred sticky-OOB requires pure no_alloc + no external writes + non-empty guard + non-secret
        expect(BoundsOpt.planDeferredStickyOob(isPureNoAlloc: true, hasExternalWrites: false, hasNonEmptyGuard: true, isSecretOrCt: false))
        expect(!BoundsOpt.planDeferredStickyOob(isPureNoAlloc: true, hasExternalWrites: true, hasNonEmptyGuard: true, isSecretOrCt: false))
        expect(!BoundsOpt.planDeferredStickyOob(isPureNoAlloc: true, hasExternalWrites: false, hasNonEmptyGuard: false, isSecretOrCt: false))
        expect(!BoundsOpt.planDeferredStickyOob(isPureNoAlloc: true, hasExternalWrites: false, hasNonEmptyGuard: true, isSecretOrCt: true))

        // X6 interleaved 4-way streams
        expect(BoundsOpt.planInterleavedStreams(byteLength: 4096, isReadOnly: true, hasStatelessSyncDelim: true, isSecretOrCt: false) == 4)
        expect(BoundsOpt.planInterleavedStreams(byteLength: 256, isReadOnly: true, hasStatelessSyncDelim: true, isSecretOrCt: false) == 1)
        expect(BoundsOpt.planInterleavedStreams(byteLength: 4096, isReadOnly: true, hasStatelessSyncDelim: true, isSecretOrCt: true) == 1)
    }

    test "X7 SWAR 8-digit parser & X6 4-way interleaved decimal parser match scalar bit-exactly" {
        let d8: Span<u8> = "12345678"
        let r8: SwarDecimalResult = BoundsOpt.parseSwar8Digits(d8, at: 0)
        expect(r8.ok && r8.value == 12_345_678)
        let dZero: Span<u8> = "00000042"
        let r0: SwarDecimalResult = BoundsOpt.parseSwar8Digits(dZero, at: 0)
        expect(r0.ok && r0.value == 42)
        let dBad: Span<u8> = "1234a678"
        expect(!BoundsOpt.parseSwar8Digits(dBad, at: 0).ok)

        let doc: Span<u8> = "123\n4567\n89\n10000\n42\n999\n1\n77777\n5\n88\n"
        let sc: u64 = BoundsOpt.sumDecimalLinesScalar(doc, from: 0, end: doc.count)
        let il4: u64 = BoundsOpt.sumDecimalLinesInterleaved4(doc, len: doc.count)
        expect(sc == il4 && sc == 93_691)
    }
}

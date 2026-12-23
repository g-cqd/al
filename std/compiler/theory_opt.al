/// `al.std.compiler.theory_opt` — Formally verified algebraic, information-theoretic, and
/// Galois-domain optimization planners & kernels (`proven`, `no_alloc`, `no_recursion`) from
/// `docs/architecture/theory-and-logic-optimizations.md` (Theorems `T1–T7`):
/// - **T4c (`canRewriteModToMask`):** Power-of-two `struct` `invariant` rewrite
///   `x % cap -> x & (cap - 1)` on runtime fields (`4.78x` on L1 rings, `0` `udiv`).
/// - **T2a (`canRewriteModToCondSub`):** Galois-domain bounded modulo rewrite
///   `x < 2*M ==> x % M == (x >= M ? x - M : x)` on runtime `M` (`2.95x`, `0` `udiv`).
/// - **T1b (`hashAffine8Way`):** Homomorphic 8-way affine recurrence splitting (`h = h*B + c`,
///   `2.98x`, bit-exact with scalar `hashAffineScalar`).
/// - **T3 (`testAsciiBitset`):** Information-theoretic 128-bit ASCII bitset predicate (`2.02x`).
/// - **T1a/T7 & T6b (`canSynthesizeGf2Pmull`, `canSynthesizeVqtbl1q`):** `GF(2)` `PMULL` DFA
///   (`21.92x–29.22x`) & 16-byte `vqtbl1q_u8` Futamura LUT (`6.07x`, `55.6 GB/s`) with `CT-6` guards.
///
/// ```al
/// let cap = Pow2Capacity(shift: 8)
/// cap.value() == 256 && cap.wrapIndex(1000) == 232
/// ```
proven mod al.std.compiler.theory_opt

/// Verified power-of-two capacity descriptor (`invariant` guarantees `cap >= 1 && (cap & (cap - 1)) == 0`).
pub struct Pow2Capacity: Sendable {
    private var cap: u64
    invariant { self.cap >= 1 && self.cap <= 1_073_741_824 }

    /// Constructs a canonical power-of-two capacity `1 << shift` (`shift <= 30`).
    pub init(shift: u32) {
        let s: u32 = shift <= 30 ? shift : 30
        let raw: u64 = (1 as u64) << (s as u64)
        let safe: u64 = (raw >= 1 && raw <= 1_073_741_824) ? raw : 1
        Pow2Capacity(cap: safe)
    }

    /// Returns the runtime capacity (`>= 1`).
    pub fun value() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 1_073_741_824
    } {
        (self.cap >= 1 && self.cap <= 1_073_741_824) ? self.cap : 1
    }

    /// Computes `index % cap` via the proven power-of-two algebraic identity `index & (cap - 1)` (`T4c`).
    pub fun wrapIndex(_ index: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result <= 1_073_741_823
    } {
        let mask: u64 = (self.cap >= 1 && self.cap <= 1_073_741_824) ? (self.cap -% 1) : 0
        let r: u64 = index & mask
        r <= 1_073_741_823 ? r : 0
    }
}

/// Formally verified algebraic, Galois-domain, and information-theoretic optimizer (`proven`).
pub struct TheoryOpt: Sendable {
    /// T4c: Authorizes rewriting runtime `x % cap` -> `x & (cap - 1)` when `invariant` / `tnum`
    /// proves `cap > 0 && (cap & (cap - 1)) == 0` and `!isSecretOrCt` (`4.78x` on L1 rings).
    pub static fun canRewriteModToMask(
        isProvenPow2: bool,
        isProvenPositive: bool,
        isSecretOrCt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures (!isProvenPow2 || !isProvenPositive || isSecretOrCt) ==> !result
    } {
        isProvenPow2 && isProvenPositive && !isSecretOrCt
    }

    /// T2a: Authorizes Galois-domain modulo reduction `x % M -> (x >= M ? x - M : x)` for runtime `M`
    /// whenever the verifier proves `0 <= x <= 2 * modMin - 1` (e.g. `a < M && b < M`, `x = a + b`)
    /// without overflow (`modMin >= 1 && modMin <= 0x7FFF_FFFF_FFFF_FFFF`).
    pub static fun canRewriteModToCondSub(
        xMax: u64,
        modMin: u64,
        isSecretOrCt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures (modMin == 0 || isSecretOrCt) ==> !result
    } {
        if isSecretOrCt || modMin == 0 || modMin > 0x7FFF_FFFF_FFFF_FFFF {
            return false
        }
        let upper: u64 = (modMin *% 2) -% 1
        xMax <= upper
    }

    /// T1a / T7: Authorizes lowering a verified 2-state `GF(2)` XOR-toggle recurrence (`s ^= q`)
    /// or 3-state escape-guarded quote DFA into 64-byte hardware `PMULL` prefix-XOR (`21.92x–29.22x`).
    pub static fun canSynthesizeGf2Pmull(
        isTwoStateXorRecurrence: bool,
        isPureNoAlloc: bool,
        hasPmullHardware: bool,
        isSecretOrCt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures (!isTwoStateXorRecurrence || !isPureNoAlloc || !hasPmullHardware || isSecretOrCt) ==> !result
    } {
        isTwoStateXorRecurrence && isPureNoAlloc && hasPmullHardware && !isSecretOrCt
    }

    /// T6b: Authorizes lowering a pure finite-domain function `f: [0..15] -> u8` into a 16-byte
    /// vector register LUT (`vqtbl1q_u8`, `6.07x` / `55.6 GB/s`; strictly requires SIMD vector
    /// lowering — scalar GPR bit-shift `T6` was falsified at `0.49x`).
    pub static fun canSynthesizeVqtbl1q(
        domainMax: u64,
        outputMax: u64,
        isPureNoAlloc: bool,
        hasSimd128: bool,
        isSecretOrCt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures (domainMax > 15 || outputMax > 255 || !isPureNoAlloc || !hasSimd128 || isSecretOrCt) ==> !result
    } {
        domainMax <= 15 && outputMax <= 255 && isPureNoAlloc && hasSimd128 && !isSecretOrCt
    }

    /// T3: Evaluates an information-theoretic 128-bit ASCII membership bitset `(maskLo, maskHi)`
    /// for byte `b` in constant branchless operations (`2.02x` vs chained ASCII comparisons).
    pub static fun testAsciiBitset(_ b: u8, maskLo: u64, maskHi: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if b >= 128 {
            return false
        }
        let word: u64 = b < 64 ? maskLo : maskHi
        let shift = (b & 63) as u64
        ((word >> shift) & 1) != 0
    }

    /// Scalar reference specification for polynomial rolling hash `h_{i+1} = h_i * base + src[i]`
    /// over wrapping `u64` ring `Z / 2^64 Z` (`T1b`).
    pub static fun hashAffineScalar(_ src: Span<u8>, len: usize, base: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= 1_000_000
    } {
        var h: u64 = 0
        for i in 0..len {
            h = (h *% base) +% (src[i] as u64)
        }
        h
    }

    /// T1b: Homomorphic 8-way parallel polynomial rolling hash (`2.98x`, `3.1 GB/s`), algebraically
    /// identical to `hashAffineScalar` over `Z / 2^64 Z` for EVERY input length and base `B`.
    pub static fun hashAffine8Way(_ src: Span<u8>, len: usize, base: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= 1_000_000
    } {
        let b2: u64 = base *% base
        let b3: u64 = b2 *% base
        let b4: u64 = b2 *% b2
        let b8: u64 = b4 *% b4
        var h0: u64 = 0
        var h1: u64 = 0
        var h2: u64 = 0
        var h3: u64 = 0
        var h4: u64 = 0
        var h5: u64 = 0
        var h6: u64 = 0
        var h7: u64 = 0
        let chunks: usize = len / 8
        var pos: usize = 0
        for _ in 0..chunks invariant pos <= len {
            h0 = (h0 *% b8) +% (src[pos] as u64)
            h1 = (h1 *% b8) +% (src[pos +% 1] as u64)
            h2 = (h2 *% b8) +% (src[pos +% 2] as u64)
            h3 = (h3 *% b8) +% (src[pos +% 3] as u64)
            h4 = (h4 *% b8) +% (src[pos +% 4] as u64)
            h5 = (h5 *% b8) +% (src[pos +% 5] as u64)
            h6 = (h6 *% b8) +% (src[pos +% 6] as u64)
            h7 = (h7 *% b8) +% (src[pos +% 7] as u64)
            pos +%= 8
        }
        let b5: u64 = b4 *% base
        let b6: u64 = b4 *% b2
        let b7: u64 = b4 *% b3
        var h: u64 = (h0 *% b7) +% (h1 *% b6) +% (h2 *% b5) +% (h3 *% b4) +% (h4 *% b3) +% (h5 *% b2) +% (h6 *% base) +% h7
        for i in pos..len {
            h = (h *% base) +% (src[i] as u64)
        }
        h
    }
}

suite "al.std.compiler.theory_opt — Algebraic, Galois & Information-Theoretic Optimizations (T1-T7)" {
    test "T4c Pow2Capacity, T2a Galois mod->sub, T1a/T6b gates & CT-6 firewalls hold strictly" {
        let cap = Pow2Capacity(shift: 8)
        expect(cap.value() == 256 && cap.wrapIndex(1000) == (1000 % 256))
        expect(TheoryOpt.canRewriteModToMask(isProvenPow2: true, isProvenPositive: true, isSecretOrCt: false))
        expect(!TheoryOpt.canRewriteModToMask(isProvenPow2: true, isProvenPositive: true, isSecretOrCt: true))

        // T2a: a < 1000 && b < 1000 -> xMax = 1998 <= 2*1000 - 1 = 1999 -> authorized
        expect(TheoryOpt.canRewriteModToCondSub(xMax: 1998, modMin: 1000, isSecretOrCt: false))
        expect(!TheoryOpt.canRewriteModToCondSub(xMax: 2000, modMin: 1000, isSecretOrCt: false))
        expect(!TheoryOpt.canRewriteModToCondSub(xMax: 1998, modMin: 1000, isSecretOrCt: true))

        // T1a/T7 PMULL & T6b vqtbl1q gates + CT-6 firewall
        expect(TheoryOpt.canSynthesizeGf2Pmull(isTwoStateXorRecurrence: true, isPureNoAlloc: true, hasPmullHardware: true, isSecretOrCt: false))
        expect(!TheoryOpt.canSynthesizeGf2Pmull(isTwoStateXorRecurrence: true, isPureNoAlloc: true, hasPmullHardware: true, isSecretOrCt: true))
        expect(TheoryOpt.canSynthesizeVqtbl1q(domainMax: 15, outputMax: 15, isPureNoAlloc: true, hasSimd128: true, isSecretOrCt: false))
        expect(!TheoryOpt.canSynthesizeVqtbl1q(domainMax: 16, outputMax: 15, isPureNoAlloc: true, hasSimd128: true, isSecretOrCt: false))
    }

    test "T1b 8-way homomorphic affine hash matches scalar bit-exactly on all lengths & T3 bitset matches ASCII" {
        let msg: Span<u8> = "homomorphic_ring_splitting_breaks_mul_latency_chain_12345"
        let base: u64 = 1_315_423_911
        for n in 0..(msg.count +% 1) {
            expect(TheoryOpt.hashAffine8Way(msg, len: n, base: base) == TheoryOpt.hashAffineScalar(msg, len: n, base: base))
        }

        // T3: 128-bit ASCII bitset for {' ', '\t', '\n', ':', ',', '{', '}'}
        let lo: u64 = (1 << 32) | (1 << 9) | (1 << 10) | (1 << 58) | (1 << 44)
        let hi: u64 = (1 << (123 - 64)) | (1 << (125 - 64))
        expect(TheoryOpt.testAsciiBitset(' ', maskLo: lo, maskHi: hi))
        expect(TheoryOpt.testAsciiBitset('{', maskLo: lo, maskHi: hi))
        expect(!TheoryOpt.testAsciiBitset('A', maskLo: lo, maskHi: hi))
        expect(!TheoryOpt.testAsciiBitset(200, maskLo: lo, maskHi: hi))
    }
}

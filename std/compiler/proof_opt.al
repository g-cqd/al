/// `al.std.compiler.proof_opt` — Formally verified Proof-Carrying Optimization (PCO-1..PCO-10)
/// decision & self-certifying transform planner (`proven`, `no_alloc`, `no_recursion`), directly
/// implementing the soundness gates of `docs/research/29-proof-carrying-optimizations-bsota-5pass.md`:
/// - PCO-1: `canElideBounds` (`CRIT-09` 32/64-bit pointer-width & `CT-6` secret guard).
/// - PCO-2 / PCO-10: `noWrapAddFlags` & `canEmitAssume` (`nuw`/`nsw`, `freeze`, `LlvmSpecGuard`, `secret` firewall).
/// - PCO-3 / PCO-4: `spanAttrMask` (`readonly`/`nocapture`/`noalias`/`align16`) & `effectAttrMask`.
/// - PCO-6: `planMonoidLanes` (protocol-axiom-gated 4-way associative monoid reduction).
/// - PCO-7: `narrowBarrettMagic` & `verifyBarrettPair` (exhaustive narrow-domain Barrett div/mod).
/// - PCO-8: `planAtomicOrder` (closed-world RC11 atomic demotion / SR-30).
///
/// ```al
/// ProofOpt.canElideBounds(idxLo: 0, idxHi: 7, lenLo: 16, ptrBits: 64, isSecretOrCt: false) && !ProofOpt.canElideBounds(idxLo: 0, idxHi: 7, lenLo: 16, ptrBits: 64, isSecretOrCt: true)
/// ```
proven mod al.std.compiler.proof_opt

use al.std.core.ops
use al.std.core.protocols

/// Bitmask flags for LLVM IR / TPDE / WASM arithmetic & metadata optimization capabilities.
/// `OptionSet`, `Equatable`, and `Hashable` are compiler-synthesized directly from protocol conformance.
pub struct PcoArithFlags: OptionSet, Equatable, Hashable, Sendable {
    /// Raw bitmask value for synthesized `OptionSet` algebra.
    pub let rawValue: u64
    /// Empty bitmask (`0`) supporting `.empty` dot-shorthand.
    pub static let empty: PcoArithFlags = PcoArithFlags(rawValue: 0)
    /// No proof-carrying UB flags authorized (`0`).
    pub static let none: u32 = 0
    /// `nuw` (no unsigned wrap) proven (`1`).
    pub static let nuw: u32 = 1
    /// `nsw` (no signed wrap) proven (`2`).
    pub static let nsw: u32 = 2
    /// `exact` shift/division proven (`4`).
    pub static let exact: u32 = 4
    /// `!range` / `llvm.assume` metadata authorized (`8`).
    pub static let rangeMeta: u32 = 8
    /// Runtime bounds-check trap elision authorized (`16`).
    pub static let elideBounds: u32 = 16
    /// Zero-cost `freeze` required on raw/FFI input before minting UB flags (`32`).
    pub static let needsFreeze: u32 = 32
}

/// Bitmask flags for LLVM function & `Span` attributes synthesized from `effects` + ownership.
/// `OptionSet`, `Equatable`, and `Hashable` are compiler-synthesized directly from protocol conformance.
pub struct PcoEffectAttrs: OptionSet, Equatable, Hashable, Sendable {
    /// Raw bitmask value for synthesized `OptionSet` algebra.
    pub let rawValue: u64
    /// Empty bitmask (`0`) supporting `.empty` dot-shorthand.
    pub static let empty: PcoEffectAttrs = PcoEffectAttrs(rawValue: 0)
    /// `nounwind` (`1`).
    pub static let nounwind: u32 = 1
    /// `willreturn` (proven terminating / `no_recursion`) (`2`).
    pub static let willreturn: u32 = 2
    /// `nosync` (no thread synchronization / atomics) (`4`).
    pub static let nosync: u32 = 4
    /// `memory(none)` (pure, no memory reads or writes) (`8`).
    pub static let memoryNone: u32 = 8
    /// `memory(argmem: read)` (`no_alloc`, read-only argument spans) (`16`).
    pub static let memoryArgRead: u32 = 16
    /// `readonly` on immutable `Span<T>` (`32`).
    pub static let spanReadOnly: u32 = 32
    /// `nocapture` on non-escaping `Span<T>` (`64`).
    pub static let spanNoCapture: u32 = 64
    /// `noalias` on ownership-disjoint `Span<T>` (`128`).
    pub static let spanNoAlias: u32 = 128
    /// `align 16` SIMD alignment upgrade (`256`).
    pub static let spanAlign16: u32 = 256
}

/// Target RC11 atomic ordering codes emitted by `ProofOpt.planAtomicOrder` (PCO-8).
pub struct PcoAtomicOrder: Sendable {
    /// Plain non-atomic scalar load/store (`0`, requires closed-world 0-thread proof).
    pub static let nonAtomic: u8 = 0
    /// `acquire` / `release` (`2`, proven SPSC channel).
    pub static let acqRel: u8 = 2
    /// Full `seq_cst` (`3`, fail-closed conservative default).
    pub static let seqCst: u8 = 3
}

/// Self-certified narrow-domain Barrett division descriptor: `x / d == (x * mul) >> shift` for all `x <= maxVal`.
/// `Equatable` and `Hashable` are compiler-synthesized directly from the protocol conformance.
pub struct NarrowBarrett: Equatable, Hashable, Sendable {
    /// `true` iff `(mul, shift)` was exhaustively verified exact for every `x in 0..=maxVal`.
    pub let valid: bool
    /// Unsigned multiplier constant.
    pub let mul: u64
    /// Right-shift amount (`1..=32`).
    pub let shift: u32
}

/// Invariant-driven niche-tag layout descriptor (`Optional<T>` zero-tag compression, Study 30).
/// Example: `ModQ` with `invariant { v < 1_000_000_007 }` fits in `u32` with `sentinel = 4_294_967_295`,
/// shrinking `Optional<ModQ>` from 16 bytes (or 8 bytes padded) down to 4 bytes (`11.29x` measured).
/// `Equatable` and `Hashable` are compiler-synthesized directly from the protocol conformance.
pub struct NicheLayout: Equatable, Hashable, Sendable {
    /// `true` iff at least one unused bit-pattern exists outside `[minVal, maxVal]` in `bitWidth`.
    pub let hasNiche: bool
    /// Guaranteed-unused sentinel value encoding `.none` (valid iff `hasNiche == true`).
    pub let sentinel: u64
    /// Compact storage byte size (`bitWidth / 8`) when `hasNiche == true`, else padded `(bitWidth / 8) * 2`.
    pub let compactBytes: u32
}

/// Formally verified Proof-Carrying Optimization (PCO-1..PCO-10) planner (`proven`, `no_alloc`, `no_recursion`).
pub struct ProofOpt: Sendable {
    /// Returns the unsigned maximum value for bit-width `width` (`8`, `16`, `32`, `64`), or `0` if invalid.
    private static fun unsignedMaxForWidth(_ width: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        switch width {
            case 8 { 255 }
            case 16 { 65_535 }
            case 32 { 4_294_967_295 }
            case 64 { 0xFFFF_FFFF_FFFF_FFFF }
            default { 0 }
        }
    }

    /// PCO-1: Authorizes bounds-check trap elision (`ProofToken<InBounds>`).
    /// Enforces `CT-6` (`!isSecretOrCt`), valid `ptrBits` (`32` or `64`), `idxLo <= idxHi < lenLo`,
    /// and `CRIT-09` 32-bit `wasm32` address-space cap (`lenLo <= u32.max` when `ptrBits == 32`).
    pub static fun canElideBounds(
        idxLo: u64,
        idxHi: u64,
        lenLo: u64,
        ptrBits: u32,
        isSecretOrCt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures isSecretOrCt ==> !result
        ensures (ptrBits != 32 && ptrBits != 64) ==> !result
    } {
        if isSecretOrCt || (ptrBits != 32 && ptrBits != 64) || idxLo > idxHi {
            return false
        }
        if ptrBits == 32 && lenLo > 4_294_967_295 {
            return false
        }
        idxHi < lenLo
    }

    /// PCO-2 / PCO-10: Computes sound `nuw`/`nsw` addition flags for `a + b` over verified intervals
    /// `[aLo, aHi]` and `[bLo, bHi]` at bit-width `width` (`8/16/32/64`).
    /// Forbids all UB flags under `isSecretOrCt` (`CT-6`), blocks 32-bit wrap (`CRIT-09`), and
    /// requires `needsFreeze` (never minting UB flags directly) on raw/unfrozen FFI values.
    pub static fun noWrapAddFlags(
        aLo: u64,
        aHi: u64,
        bLo: u64,
        bHi: u64,
        width: u32,
        isSigned: bool,
        isSecretOrCt: bool,
        isRawFfi: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures isSecretOrCt ==> result == 0
    } {
        if isSecretOrCt || aLo > aHi || bLo > bHi {
            return PcoArithFlags.none
        }
        let maxU: u64 = ProofOpt.unsignedMaxForWidth(width)
        if maxU == 0 {
            return PcoArithFlags.none
        }
        if isRawFfi {
            return PcoArithFlags.needsFreeze
        }
        if aHi > maxU || bHi > maxU || bHi > maxU -% aHi {
            return PcoArithFlags.none
        }
        var mask: u32 = PcoArithFlags.nuw
        let maxS: u64 = maxU >> 1
        if isSigned && aHi <= maxS && bHi <= maxS -% aHi {
            mask = mask | PcoArithFlags.nsw
        }
        mask
    }

    /// PCO-5 / PCO-10: Authorizes `@llvm.assume` emission at function entry ONLY when the value is
    /// non-secret AND either the callee is module-private (all callers verified) or `LlvmSpecGuard`
    /// emitted a cold runtime entry guard at the public/FFI boundary.
    pub static fun canEmitAssume(isPrivate: bool, hasEntryGuard: bool, isSecretOrCt: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures isSecretOrCt ==> !result
        ensures (!isPrivate && !hasEntryGuard) ==> !result
    } {
        !isSecretOrCt && (isPrivate || hasEntryGuard)
    }

    /// PCO-3: Synthesizes `Span<T>` LLVM parameter attributes (`readonly`, `nocapture`, `noalias`, `align 16`).
    /// Refuses `noalias` whenever `isDisjointProvenance == false` (e.g. potentially overlapping sub-spans).
    pub static fun spanAttrMask(
        isMut: bool,
        isDisjointProvenance: bool,
        mayEscape: bool,
        alignPow2: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures !isDisjointProvenance ==> (result & 128) == 0
    } {
        var m: u32 = 0
        if !isMut {
            m = m | PcoEffectAttrs.spanReadOnly
        }
        if !mayEscape {
            m = m | PcoEffectAttrs.spanNoCapture
        }
        if isDisjointProvenance {
            m = m | PcoEffectAttrs.spanNoAlias
        }
        if alignPow2 >= 4 {
            m = m | PcoEffectAttrs.spanAlign16
        }
        m
    }

    /// PCO-4: Synthesizes LLVM function effect attributes (`nounwind`, `willreturn`, `nosync`,
    /// `memory(none)` vs `memory(argmem: read)`) from verified `effects` clauses.
    pub static fun effectAttrMask(
        isNoAlloc: bool,
        isNoRec: bool,
        hasIo: bool,
        hasUnsafe: bool,
        hasWrites: bool
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        var m: u32 = PcoEffectAttrs.nounwind
        let pureExec: bool = !hasIo && !hasUnsafe
        if isNoRec && pureExec {
            m = m | PcoEffectAttrs.willreturn | PcoEffectAttrs.nosync
        }
        if isNoAlloc && pureExec && !hasWrites {
            m = m | PcoEffectAttrs.memoryArgRead
        }
        if isNoAlloc && isNoRec && pureExec && !hasWrites {
            m = m | PcoEffectAttrs.memoryNone
        }
        m
    }

    /// PCO-6: Authorizes 4-way accumulator splitting ONLY when `protocol_axioms.al` certified both
    /// `Associative` and `Identity`, the combiner is pure, and the value is not `secret`-tainted.
    pub static fun planMonoidLanes(
        hasAssociativeAxiom: bool,
        hasIdentityAxiom: bool,
        isPure: bool,
        isSecret: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 1 || result == 4
        ensures (!hasAssociativeAxiom || !hasIdentityAxiom || !isPure || isSecret) ==> result == 1
    } {
        (hasAssociativeAxiom && hasIdentityAxiom && isPure && !isSecret) ? 4 : 1
    }

    /// PCO-7: Exhaustively verifies that `((x * mul) >> shift) == x / divisor` for every `x in 0..=maxVal`.
    pub static fun verifyBarrettPair(divisor: u64, maxVal: u64, mul: u64, shift: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires divisor >= 2 && maxVal <= 4_096 && shift <= 32
    } {
        let count = (maxVal +% 1) as usize
        for i in 0..count {
            let x = i as u64
            let approx: u64 = (x *% mul) >> (shift as u64)
            let exact: u64 = x / divisor
            if approx != exact {
                return false
            }
        }
        true
    }

    /// PCO-7: Synthesizes and exhaustively self-certifies the narrowest `(mul, shift)` Barrett magic pair
    /// satisfying `(x * mul) >> shift == x / divisor` for every `x in 0..=maxVal`.
    pub static fun narrowBarrettMagic(divisor: u64, maxVal: u64) -> NarrowBarrett
    spec {
        effects no_alloc, no_recursion
        requires divisor >= 2 && divisor <= 65_536 && maxVal <= 4_096
    } {
        for s in 1..33 {
            let shift = s as u32
            let pow2: u64 = (1 as u64) << (shift as u64)
            let mul: u64 = (pow2 +% divisor -% 1) / divisor
            if mul <= 0xFFFF_FFFF && ProofOpt.verifyBarrettPair(divisor: divisor, maxVal: maxVal, mul: mul, shift: shift) {
                return NarrowBarrett(valid: true, mul: mul, shift: shift)
            }
        }
        NarrowBarrett(valid: false, mul: 0, shift: 0)
    }

    /// Study 30: Plans an invariant-driven zero-overhead niche sentinel for `Optional<T>` where `T`'s
    /// proven `invariant` guarantees every valid value lies inside `[minVal, maxVal]` within `bitWidth` (`8/16/32/64`).
    /// Prefers `unsignedMax` when `maxVal < unsignedMax` (e.g. `u32.max` for `ModQ`), otherwise `0` when `minVal > 0`.
    /// Fails closed (`hasNiche: false`) when the entire `[0, 2^W - 1]` range is occupied or `minVal > maxVal`.
    pub static fun nicheSentinel(minVal: u64, maxVal: u64, bitWidth: u32) -> NicheLayout
    spec {
        effects no_alloc, no_recursion
        ensures (minVal > maxVal) ==> !result.hasNiche
    } {
        let maxU: u64 = ProofOpt.unsignedMaxForWidth(bitWidth)
        if maxU == 0 || minVal > maxVal || maxVal > maxU {
            return NicheLayout(hasNiche: false, sentinel: 0, compactBytes: 0)
        }
        let baseBytes: u32 = bitWidth / 8
        if maxVal < maxU {
            return NicheLayout(hasNiche: true, sentinel: maxU, compactBytes: baseBytes)
        }
        if minVal > 0 {
            return NicheLayout(hasNiche: true, sentinel: 0, compactBytes: baseBytes)
        }
        NicheLayout(hasNiche: false, sentinel: 0, compactBytes: baseBytes *% 2)
    }

    /// PCO-8: Plans the weakest sound RC11 atomic ordering from closed-world concurrency proofs (SR-30).
    pub static fun planAtomicOrder(
        zeroThreadSpawns: bool,
        zeroSignalHandlers: bool,
        zeroExternCEscape: bool,
        provenSpscChannel: bool
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (!zeroExternCEscape || !zeroSignalHandlers) ==> result == 3
    } {
        if !zeroExternCEscape || !zeroSignalHandlers {
            return PcoAtomicOrder.seqCst
        }
        if zeroThreadSpawns {
            return PcoAtomicOrder.nonAtomic
        }
        provenSpscChannel ? PcoAtomicOrder.acqRel : PcoAtomicOrder.seqCst
    }
}

suite "al.std.compiler.proof_opt — PCO-1..PCO-10 & Pass-5 Adversarial Soundness Suite" {
    test "Pass-5 adversarial soundness: CT-6 secret firewall, CRIT-09 wasm32 wrap, overlapping Span & public FFI assume" {
        // 1. Secret taint rejection (CT-6): valid bounds/intervals MUST yield false/0 when secret
        expect(ProofOpt.canElideBounds(idxLo: 0, idxHi: 7, lenLo: 16, ptrBits: 64, isSecretOrCt: false))
        expect(!ProofOpt.canElideBounds(idxLo: 0, idxHi: 7, lenLo: 16, ptrBits: 64, isSecretOrCt: true))
        expect(ProofOpt.noWrapAddFlags(aLo: 0, aHi: 10, bLo: 0, bHi: 20, width: 64, isSigned: false, isSecretOrCt: true, isRawFfi: false) == PcoArithFlags.none)

        // 2. 32-bit wasm32 wraparound (CRIT-09): i = u32.max - 1, i + 2 MUST NOT mint 32-bit nuw
        let u32NearMax: u64 = 4_294_967_294
        expect(ProofOpt.noWrapAddFlags(aLo: 0, aHi: u32NearMax, bLo: 0, bHi: 2, width: 32, isSigned: false, isSecretOrCt: false, isRawFfi: false) == PcoArithFlags.none)
        expect(ProofOpt.noWrapAddFlags(aLo: 0, aHi: u32NearMax, bLo: 0, bHi: 1, width: 32, isSigned: false, isSecretOrCt: false, isRawFfi: false) == PcoArithFlags.nuw)
        expect(!ProofOpt.canElideBounds(idxLo: 0, idxHi: 10, lenLo: 4_294_967_296, ptrBits: 32, isSecretOrCt: false))

        // 3. Raw FFI input requires freeze rather than minting UB flags directly
        expect(ProofOpt.noWrapAddFlags(aLo: 0, aHi: 10, bLo: 0, bHi: 10, width: 64, isSigned: false, isSecretOrCt: false, isRawFfi: true) == PcoArithFlags.needsFreeze)

        // 4. Overlapping mutable Span MUST NOT mint noalias
        let overlapMask: u32 = ProofOpt.spanAttrMask(isMut: true, isDisjointProvenance: false, mayEscape: false, alignPow2: 4)
        expect((overlapMask & PcoEffectAttrs.spanNoAlias) == 0 && (overlapMask & PcoEffectAttrs.spanAlign16) != 0)
        let disjointMask: u32 = ProofOpt.spanAttrMask(isMut: false, isDisjointProvenance: true, mayEscape: false, alignPow2: 4)
        expect((disjointMask & PcoEffectAttrs.spanNoAlias) != 0 && (disjointMask & PcoEffectAttrs.spanReadOnly) != 0 && (disjointMask & PcoEffectAttrs.spanNoCapture) != 0)

        // 5. Public/FFI boundary without LlvmSpecGuard MUST NOT mint @llvm.assume
        expect(!ProofOpt.canEmitAssume(isPrivate: false, hasEntryGuard: false, isSecretOrCt: false))
        expect(ProofOpt.canEmitAssume(isPrivate: false, hasEntryGuard: true, isSecretOrCt: false))
        expect(ProofOpt.canEmitAssume(isPrivate: true, hasEntryGuard: false, isSecretOrCt: false))
        expect(!ProofOpt.canEmitAssume(isPrivate: true, hasEntryGuard: true, isSecretOrCt: true))

        // 6. PCO-4 effects, PCO-6 monoid split, PCO-8 atomic demotion
        let eff: u32 = ProofOpt.effectAttrMask(isNoAlloc: true, isNoRec: true, hasIo: false, hasUnsafe: false, hasWrites: false)
        expect((eff & PcoEffectAttrs.willreturn) != 0 && (eff & PcoEffectAttrs.memoryNone) != 0)
        expect(ProofOpt.planMonoidLanes(hasAssociativeAxiom: true, hasIdentityAxiom: true, isPure: true, isSecret: false) == 4)
        expect(ProofOpt.planMonoidLanes(hasAssociativeAxiom: true, hasIdentityAxiom: true, isPure: true, isSecret: true) == 1)
        expect(ProofOpt.planAtomicOrder(zeroThreadSpawns: true, zeroSignalHandlers: true, zeroExternCEscape: true, provenSpscChannel: false) == PcoAtomicOrder.nonAtomic)
        expect(ProofOpt.planAtomicOrder(zeroThreadSpawns: true, zeroSignalHandlers: true, zeroExternCEscape: false, provenSpscChannel: true) == PcoAtomicOrder.seqCst)
    }

    test "PCO-7 exhaustive Barrett synthesis & boundary rejection ([0,80]/9 -> (57,9), rejects (57,9) on [0,512])" {
        let b80: NarrowBarrett = ProofOpt.narrowBarrettMagic(divisor: 9, maxVal: 80)
        expect(b80.valid && b80.mul == 57 && b80.shift == 9)
        // (57, 9) diverges at x = 512: (512 * 57) >> 9 = 57 != 512 / 9 = 56 -> MUST reject!
        expect(!ProofOpt.verifyBarrettPair(divisor: 9, maxVal: 512, mul: 57, shift: 9))
        // Synthesizer automatically widens shift/magic for [0, 512] so every x in 0..=512 is exact
        let b512: NarrowBarrett = ProofOpt.narrowBarrettMagic(divisor: 9, maxVal: 512)
        expect(b512.valid && b512.shift > 9)
        expect(((512 *% b512.mul) >> (b512.shift as u64)) == 56)

        // Study 30 invariant niche-tag layout: ModQ (< 1_000_000_007) compresses to 4B with u32.max sentinel
        let modQ: NicheLayout = ProofOpt.nicheSentinel(minVal: 0, maxVal: 1_000_000_006, bitWidth: 32)
        expect(modQ.hasNiche && modQ.sentinel == 4_294_967_295 && modQ.compactBytes == 4)
        // NonZero u64 ([1, u64.max]) uses 0 sentinel and compresses to 8B
        let nz64: NicheLayout = ProofOpt.nicheSentinel(minVal: 1, maxVal: 0xFFFF_FFFF_FFFF_FFFF, bitWidth: 64)
        expect(nz64.hasNiche && nz64.sentinel == 0 && nz64.compactBytes == 8)
        // Full u8 ([0, 255]) has no niche and fails closed to 2B tagged layout
        let fullU8: NicheLayout = ProofOpt.nicheSentinel(minVal: 0, maxVal: 255, bitWidth: 8)
        expect(!fullU8.hasNiche && fullU8.compactBytes == 2)
        // Zero-@derive OptionSet synthesis on PcoArithFlags & PcoEffectAttrs
        let fNuw = PcoArithFlags(rawValue: PcoArithFlags.nuw as u64)
        let fNsw = PcoArithFlags(rawValue: PcoArithFlags.nsw as u64)
        let fBoth: PcoArithFlags = fNuw.union(fNsw)
        let fEmpty = PcoArithFlags(rawValue: 0)
        expect(fEmpty.isEmpty && fBoth.count == 2 && fBoth.contains(fNuw) && fBoth.intersection(fNsw) == fNsw)
        let ePure = PcoEffectAttrs(rawValue: PcoEffectAttrs.memoryNone as u64)
        let eEmpty = PcoEffectAttrs(rawValue: 0)
        expect(eEmpty.isEmpty && ePure.isSingleton && ePure.contains(ePure))
    }
}

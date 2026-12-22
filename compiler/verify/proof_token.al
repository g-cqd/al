/// Breakthrough Rounds C, D & G: Proof-Gated UB (`ProofToken` + LRAT + `freeze`),
/// RC11 Atomic-Demotion Witness, and GPU FTZ-Aware Floating-Point Error Bounds (`proven`).
proven mod compiler.verify.proof_token

use compiler.semir.verify_lrat

/// Unforgeable proof-witness token gating LLVM UB-exploiting flags (`nuw`/`nsw`/`inbounds`/`nonnull`)
/// under AX-1 (never granted for `secret` or `constant_time` values).
pub struct ProofToken: Sendable {
    /// Bitmask of certified facts (`1=nuw`, `2=nsw`, `4=inbounds`, `8=nonZero`, `16=lratUnsat`).
    pub let factMask: u32
    /// Whether the underlying obligation was independently checked (`RupChecker` / `SemLratChecker`).
    pub let certified: bool
    /// Whether LLVM `freeze` is mandatory before hoisting across a conditional branch.
    pub let needsFreeze: bool

    invariant {
        self.factMask <= 31
    }

    /// Mint a `ProofToken` ONLY after checking that the target value is non-secret AND the LRAT UNSAT
    /// certificate verifies independently in linear time (`SemLratChecker.verifyLratProof`).
    pub static fun mintFromLrat(
        desiredMask: u32, isSecretOrCt: bool, isSpeculativelyHoisted: bool,
        cnf: inout Span<u32>, origCnfLen: usize, offs: inout Span<u32>,
        proof: Span<u32>, proofLen: usize, numVars: u32
    ) -> ProofToken
    spec {
        effects no_alloc, no_recursion
        requires desiredMask <= 15 && origCnfLen <= cnf.count && cnf.count <= 1_000_000
        requires proofLen <= proof.count && proof.count <= 1_000_000
    } {
        if isSecretOrCt {
            return ProofToken(factMask: 0, certified: false, needsFreeze: true)
        }
        let ok: bool = SemLratChecker.verifyLratProof(&cnf, origCnfLength: origCnfLen, &offs, proof, proofLength: proofLen, numVariables: numVars)
        if !ok {
            return ProofToken(factMask: 0, certified: false, needsFreeze: true)
        }
        ProofToken(factMask: desiredMask + 16, certified: true, needsFreeze: isSpeculativelyHoisted)
    }

    /// Returns `true` iff LLVM `nuw`/`nsw` emission is sound under this token.
    pub fun allowsNoWrap() -> bool
    spec { effects no_alloc, no_recursion } {
        self.certified && (self.factMask & 3) != 0
    }
}

/// RC11 / C++20 memory-ordering synthesis & single-thread atomic-demotion witness (Breakthrough C).
pub struct AtomicOrderWitness: Sendable {
    pub static fun relaxed() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun acquire() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun release() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun acqRel() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun seqCst() -> u32 spec { effects no_alloc, no_recursion } { 5 }

    /// Sound closed-world single-thread demotion predicate: demoting `Atomic`/`Atomic32` to non-atomic
    /// scalar IR is sound ONLY when zero threads, zero async signal handlers, and zero foreign callbacks exist.
    pub static fun canDemoteToScalar(
        hasThreadSpawn: bool, hasSignalHandler: bool, hasForeignCallback: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (!hasThreadSpawn && !hasSignalHandler && !hasForeignCallback)
    } {
        !hasThreadSpawn && !hasSignalHandler && !hasForeignCallback
    }

    /// Synthesizes minimum sound RC11 ordering for a channel/publication edge:
    /// - Single-thread proven -> `0` (demoted scalar)
    /// - Unidirectional SPSC/publication -> `release` (store) / `acquire` (load)
    /// - Store-buffering / Dekker total-order dependence -> `seqCst`
    pub static fun minimumOrdering(
        singleThreadProven: bool, needsTotalOrder: bool, isWrite: bool, isRmw: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 5
    } {
        if singleThreadProven {
            return 0
        }
        if needsTotalOrder {
            return AtomicOrderWitness.seqCst()
        }
        if isRmw {
            return AtomicOrderWitness.acqRel()
        }
        isWrite ? AtomicOrderWitness.release() : AtomicOrderWitness.acquire()
    }
}

/// GPU `--ftz` (flush-to-zero) outward-rounded floating-point error bound tracker (Breakthrough G).
/// Tracks worst-case absolute error in fixed-point units of `2^-32` (scaled by `1 << 32` for integer proof).
pub struct FloatFtzBound: Sendable {
    /// Unit roundoff numerator in `2^-24` units (`1` for `f32`, `8192` for `f16`).
    pub let unitRoundoff: u64
    /// Subnormal flush-to-zero floor penalty (`1` when `--ftz` enabled, `0` under strict IEEE-754).
    pub let ftzPenalty: u64
    /// Accumulated conservative ULP + FTZ error units across chained operations.
    pub let errorUnits: u64
    /// Number of operations accumulated.
    pub let opCount: u32

    invariant {
        self.unitRoundoff >= 1 && self.opCount <= 1_000_000
    }

    /// Exact zero-error initial bound for `f32` (`isF16 == false`) or `f16` (`isF16 == true`), with optional GPU `--ftz`.
    pub static fun exact(isF16: bool, ftzEnabled: bool) -> FloatFtzBound
    spec { effects no_alloc, no_recursion } {
        FloatFtzBound(
            unitRoundoff: isF16 ? 8192 : 1,
            ftzPenalty: ftzEnabled ? (isF16 ? 16_384 : 2) : 0,
            errorUnits: 0,
            opCount: 0
        )
    }

    /// Advances error bound for one addition/FMA step (adds `unitRoundoff + ftzPenalty` outward).
    pub static fun stepOp(unitRoundoff: u64, ftzPenalty: u64, accError: u64, opCount: u32) -> FloatFtzBound
    spec {
        effects no_alloc, no_recursion
        requires unitRoundoff >= 1 && opCount < 1_000_000
    } {
        FloatFtzBound(
            unitRoundoff: unitRoundoff,
            ftzPenalty: ftzPenalty,
            errorUnits: accError +% unitRoundoff +% ftzPenalty,
            opCount: opCount + 1
        )
    }
}

test "ProofToken gates nuw/nsw on verified LRAT UNSAT and blocks secret/forged proofs" {
    var cnf: Span<u32> = [2, 0, 3, 0, 0, 0, 0, 0]
    var offs: Span<u32> = [0, 0, 2, 0, 0, 0, 0, 0]
    let validProof: Span<u32> = [3, 0, 1, 2, 0]
    let forgedProof: Span<u32> = [3, 0, 1, 0]

    let okTok: ProofToken = ProofToken.mintFromLrat(desiredMask: 3, isSecretOrCt: false, isSpeculativelyHoisted: true, &cnf, origCnfLen: 4, &offs, validProof, proofLen: 5, numVars: 2)
    expect(okTok.allowsNoWrap() && okTok.needsFreeze && (okTok.factMask & 16) != 0)

    let secTok: ProofToken = ProofToken.mintFromLrat(desiredMask: 3, isSecretOrCt: true, isSpeculativelyHoisted: false, &cnf, origCnfLen: 4, &offs, validProof, proofLen: 5, numVars: 2)
    expect(!secTok.allowsNoWrap() && !secTok.certified)

    let badTok: ProofToken = ProofToken.mintFromLrat(desiredMask: 3, isSecretOrCt: false, isSpeculativelyHoisted: false, &cnf, origCnfLen: 4, &offs, forgedProof, proofLen: 4, numVars: 2)
    expect(!badTok.allowsNoWrap() && !badTok.certified)
}

test "AtomicOrderWitness and FloatFtzBound enforce RC11 demotion safety and GPU FTZ penalties" {
    expect(AtomicOrderWitness.canDemoteToScalar(hasThreadSpawn: false, hasSignalHandler: false, hasForeignCallback: false))
    expect(!AtomicOrderWitness.canDemoteToScalar(hasThreadSpawn: true, hasSignalHandler: false, hasForeignCallback: false))
    expect(AtomicOrderWitness.minimumOrdering(singleThreadProven: true, needsTotalOrder: false, isWrite: true, isRmw: false) == 0)
    expect(AtomicOrderWitness.minimumOrdering(singleThreadProven: false, needsTotalOrder: false, isWrite: true, isRmw: false) == AtomicOrderWitness.release())
    expect(AtomicOrderWitness.minimumOrdering(singleThreadProven: false, needsTotalOrder: true, isWrite: false, isRmw: false) == AtomicOrderWitness.seqCst())

    let ieee: FloatFtzBound = FloatFtzBound.exact(isF16: false, ftzEnabled: false)
    let ftz: FloatFtzBound = FloatFtzBound.exact(isF16: false, ftzEnabled: true)
    let eIeee: FloatFtzBound = FloatFtzBound.stepOp(unitRoundoff: ieee.unitRoundoff, ftzPenalty: ieee.ftzPenalty, accError: ieee.errorUnits, opCount: ieee.opCount)
    let eFtz: FloatFtzBound = FloatFtzBound.stepOp(unitRoundoff: ftz.unitRoundoff, ftzPenalty: ftz.ftzPenalty, accError: ftz.errorUnits, opCount: ftz.opCount)
    expect(eFtz.errorUnits > eIeee.errorUnits && eFtz.opCount == 1)
}

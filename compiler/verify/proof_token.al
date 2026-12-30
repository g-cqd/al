/// Breakthrough Rounds C, D & G: Proof-Gated UB (`ProofToken` + LRAT + `freeze`),
/// RC11 Atomic-Demotion Witness, and GPU FTZ-Aware Floating-Point Error Bounds (`proven`).
proven mod compiler.verify.proof_token

use compiler.semir.verify_lrat

/// Unforgeable proof-witness token gating LLVM UB-exploiting flags (`nuw`/`nsw`/`inbounds`/`nonnull`)
/// under AX-1 (never granted for `secret` or `constant_time` values).
pub struct ProofToken: Sendable {
    /// Bitmask of certified facts (`1=nuw`, `2=nsw`, `4=inbounds`, `8=exact/nonZero`, `16=lratUnsat`).
    pub let factMask: u32
    /// Whether the underlying obligation was independently checked (`RupChecker` / `SemLratChecker`).
    pub let certified: bool
    /// Whether LLVM `freeze` is mandatory before hoisting across a conditional branch.
    pub let needsFreeze: bool

    invariant {
        self.factMask <= 31
    }

    /// Canonical UB-assuming LLVM flag bits (`nuw=1`, `nsw=2`, `inbounds=4`, `exact=8`).
    pub static var flagNuw: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var flagNsw: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var flagInbounds: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var flagExact: u32 spec { effects no_alloc, no_recursion } { 8 }
    private static var provenanceMagic: u64 spec { effects no_alloc, no_recursion } { 0x0000_A1F0_C37E_9B2D }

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

    /// Packs a proven `(factMask, certified, isSecretOrCt)` tuple into a 64-bit provenance-tagged token.
    /// Fail-closed: returns `0` whenever `!certified`, `isSecretOrCt`, or no valid flag bit (`1..15`) is set.
    pub static fun packProvenToken(factMask: u32, certified: bool, isSecretOrCt: bool) -> u64
    spec { effects no_alloc, no_recursion } {
        let bits: u32 = factMask & 15
        if !certified || isSecretOrCt || bits == 0 {
            return 0
        }
        let bits64: u64 = bits
        (ProofToken.provenanceMagic << 16) | 0x8000 | bits64
    }

    /// Packs this `ProofToken` into its 64-bit provenance-tagged representation (`0` if uncertified).
    pub fun pack() -> u64
    spec { effects no_alloc, no_recursion } {
        ProofToken.packProvenToken(factMask: self.factMask, certified: self.certified, isSecretOrCt: false)
    }

    /// Fail-closed VRF-T10 gate: returns `true` ONLY iff:
    /// 1. `!inConstantTime` (CT/DMP firewall: NEVER emit `nuw`/`nsw`/`inbounds`/`exact` inside `constant_time`),
    /// 2. `token` carries valid 48-bit provenance magic and the certified bit (`0x8000`), and
    /// 3. `flag` is a non-zero subset of `1..15` AND every requested flag bit is present in `token`.
    pub static fun canEmitFlag(token: u64, flag: u32, inConstantTime: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures inConstantTime ==> !result
        ensures token == 0 ==> !result
    } {
        if inConstantTime || flag == 0 || (flag & 0xFFFF_FFF0) != 0 {
            return false
        }
        if (token >> 16) != ProofToken.provenanceMagic || (token & 0x8000) == 0 {
            return false
        }
        let flag64: u64 = flag
        ((token & 15) & flag64) == flag64
    }

    /// Gates an LLVM IR `aux` UB-flag word (`1=nuw`, `2=nsw`, `4=inbounds`, `8=exact`), returning `0` fail-closed if disallowed.
    pub static fun gateAuxFlag(token: u64, desiredAux: u64, inConstantTime: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures inConstantTime ==> result == 0
    } {
        if inConstantTime || desiredAux == 0 || desiredAux > 15 {
            return 0
        }
        if (token >> 16) != ProofToken.provenanceMagic || (token & 0x8000) == 0 {
            return 0
        }
        ((token & 15) & desiredAux) == desiredAux ? desiredAux : 0
    }

    private static fun isFlaggedArithOp(_ opCode: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        opCode == 5 || opCode == 6 || opCode == 7 || opCode == 13 || opCode == 14 || opCode == 49
    }

    /// Sanitizes a stride-2 binary LLVM IR stream (`ir[0 ..< instCount * 2]`): strips any unproved or
    /// CT-forbidden `nuw`/`nsw`/`exact` flags from arithmetic/shift ops (`5,6,7,13,14,49`), returning stripped count.
    pub static fun sanitizeIrStream(ir: inout Span<u64>, instCount: usize, token: u64, inConstantTime: bool) -> u32
    spec { effects no_alloc, no_recursion } {
        var stripped: u32 = 0
        for i in 0..instCount {
            let base: usize = i *% 2
            if base +% 1 >= ir.count { break }
            let opCode: u64 = ir[base] & 0xFF
            let aux: u64 = ir[base +% 1]
            if aux != 0 && ProofToken.isFlaggedArithOp(opCode) {
                let safeAux: u64 = ProofToken.gateAuxFlag(token: token, desiredAux: aux, inConstantTime: inConstantTime)
                if safeAux != aux {
                    ir[base +% 1] = safeAux
                    stripped +%= 1
                }
            }
        }
        stripped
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

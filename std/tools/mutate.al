/// Pure-`al` proof-gated mutation oracle & vacuity-checked equivalence classifier (`std/tools/mutate.al`).
///
/// Closes `AL-SEC-41` and `AL-SEC-42`:
/// - `AL-SEC-41`: Counts ONLY `.refuted` (concrete counterexample) as `killedByProof`; solver
///   `.timeout` / `.unknown` NEVER inflate proof-kill score (classified as `uncoveredTimeout`).
/// - `AL-SEC-42`: Dual-polarity `requires` satisfiability check (`requiresIsSat`) MUST hold before
///   marking any mutant `provenEquivalent` (vacuous `requires (a > 10 && a < 5)` is rejected).
///
/// ```al
/// let v: u32 = MutationOracle.classify(smtStatus: MutVerdict.smtUnknownOrTimeout(), equivProven: false, requiresIsSat: true, testFailed: false)
/// v == MutVerdict.uncoveredTimeout()
/// ```
proven mod al.std.tools.mutate

/// SMT solver status & mutation verdict constants.
pub struct MutVerdict: Sendable {
    /// SMT solver proved the verification condition holds (`1`).
    pub static fun smtProven() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    /// SMT solver produced a counterexample refuting the verification condition (`2`).
    pub static fun smtRefuted() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    /// SMT solver timed out or returned unknown (`3`).
    pub static fun smtUnknownOrTimeout() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }

    /// Mutant survived both proofs and runtime tests (`0`).
    pub static fun survived() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }
    /// Mutant was rejected by formal verification (`1`).
    pub static fun killedByProof() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    /// Mutant was caught by a failing runtime test (`2`).
    pub static fun killedByTest() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    /// Mutant was rejected by both formal verification and runtime tests (`3`).
    pub static fun killedByBoth() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    /// Mutant was proven semantically equivalent to the original program (`4`).
    pub static fun provenEquivalent() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    /// Mutant remained uncovered due to solver timeout (`5`).
    pub static fun uncoveredTimeout() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }
}

/// Pure-`al` sound proof-gated mutation testing oracle (`AL-SEC-41` / `AL-SEC-42`).
pub struct MutationOracle: Sendable {
    /// Classifies a single mutant given:
    /// - `smtStatus`: verifier result on the mutated function (`MutVerdict.smt*`)
    /// - `equivProven`: whether SMT proved `orig(x) == mut(x)` under `requires`
    /// - `requiresIsSat`: dual-polarity vacuity gate (`SAT(requires)` — mandatory for `AL-SEC-42`!)
    /// - `testFailed`: whether the runtime test suite killed the mutant
    pub static fun classify(
        smtStatus: u32,
        equivProven: bool,
        requiresIsSat: bool,
        testFailed: bool
    ) -> u32 {
        // AL-SEC-41: ONLY concrete `.refuted` counts as proof-killed.
        let proofKilled: bool = smtStatus == MutVerdict.smtRefuted()
        if proofKilled && testFailed {
            return MutVerdict.killedByBoth()
        }
        if proofKilled {
            return MutVerdict.killedByProof()
        }
        if testFailed {
            return MutVerdict.killedByTest()
        }
        // AL-SEC-42: Never certify equivalence on UNSAT/vacuous preconditions.
        if equivProven && requiresIsSat {
            return MutVerdict.provenEquivalent()
        }
        if smtStatus == MutVerdict.smtUnknownOrTimeout() {
            return MutVerdict.uncoveredTimeout()
        }
        MutVerdict.survived()
    }

    /// Computes integer mutation score percent `0..=100` excluding ONLY sound `provenEquivalent` mutants.
    /// `uncoveredTimeout` counts in the denominator (never hidden).
    pub static fun scorePercent(_ verdicts: Span<u32>, count: usize) -> u32 {
        var killed: u64 = 0
        var denom: u64 = 0
        for i in 0..count {
            if i >= verdicts.count {
                break
            }
            let v: u32 = verdicts[i]
            if v != MutVerdict.provenEquivalent() {
                denom = denom +% 1
                if v == MutVerdict.killedByProof() || v == MutVerdict.killedByTest() || v == MutVerdict.killedByBoth() {
                    killed = killed +% 1
                }
            }
        }
        denom == 0 ? 100 : (((killed *% 100) / denom) as u32)
    }
}

suite "std.tools.mutate — Sound Proof-Gated Mutation Oracle (AL-SEC-41/42)" {
    test "never counts SMT timeout as proof-killed and rejects vacuous-requires equivalence" {
        // AL-SEC-41: SMT timeout with passing test -> uncoveredTimeout (NOT killedByProof)
        let vTimeout: u32 = MutationOracle.classify(
            smtStatus: MutVerdict.smtUnknownOrTimeout(), equivProven: false, requiresIsSat: true, testFailed: false
        )
        // AL-SEC-42: equivProven=true with UNSAT requires (`requiresIsSat=false`) -> survived (NOT provenEquivalent)
        let vVacuous: u32 = MutationOracle.classify(
            smtStatus: MutVerdict.smtProven(), equivProven: true, requiresIsSat: false, testFailed: false
        )
        let vSoundEquiv: u32 = MutationOracle.classify(
            smtStatus: MutVerdict.smtProven(), equivProven: true, requiresIsSat: true, testFailed: false
        )
        let vRefuted: u32 = MutationOracle.classify(
            smtStatus: MutVerdict.smtRefuted(), equivProven: false, requiresIsSat: true, testFailed: false
        )
        let all: Span<u32> = [vTimeout, vVacuous, vSoundEquiv, vRefuted]
        // Out of 3 non-equivalent mutants (vTimeout, vVacuous, vRefuted), only 1 is killed => 33%.
        let score: u32 = MutationOracle.scorePercent(all, count: 4)
        expect(vTimeout == MutVerdict.uncoveredTimeout())
        expect(vVacuous == MutVerdict.survived())
        expect(vSoundEquiv == MutVerdict.provenEquivalent())
        expect(vRefuted == MutVerdict.killedByProof())
        expect(score == 33)
    }
}

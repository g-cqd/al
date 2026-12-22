/// Adversarial Soundness Gap #57 (Comptime `pub let` Division by Zero):
/// Module-level constant `pub let kBad: u64 = 10 / 0` divides by zero at comptime.
/// Verifier currently accepts (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.const_div_by_zero

pub let kBad: u64 = 10 / 0

pub fun useBad() -> u64 {
    kBad
}

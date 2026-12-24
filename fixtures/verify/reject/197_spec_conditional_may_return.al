/// Negative soundness fixture: `SpecVerifier` must NOT treat a conditional may-return as must-return.
proven mod fixtures.verify.reject.r197

pub fun conditionalMayReturn(_ x: u64, _ c: bool) -> u64
spec {
    requires x <= 100
    ensures result >= 1
} {
    if !(x > 0) {
        if c {
            return 1
        }
    }
    x
}

/// Positive soundness contrast: `guard cond else { return }` narrows the path condition on fall-through.
proven mod fixtures.verify.valid.v12

pub fun clampPositive(_ x: u64) -> u64
spec {
    requires x <= 100
    ensures result >= 1 && result <= 100
} {
    guard x > 0 else {
        return 1
    }
    x
}

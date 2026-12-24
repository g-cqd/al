/// Negative soundness fixture: `SpecVerifier` must NOT wrap 64-bit relational difference on large negative/positive bounds.
proven mod fixtures.verify.reject.r198

pub fun relationalI64Wrap(_ x: i64, _ y: i64) -> i64
spec {
    requires x >= -6_000_000_000_000_000_000 && x <= -5_000_000_000_000_000_000
    requires y >= 5_000_000_000_000_000_000 && y <= 6_000_000_000_000_000_000
    ensures result >= y
} {
    x
}

/// W10 Red-TDD (SOTA Audit Section 2 — Dormant `!range`, `add nsw`, `exact`, `freeze` + `CT-6`):
/// - Public bounded signed add (`requires a >= -100 && a <= 100 && b >= -100 && b <= 100`) -> SHOULD emit `add nsw`.
/// - Public bounded return (`ensures result <= 80`) -> SHOULD emit LLVM `!range` metadata (`api[109..114]`).
/// - Secret bounded add inside `effects constant_time` -> MUST NEVER emit `nsw` or `!range` (`CT-6`).
proven mod fixtures.verify.pco.w10_range_nsw_exact_freeze

/// Signed bounded addition (`[-100, 100] + [-100, 100] -> [-200, 200]`), eligible for `add nsw`.
pub fun pcoBoundedSignedAdd(_ a: i64, _ b: i64) -> i64
spec {
    effects no_alloc, no_recursion
    requires a >= -100 && a <= 100 && b >= -100 && b <= 100
    ensures result >= -200 && result <= 200
} {
    a + b
}

/// Bounded cell decoder (`0..=80`), eligible for LLVM `!range !{i64 0, i64 81}` metadata on call/ret.
pub fun pcoBoundedCell80(_ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 80
    ensures result <= 80
} {
    x
}

/// Constant-time secret signed add: MUST NEVER emit `add nsw` or `!range` (`CT-6` firewall).
pub fun pcoSecretSignedCtAdd(_ a: secret i64, _ b: secret i64) -> secret i64
spec {
    effects constant_time, no_alloc, no_recursion
} {
    a +% b
}

suite "W10 Red-TDD — Dormant !range, add nsw & CT-6 Secret Firewall" {
    test "signed bounded add and bounded cell return exact values" {
        expect(pcoBoundedSignedAdd(-40, 15) == -25)
        expect(pcoBoundedCell80(80) == 80)
    }
}

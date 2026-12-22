/// Adversarial Soundness Gap #45 (Signed Division Overflow UB/Trap):
/// `i64.min / -1` overflows signed 64-bit division (`SIGFPE` on x86-64, LLVM poison/UB).
/// `requires b != 0` alone is insufficient; must also prove `!(a == i64.min && b == -1)` (`rc=4`).
proven mod fixtures.verify.xfail_gaps.signed_div_i64_min_neg1

pub fun signedDivMin(_ a: i64, _ b: i64) -> i64
spec {
    effects no_alloc, no_recursion
    requires b != 0
} {
    a / b
}

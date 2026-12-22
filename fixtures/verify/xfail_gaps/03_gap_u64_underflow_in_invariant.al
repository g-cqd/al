/// Soundness gap challenge: `n: u64` starts at `0` (`0 <= 10`), and `self.n -%= 1` wraps to `u64.max` (`18446744073709551615 > 10`)!
/// Currently returns `rc=0` because `InvariantVerifier` models `-%=` as signed subtraction (`0 - 1 = -1 <= 10`) rather than unsigned modular wrap!
proven mod fixtures.verify.xfail_gaps.gap_u64_underflow_in_invariant

pub struct UnderflowWrap {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        UnderflowWrap(n: 0)
    }

    pub mutating fun decUnchecked() {
        self.n -%= 1
    }
}

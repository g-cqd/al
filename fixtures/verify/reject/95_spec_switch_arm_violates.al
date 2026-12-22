/// Soundness gap: `switch` `default` arm returns `99`, violating `ensures result <= 10` (`SpecVerifier` does not yet evaluate `switch` expressions).
proven mod fixtures.verify.xfail_gaps.gap_switch_arm_violates_spec

pub fun badSwitch(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 3
    ensures result <= 10
} {
    switch x {
        case 0 { 1 }
        case 1 { 2 }
        default { 99 }
    }
}

/// Adversarial Soundness Gap #40 (Phase 22 Security / IFC):
/// Phase 22 `switch` `case` `if`-guard branching directly on a `secret u64` inside `effects constant_time`.
/// Leaks the secret bit via conditional branch timing; must be rejected (`rc=4`) by IFC.
proven mod fixtures.verify.xfail_gaps.ifc_secret_in_switch_guard

pub enum SecTag {
    case val(u64)
}

pub fun secretGuard(_ s: secret u64) -> u64
spec {
    effects constant_time, no_alloc, no_recursion
} {
    let t = SecTag.val(1)
    switch t {
        case .val(_) if s == 0 { 1 }
        default { 2 }
    }
}

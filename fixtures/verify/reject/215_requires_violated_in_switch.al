// Reject: call-site `requires` violation (`needPos(0)`) hidden inside a `switch` arm
// MUST be caught by `SpecSafety.checkCallSiteRequires` via unified `AstExprWalk.directSubNodes`.
proven mod fixtures.verify.reject.requires_violated_in_switch

fun needPos(_ n: u32) -> u32
spec { requires n >= 1 } {
    n
}

pub fun callerInSwitch(_ k: u32) -> u32 {
    switch k {
        case 0 { return needPos(0) }
        default { return needPos(1) }
    }
    1
}

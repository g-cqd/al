// Reject: division by an unguarded possibly-zero parameter inside a `switch` arm MUST be caught
// by `SpecSafety.checkDivByZeroExpr` via unified `AstExprWalk.directSubNodes`.
proven mod fixtures.verify.reject.div_by_zero_in_switch

pub fun badDivInSwitch(_ a: u32, _ d: u32, _ tag: u32) -> u32
spec { requires a <= 1000 } {
    switch tag {
        case 0 { return a / d }
        default { return 0 }
    }
}

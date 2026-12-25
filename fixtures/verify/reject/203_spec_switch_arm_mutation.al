/// Reject fixture: `switch` arm mutation MUST join into post-switch environment (soundness).
proven mod reject_spec_switch_arm_mutation

pub fun switchMutates(_ k: u32) -> u32
spec { ensures result <= 10 } {
    var x: u32 = 0
    switch k {
        case 1 { x = 999 }
        default { x = 1 }
    }
    x
}

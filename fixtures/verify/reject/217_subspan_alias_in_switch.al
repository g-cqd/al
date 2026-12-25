// Reject: overlapping mutable sub-spans passed as `inout` arguments inside a `switch` arm MUST be caught
// by `SpecSafetyExt.walkSubspanBlock` via unified `AstExprWalk.directSubNodes`.
proven mod fixtures.verify.reject.subspan_alias_in_switch

fun writeTwo(_ a: inout Span<u8>, _ b: inout Span<u8>) {
    a[0] = 1
    b[0] = 2
}

pub fun badAliasInSwitch(_ k: u32) {
    var buf = Span<u8>(stack: 16)
    var s1: Span<u8> = buf[0..8]
    var s2: Span<u8> = buf[4..12]
    switch k {
        case 0 { writeTwo(&s1, &s2) }
        default {}
    }
}

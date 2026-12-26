/// Reject #244: 2-hop transitive `effects unsafe` call chain (`bad -> mid -> rawRead`) inside `effects no_alloc`.
proven mod fixtures.verify.reject.effect_two_hop_unsafe_in_no_alloc

fun rawRead(_ p: *u8) -> u8
spec { effects unsafe } {
    *p
}

fun mid(_ p: *u8) -> u8
spec { effects unsafe } {
    rawRead(p)
}

pub fun bad(_ p: *u8) -> u8
spec { effects no_alloc, no_recursion } {
    mid(p)
}

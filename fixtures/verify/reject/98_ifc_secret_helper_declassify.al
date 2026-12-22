/// Soundness gap: passing `secret u64` to an unannotated helper `id(_ x: u64) -> u64` silently launders `secret` to public `u64`!
proven mod fixtures.verify.xfail_gaps.gap_ifc_secret_helper_declassify

private fun id(_ x: u64) -> u64 {
    x
}

pub fun sneakDeclassify(k: secret u64) -> u64 {
    id(k)
}

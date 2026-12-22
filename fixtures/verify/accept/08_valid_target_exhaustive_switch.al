/// Positive Contrast #08: valid `Target.os` & `Target.arch` comptime dispatch.
proven mod fixtures.verify.accept.valid_target_exhaustive_switch

pub fun hostPathSep() -> u8
spec {
    effects no_alloc, no_recursion
    ensures result == 47
} {
    if Target.os == .linux {
        return 47
    }
    47
}

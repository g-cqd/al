// Reject: constant out-of-bounds index `buf[99]` hidden inside an `if` branch on a `Span<u8>(stack: 4)`
// MUST be caught by `SpecSafety.checkStaticSpanOob` via unified `AstExprWalk.directSubNodes`.
proven mod fixtures.verify.reject.static_oob_in_if

pub fun badIndexInIf(_ flag: bool) -> u8 {
    var buf = Span<u8>(stack: 4)
    if flag {
        return buf[99]
    }
    0
}

/// Negative fixture: passing the same `var x` twice as `inout` (`swapSame(&x, &x)`) violates exclusivity.
proven mod fixtures.verify.reject.own_inout_exclusivity_same_var

pub fun swapSame(a: inout u64, b: inout u64) {
    a = 1
    b = 2
}

pub fun callOverlap() -> u64 {
    var x: u64 = 0
    swapSame(&x, &x)
    x
}

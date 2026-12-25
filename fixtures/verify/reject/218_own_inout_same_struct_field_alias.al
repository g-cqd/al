/// Reject fixture: overlapping `inout` borrows of the SAME struct field (`&p.a, &p.a`) or whole struct + field (`&p, &p.a`) MUST still be rejected, even with disjoint struct-field `inout` splitting enabled.
proven mod reject_own_inout_same_field_alias

pub struct Pair {
    pub var a: u64
    pub var b: u64
}

pub fun bumpBoth(_ x: inout u64, _ y: inout u64) {
    x +%= 1
    y +%= 1
}

pub fun badAlias() -> u64 {
    var p = Pair(a: 1, b: 2)
    bumpBoth(&p.a, &p.a)
    p.a +% p.b
}

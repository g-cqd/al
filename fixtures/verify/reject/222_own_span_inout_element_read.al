// Reject (R6-P1-3): passing `&p.a` (`inout`) alongside reading the SAME field `p.a` (or double `inout` `&buf, &buf`)
// in one call MUST be rejected, while disjoint scalar field read `(&p.a, p.b)` remains legal.
mod fixtures.verify.reject.own_span_inout_element_read

struct Pair {
    var a: i32
    var b: i32
}

fun addTo(_ x: inout i32, _ v: i32) {
    x += v
}

pub fun bad() {
    var p = Pair(a: 1, b: 2)
    addTo(&p.a, p.a)
}

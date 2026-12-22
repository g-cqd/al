/// Negative fixture: swapping `a` and `b` breaks `invariant { self.a <= self.b }` (SR-15 2-field cycle check).
proven mod fixtures.verify.reject.inv_two_field_swap_breaks_order

pub struct OrderedPair {
    private var a: u64
    private var b: u64
    invariant { self.a <= self.b }

    pub init() {
        OrderedPair(a: 1, b: 5)
    }

    pub mutating fun badSwap() {
        let tmp: u64 = self.a
        self.a = self.b
        self.b = tmp
    }
}

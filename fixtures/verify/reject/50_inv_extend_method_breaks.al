/// Negative fixture: `extend S` mutating method violates `S`'s representation invariant (`self.n = 999`).
proven mod fixtures.verify.reject.inv_extend_method_breaks

pub struct S {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        S(n: 0)
    }
}

extend S {
    pub mutating fun sneakBreak() {
        self.n = 999
    }
}

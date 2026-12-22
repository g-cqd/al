/// Negative fixture: `self.n *%= 3` breaks `self.n <= 10` (starting from `5`, reaches `15`).
proven mod fixtures.verify.reject.inv_compound_mul_breaks

pub struct S {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        S(n: 5)
    }

    pub mutating fun triple() {
        self.n *%= 3
    }
}

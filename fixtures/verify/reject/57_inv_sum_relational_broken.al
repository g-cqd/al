/// Negative fixture: sum invariant `self.a + self.b <= 10` broken when `self.a +%= 1` pushes sum to `11`.
proven mod fixtures.verify.reject.inv_sum_relational_broken

pub struct Budget {
    private var a: u64
    private var b: u64
    invariant { self.a + self.b <= 10 }

    pub init() {
        Budget(a: 5, b: 5)
    }

    pub mutating fun spend() {
        self.a +%= 1
    }
}

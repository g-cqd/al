/// Negative fixture: constructor initializes `n = 11`, violating `invariant { self.n <= 10 }`.
proven mod fixtures.verify.reject.inv_broken_in_init

pub struct Bounded {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        Bounded(n: 11)
    }
}

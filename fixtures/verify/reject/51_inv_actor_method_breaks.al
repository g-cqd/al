/// Negative fixture: `actor` mutating method breaks `invariant { self.n <= 10 }`.
proven mod fixtures.verify.reject.inv_actor_method_breaks

pub actor Counter {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        Counter(n: 0)
    }

    pub mutating fun smash() {
        self.n = 99
    }
}

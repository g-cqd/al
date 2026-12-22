/// Negative fixture: LIFO `defer` order executes `self.n = 5` first and `self.n = 99` last, breaking invariant at exit.
proven mod fixtures.verify.reject.inv_broken_by_defer_lifo

pub struct DeferOrder {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        DeferOrder(n: 0)
    }

    pub mutating fun step() {
        defer { self.n = 99 }
        defer { self.n = 5 }
        self.n = 1
    }
}

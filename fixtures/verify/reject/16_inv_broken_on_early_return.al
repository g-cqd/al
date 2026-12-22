/// Negative fixture: method temporarily breaks invariant (`n = 20`) and exits early before restoring `n = 5`.
proven mod fixtures.verify.reject.inv_broken_on_early_return

pub struct EarlyLeak {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        EarlyLeak(n: 0)
    }

    pub mutating fun step(abortEarly: bool) {
        self.n = 20
        if abortEarly {
            return
        }
        self.n = 5
    }
}

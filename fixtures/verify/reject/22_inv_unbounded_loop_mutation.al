/// Negative fixture: loop over caller-controlled `k` mutates `self.n` without an upper-bound guard.
proven mod fixtures.verify.reject.inv_unbounded_loop_mutation

pub struct LoopBreak {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        LoopBreak(n: 0)
    }

    pub mutating fun bumpMany(k: u64) {
        for _ in 0..k {
            self.n +%= 1
        }
    }
}

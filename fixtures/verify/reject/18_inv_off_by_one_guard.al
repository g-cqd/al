/// Negative fixture: `if self.n <= 10 { self.n +%= 1 }` allows `10 -> 11`, breaking `self.n <= 10`.
proven mod fixtures.verify.reject.inv_off_by_one_guard

pub struct OffByOneCounter {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        OffByOneCounter(n: 0)
    }

    pub mutating fun inc() {
        if self.n <= 10 {
            self.n +%= 1
        }
    }
}

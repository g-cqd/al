/// Negative fixture: `if a >= 10 && b >= 10 { return }` lets `a = 10, b = 0` slip through and increment `a` to `11`.
proven mod fixtures.verify.reject.inv_wrong_demorgan_guard

pub struct DualCounter {
    private var a: u64
    private var b: u64
    invariant { self.a <= 10 && self.b <= 10 }

    pub init() {
        DualCounter(a: 0, b: 0)
    }

    pub mutating fun bump() {
        if self.a >= 10 && self.b >= 10 {
            return
        }
        self.a +%= 1
        self.b +%= 1
    }
}

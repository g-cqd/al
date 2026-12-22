/// Negative fixture: signed `i64` field initialized to `-1` breaks `invariant { self.n >= 0 }`.
proven mod fixtures.verify.reject.inv_signed_negative_init

pub struct NonNeg {
    private var n: i64
    invariant { self.n >= 0 }

    pub init() {
        NonNeg(n: -1)
    }
}

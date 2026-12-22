/// Negative fixture: compound bitwise OR `self.n |= 64` breaks `self.n <= 10`.
proven mod fixtures.verify.reject.inv_ternary_and_bitwise_breaks

pub struct S {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        S(n: 0)
    }

    pub mutating fun setHighBit() {
        self.n |= 64
    }
}

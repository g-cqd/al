/// Negative fixture: doubly-nested `if a { if b { self.n = 50 } }` breaks invariant along the `(true, true)` path.
proven mod fixtures.verify.reject.inv_nested_if_breaks

pub struct S {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        S(n: 0)
    }

    pub mutating fun nested(a: bool, b: bool) {
        if a {
            if b {
                self.n = 50
            }
        }
    }
}

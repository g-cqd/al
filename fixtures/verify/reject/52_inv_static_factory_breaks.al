/// Negative fixture: `static fun` factory bypasses `init()` and directly constructs `S(n: 999)`.
proven mod fixtures.verify.reject.inv_static_factory_breaks

pub struct S {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        S(n: 0)
    }

    pub static fun badFactory() -> S {
        S(n: 999)
    }
}

/// Negative fixture: passing `&self.n` to a helper `inout u64` parameter allows corrupting the invariant.
proven mod fixtures.verify.reject.inv_inout_field_alias_escape

pub struct S {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        S(n: 0)
    }

    private static fun corrupt(x: inout u64) {
        x = 999
    }

    pub mutating fun viaInout() {
        S.corrupt(&self.n)
    }
}

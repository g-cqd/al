/// Negative fixture: closure capturing and consuming an outer linear binding `t` is rejected so `f(); f()` cannot double-consume.
proven mod fixtures.verify.reject.linear_closure_capture_steal

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun closureSteals() {
    let t = Token(id: 1)
    let f = { consume t.drop() }
    f()
    f()
}

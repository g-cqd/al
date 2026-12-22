/// Negative fixture: early `return` on `if flag` exits before `consume t.drop()`, leaking `t`.
proven mod fixtures.verify.reject.linear_early_return_leak

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun earlyLeak(flag: bool) {
    let t = Token(id: 1)
    if flag {
        return
    }
    consume t.drop()
}

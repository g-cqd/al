/// Positive contrast fixture: linear value consumed on BOTH branches of `if/else` verifies cleanly.
proven mod fixtures.verify.accept.valid_linear_both_branches

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun consumeBoth(flag: bool) {
    let t = Token(id: 1)
    if flag {
        consume t.drop()
    } else {
        consume t.drop()
    }
}

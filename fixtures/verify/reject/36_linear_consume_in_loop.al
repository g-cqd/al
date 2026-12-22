/// Negative fixture: consuming an outer-scope linear value inside a loop (would double-consume on iteration 2).
proven mod fixtures.verify.reject.linear_consume_in_loop

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun consumeInLoop() {
    let t = Token(id: 1)
    for _ in 0..3 {
        consume t.drop()
    }
}

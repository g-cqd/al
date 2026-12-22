/// Negative fixture: linear value consumed twice (use-after-move).
proven mod fixtures.verify.reject.linear_double_consume

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun doubleConsume() {
    let t = Token(id: 1)
    consume t.drop()
    consume t.drop()
}

/// Negative fixture: attempting to consume a borrowed (non-`consume`) linear parameter.
proven mod fixtures.verify.reject.linear_consume_borrowed

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun stealBorrowed(_ t: Token) {
    consume t.drop()
}

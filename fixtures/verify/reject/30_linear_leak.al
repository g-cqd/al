/// Negative fixture: owned linear value goes out of scope without being consumed.
proven mod fixtures.verify.reject.linear_leak

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun leak() {
    let t = Token(id: 1)
}

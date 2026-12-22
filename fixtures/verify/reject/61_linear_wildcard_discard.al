/// Negative fixture: `let _ = Token(id: 1)` must NOT bypass linear consumption obligation.
proven mod fixtures.verify.reject.linear_wildcard_discard

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun ignoreWildcard() {
    let _ = Token(id: 1)
}

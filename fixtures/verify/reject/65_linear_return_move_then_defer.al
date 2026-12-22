/// Negative fixture: returning `t` moves ownership to the caller while `defer { consume t.drop() }` would double-consume it.
proven mod fixtures.verify.reject.linear_return_move_then_defer

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun moveAndDefer() -> Token {
    let t = Token(id: 1)
    defer { consume t.drop() }
    return t
}

/// Negative fixture: constructing a linear `Token(id: 1)` as a discarded expression statement leaks it.
proven mod fixtures.verify.reject.linear_discarded_temp_stmt

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun discardTemp() -> i32 {
    Token(id: 1)
    0
}

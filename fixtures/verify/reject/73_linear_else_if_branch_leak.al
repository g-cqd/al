/// Negative fixture: `else if` arm omits consumption of linear `t` while `if` and `else` consume it (SR-27 regression).
proven mod fixtures.verify.reject.linear_else_if_branch_leak

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun elseIfLeak(x: u64) {
    let t = Token(id: 1)
    if x == 1 {
        consume t.drop()
    } else if x == 2 {
        let _ = x
    } else {
        consume t.drop()
    }
}

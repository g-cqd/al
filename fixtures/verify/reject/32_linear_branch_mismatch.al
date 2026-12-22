/// Negative fixture: linear value consumed on one branch of `if` and left live on the other.
proven mod fixtures.verify.reject.linear_branch_mismatch

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun halfConsume(flag: bool) {
    let t = Token(id: 1)
    if flag {
        consume t.drop()
    }
}

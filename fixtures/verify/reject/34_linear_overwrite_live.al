/// Negative fixture: reassigning `t = Token(id: 2)` while `t` still owns an unconsumed linear value.
proven mod fixtures.verify.reject.linear_overwrite_live

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun overwriteLive() {
    var t = Token(id: 1)
    t = Token(id: 2)
    consume t.drop()
}

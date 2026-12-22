/// Negative fixture: `let u = t` moves linear `t`; subsequent field read `t.id` is rejected as use-after-move.
proven mod fixtures.verify.reject.linear_use_after_let_move

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun useAfterMove() -> u64 {
    let t = Token(id: 1)
    let u = t
    let leaked: u64 = t.id
    consume u.drop()
    leaked
}

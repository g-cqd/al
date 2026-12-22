/// Negative fixture: `switch` consumes linear `t` in `case 0` but only borrows `t.id` in `default`.
proven mod fixtures.verify.reject.linear_switch_missing_arm

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun switchLeak(x: u64) {
    let t = Token(id: 1)
    switch x {
        case 0 { consume t.drop() }
        default { let _ = t.id }
    }
}

/// Negative fixture: `defer on_error { consume t.drop() }` cleans up only on `throw`; normal return leaks `t` (SR-24).
proven mod fixtures.verify.reject.linear_defer_on_error_normal_leak

pub enum Err { case fail }

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun normalPathLeaks(b: bool) throws(Err) -> u64 {
    let t = Token(id: 1)
    defer on_error { consume t.drop() }
    if b {
        throw Err.fail
    }
    0
}

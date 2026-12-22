/// Negative fixture: redeclaring `let t` while the outer linear `t` is still owned would silently drop it.
proven mod fixtures.verify.reject.linear_shadow_live

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub fun shadowLive() {
    let t = Token(id: 1)
    let t = Token(id: 2)
    consume t.drop()
}

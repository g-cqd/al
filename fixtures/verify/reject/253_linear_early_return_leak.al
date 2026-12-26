/// Reject #253: Linear value leaked unconsumed on an early `return` branch!
proven mod fixtures.verify.reject.linear_early_return_leak

pub linear struct Token {
    pub let id: u32
    pub consuming fun consume() {}
}

pub fun bad(consuming _ tok: Token, _ bail: bool) -> u32 {
    if bail {
        return 0
    }
    tok.consume()
    1
}

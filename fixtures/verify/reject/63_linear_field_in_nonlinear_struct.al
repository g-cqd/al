/// Negative fixture: embedding a linear `Token` inside a non-linear struct `Wrapper` is rejected so it cannot be silently dropped.
proven mod fixtures.verify.reject.linear_field_in_nonlinear_struct

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

pub struct Wrapper {
    pub let tok: Token
}

pub fun leakViaStruct() {
    let w = Wrapper(tok: Token(id: 1))
    let _ = w.tok.id
}

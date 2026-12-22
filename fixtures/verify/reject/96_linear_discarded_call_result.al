/// Soundness gap: `make()` returns a linear `Token` and its result is discarded as an expression statement (`make(); 0`),
/// bypassing `OwnershipLinear.rejectDiscardedLinearExpr` (which catches direct `Token(id: 1)` ctor calls, not function returns!).
proven mod fixtures.verify.xfail_gaps.gap_linear_discarded_call_result

pub linear struct Token {
    pub let id: u64
    pub consuming fun drop() { let _ = self.id }
}

private fun make() -> Token {
    Token(id: 1)
}

pub fun discardCall() -> i32 {
    make()
    0
}

/// Negative Soundness Fixture 176: return-edge escape OUT of `async let` — constructing a `~Sendable`
/// struct inside `async let` and returning it back across the thread boundary MUST be rejected (R2-P0-2 / 1F1).
proven mod fixtures.verify.reject.sendable_async_let_return_escape

pub struct LocalTok: ~Sendable {
    pub let id: u64
}

pub fun badReturnEscape() -> u64 {
    async let r: LocalTok = {
        LocalTok(id: 42)
    }
    let t: LocalTok = await r
    t.id
}

/// Negative Soundness Fixture 180: capturing a `~Sendable` local inside an `async let` within a
/// `test "..."` declaration MUST be rejected by `al verify` (R2-P0-3 / 1H1).
proven mod fixtures.verify.reject.sendable_async_let_in_test

pub struct LocalProbe: ~Sendable {
    pub let x: u64
}

test "async let in test must also enforce Sendable" {
    let ns = LocalProbe(x: 5)
    async let r: u64 = {
        ns.x
    }
    expect((await r) == 5)
}

/// Negative Soundness Fixture 175: capturing unannotated locals from a function returning `Span<u8>`
/// (`let s2 = makeSpan(s)`) or an instance method returning a `~Sendable` struct (`let ns = fac.make()`)
/// across `async let` MUST be rejected by `al verify` (R2-P0-1 / 1D2, 1E).
proven mod fixtures.verify.reject.sendable_fn_span_and_method_ret

pub struct LocalCell: ~Sendable {
    pub let v: u64
}

pub struct Factory {
    pub let seed: u64

    pub fun make() -> LocalCell {
        LocalCell(v: self.seed)
    }
}

pub fun badMethodReturn(_ fac: Factory) -> u64 {
    let ns = fac.make()
    async let r: u64 = {
        ns.v
    }
    await r
}

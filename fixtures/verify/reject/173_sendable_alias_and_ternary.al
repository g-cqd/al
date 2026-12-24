/// Negative Soundness Fixture 173: unannotated aliasing (`let a = ns`) and ternary propagation
/// (`let b = cond ? ns1 : ns2`) of `~Sendable` structs captured in `async let` MUST be rejected (R2-P0-1 / 1A1, 1B).
proven mod fixtures.verify.reject.sendable_alias_and_ternary

pub struct LocalCursor: ~Sendable {
    pub let x: u64
}

pub fun badAliasAndTernary(_ cond: bool) -> u64 {
    let ns1 = LocalCursor(x: 1)
    let ns2 = LocalCursor(x: 2)
    let b = cond ? ns1 : ns2
    let a = b
    async let r: u64 = {
        a.x
    }
    await r
}

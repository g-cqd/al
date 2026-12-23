/// Negative Soundness Fixture 166: contradictory `struct Confused: ~Sendable, Sendable` MUST fail
/// closed (`~Sendable` always dominates `: Sendable`) when captured in `async let` (Audit P0-5 / 2M).
proven mod fixtures.verify.reject.sendable_contradictory_optout

pub struct Confused: ~Sendable, Sendable {
    pub let p: *u8
}

pub fun badConfused(_ c: Confused) -> u64 {
    async let r: u64 = {
        c.p as u64
    }
    await r
}

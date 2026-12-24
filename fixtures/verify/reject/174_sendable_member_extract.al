/// Negative Soundness Fixture 174: extracting a non-`Sendable` struct field (`let c = h.cursor`)
/// and capturing it across `async let` MUST be rejected by `al verify` (R2-P0-1 / 1C).
proven mod fixtures.verify.reject.sendable_member_extract

pub struct RawCursor: ~Sendable {
    pub let x: u64
}

pub struct Holder {
    pub let cursor: RawCursor
}

pub fun badMemberExtract(_ h: Holder) -> u64 {
    let c = h.cursor
    async let r: u64 = {
        c.x
    }
    await r
}

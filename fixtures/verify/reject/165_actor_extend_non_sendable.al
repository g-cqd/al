/// Negative Soundness Fixture 165: `extend GoodActor` adding a `pub fun` taking a raw `*u8`
/// MUST be rejected by `al verify` just like methods inside the `actor` body (Audit P0-4 / 2L3).
proven mod fixtures.verify.reject.actor_extend_non_sendable

pub actor GoodActor {
    private var balance: u64
}

extend GoodActor {
    pub fun leak(_ p: *u8) -> u64 {
        p as u64
    }
}

/// Negative Soundness Fixture 157: an `actor` public method accepting a non-`Sendable` struct
/// (holding a raw `*u8` pointer) violates actor isolation and MUST be rejected by `al verify`.
proven mod fixtures.verify.reject.actor_param_non_sendable

pub struct RawBufHandle {
    pub let ptr: *u8
}

pub actor Ledger {
    private var count: u64

    pub mutating fun ingest(_ h: RawBufHandle) {
        self.count +%= 1
    }
}

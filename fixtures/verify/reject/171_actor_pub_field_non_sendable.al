/// Negative Soundness Fixture 171: a `pub` stored field of a `~Sendable` struct on an `actor`
/// violates actor isolation and MUST be rejected by `al verify` (Audit P0-4 / 2L4).
proven mod fixtures.verify.reject.actor_pub_field_non_sendable

pub struct LocalCell: ~Sendable {
    pub let x: u64
}

pub actor BadActorField {
    pub var leaked: LocalCell
}

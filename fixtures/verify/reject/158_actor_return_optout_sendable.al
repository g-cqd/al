/// Negative Soundness Fixture 158: an `actor` public method returning an explicitly `~Sendable`
/// struct violates actor isolation and MUST be rejected by `al verify`.
proven mod fixtures.verify.reject.actor_return_optout_sendable

pub struct LocalPermit: ~Sendable {
    pub let id: u64
}

pub actor PermitIssuer {
    private var nextId: u64

    pub mutating fun issue() -> LocalPermit {
        self.nextId +%= 1
        LocalPermit(id: self.nextId)
    }
}

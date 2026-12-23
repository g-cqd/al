/// Negative Soundness Fixture 167: CT-6 firewall — explicit `struct SecretKey: Equatable, Hashable`
/// containing a `secret u64` field WITHOUT a manual `constant_time` implementation MUST be rejected (Audit P0-6 / 1C).
proven mod fixtures.verify.reject.secret_explicit_equatable_hashable

pub struct SecretKey: Equatable, Hashable {
    pub let key: secret u64
}

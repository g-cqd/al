/// Negative Soundness Fixture 182: CT-6 nested secret firewall — `OuterSec: Equatable` wrapping
/// `InnerSec { pub let k: secret u64 }` without a manual `constant_time` `==` MUST be rejected (R2-P0-7 / 2B1).
proven mod fixtures.verify.reject.ct6_nested_secret_explicit_equatable

pub struct InnerSec {
    pub let k: secret u64
}

pub struct OuterSec: Equatable {
    pub let tag: u64
    pub let sec: InnerSec
}

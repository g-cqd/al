/// Soundness gap challenge: `static let badKey: secret u64 = 42` in a struct is not yet rejected by `ConstCheck` (despite `ConstCheck` docstring forbidding `Secret` constants).
proven mod fixtures.verify.xfail_gaps.gap_const_secret_static_let

pub struct SecretConst {
    pub static let badKey: secret u64 = 42
}

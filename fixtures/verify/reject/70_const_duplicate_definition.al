/// Negative fixture: duplicate module-level constant name `x` rejected by `ConstCheck`.
proven mod fixtures.verify.reject.const_duplicate_definition

pub let x: u64 = 1
pub let x: u64 = 2

/// Negative fixture: mutually recursive module-level constants `a -> b -> a` rejected by `ConstCheck`.
proven mod fixtures.verify.reject.const_mutual_cycle

pub let a: u64 = b +% 1
pub let b: u64 = a +% 1

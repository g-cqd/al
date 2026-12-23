/// Phase 34 Soundness Fixture #150: `#assert(reflect.isLinear(Val))` on a non-linear value struct
/// MUST be rejected at compile/verify time.
proven mod fixtures.verify.reject.reflect_bad_is_linear

pub struct Val {
    pub let x: u64
}

#assert(reflect.isLinear(Val))

pub fun id(_ v: Val) -> u64 {
    v.x
}

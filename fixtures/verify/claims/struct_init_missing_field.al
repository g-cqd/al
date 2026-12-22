/// Claim fixture (`SR-23`): omitting a required field in a struct initializer MUST be rejected by `al check` and `al build-obj`.
proven mod fixtures.verify.claims.struct_init_missing_field

pub struct Pair {
    pub let a: u64
    pub let b: u64
}

pub fun badInit() -> Pair {
    Pair(a: 1)
}

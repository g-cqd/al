/// Negative fixture: `pub var` inside an invariant-bearing struct lets external callers bypass representation invariants.
proven mod fixtures.verify.reject.inv_public_mutable_field

pub struct ExposedField {
    pub var n: u64
    invariant { self.n <= 10 }

    pub init() {
        ExposedField(n: 0)
    }
}

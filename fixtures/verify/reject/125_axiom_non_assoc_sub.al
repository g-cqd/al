/// Negative fixture #125 (Wave-2 Adversarial Attack): non-associative subtraction falsely claiming `BadAssoc` protocol axiom (`rc=4`).
proven mod fixtures.verify.reject.axiom_non_assoc_sub

protocol BadAssoc {
    static fun combine(_ a: u64, _ b: u64) -> u64
    axiom assoc(a: u64, b: u64, c: u64) {
        Self.combine(Self.combine(a, b), c) == Self.combine(a, Self.combine(b, c))
    }
}

pub struct SubOp: BadAssoc {
    pub static fun combine(_ a: u64, _ b: u64) -> u64 {
        a -% b
    }
}

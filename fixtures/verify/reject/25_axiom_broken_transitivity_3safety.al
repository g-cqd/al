/// Negative fixture (3-safety): "within 1" relation is reflexive and symmetric, but NOT transitive (`|0-1|<=1 && |1-2|<=1`, yet `|0-2|==2`).
proven mod fixtures.verify.reject.axiom_broken_transitivity_3safety

pub protocol Preorder {
    fun le(_ other: Self) -> bool
    axiom trans(a: Self, b: Self, c: Self) where a.le(b) && b.le(c) { a.le(c) }
}

pub struct NearEq: Preorder {
    pub let v: u64

    pub fun le(_ other: NearEq) -> bool {
        (self.v >= other.v ? (self.v -% other.v) : (other.v -% self.v)) <= 1
    }
}

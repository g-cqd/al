/// Positive contrast fixture: valid reflexive, symmetric, and transitive equality + hash consistency axioms
/// pass all 512 boundary points in `ProtocolAxiomVerifier`.
proven mod fixtures.verify.accept.valid_commutative_axiom

pub protocol Eq {
    fun equals(_ other: Self) -> bool
    axiom reflexive(a: Self) { a.equals(a) }
    axiom symmetric(a: Self, b: Self) { a.equals(b) == b.equals(a) }
    axiom transitive(a: Self, b: Self, c: Self) where a.equals(b) && b.equals(c) { a.equals(c) }
}

pub protocol Hash {
    fun hash() -> u64
    axiom consistent(a: Self, b: Self) where a.equals(b) { a.hash() == b.hash() }
}

pub struct Point: Eq, Hash {
    pub let x: u64
    pub let y: u64

    pub fun equals(_ other: Point) -> bool {
        self.x == other.x && self.y == other.y
    }

    pub fun hash() -> u64 {
        (self.x *% 31) ^ self.y
    }
}

/// Negative fixture: `extend Counter: Idem` violates `a.step() == a.v`, and non-associative subtraction violates `Semigroup`.
proven mod fixtures.verify.reject.axiom_extend_broken_and_assoc

pub protocol Idem {
    fun step() -> u64
    axiom idem(a: Self) { a.step() == a.v }
}

pub struct Counter {
    pub let v: u64
}

extend Counter: Idem {
    pub fun step() -> u64 {
        self.v +% 1
    }
}

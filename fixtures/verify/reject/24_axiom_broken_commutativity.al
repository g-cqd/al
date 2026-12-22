/// Negative fixture: broken scalar commutativity (`a.combine(b) == b.combine(a)` fails for `self.v -% other.v`).
proven mod fixtures.verify.reject.axiom_broken_commutativity

pub protocol Commutative {
    fun combine(_ other: Self) -> u64
    axiom comm(a: Self, b: Self) { a.combine(b) == b.combine(a) }
}

pub struct SubBox: Commutative {
    pub let v: u64

    pub fun combine(_ other: SubBox) -> u64 {
        self.v -% other.v
    }
}

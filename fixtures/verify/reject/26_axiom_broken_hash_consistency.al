/// Negative fixture (2-safety relational): `eq` ignores `tag` while `h` mixes `tag`, breaking `a.eq(b) ==> a.h() == b.h()`.
proven mod fixtures.verify.reject.axiom_broken_hash_consistency

pub protocol HashEq {
    fun eq(_ other: Self) -> bool
    fun h() -> u64
    axiom consistent(a: Self, b: Self) where a.eq(b) { a.h() == b.h() }
}

pub struct BadHash: HashEq {
    pub let x: u64
    pub let tag: u64

    pub fun eq(_ other: BadHash) -> bool {
        self.x == other.x
    }

    pub fun h() -> u64 {
        self.x ^ self.tag
    }
}

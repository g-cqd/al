/// Negative Soundness Fixture 183: Hashable-Equatable contract invariant — declaring a manual
/// `operator fun ==` on a `: Equatable, Hashable` struct WITHOUT a matching manual `fun hash(into:)`
/// violates `a == b ==> hash(a) == hash(b)` and MUST be rejected by `al verify` (R2-P1-1 / 2C).
proven mod fixtures.verify.reject.manual_eq_derived_hash_contract

pub struct BadContract: Equatable, Hashable {
    pub let id: u64
    pub let meta: u64

    pub operator fun ==(self, _ other: BadContract) -> bool {
        self.id == other.id
    }
}

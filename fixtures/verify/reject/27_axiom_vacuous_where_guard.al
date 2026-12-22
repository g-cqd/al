/// Negative fixture (R1 non-vacuity): `where a.v > 10 && a.v < 5` is never satisfied, rejected so vacuous axioms cannot pass silently.
proven mod fixtures.verify.reject.axiom_vacuous_where_guard

pub protocol VacuousP {
    fun id() -> u64
    axiom neverHolds(a: Self) where a.v > 10 && a.v < 5 { a.id() == 0 }
}

pub struct Box: VacuousP {
    pub let v: u64

    pub fun id() -> u64 {
        self.v
    }
}

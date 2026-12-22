/// Negative fixture: `u8` field in an axiom-bearing struct inside `proven mod` fails closed until sub-64-bit axiom modelling lands.
proven mod fixtures.verify.reject.axiom_narrow_u8_proven_fail_closed

pub protocol Small {
    fun get() -> u8
    axiom small(a: Self) { a.get() < 10 }
}

pub struct NarrowBox: Small {
    pub let x: u8

    pub fun get() -> u8 {
        self.x
    }
}

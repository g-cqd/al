/// Negative fixture: enum conformance to axiom-bearing protocol in `proven mod` fails closed until enum modelling is implemented.
proven mod fixtures.verify.reject.axiom_enum_conformance_fail_closed

pub protocol Tagged {
    fun tag() -> u64
    axiom nonNeg(a: Self) { a.tag() >= 0 }
}

pub enum Kind: Tagged {
    case one

    pub fun tag() -> u64 {
        1
    }
}

/// Negative fixture: protocol axiom contains impure `try` expression, rejected by `AxiomVerifier.checkPurity`.
proven mod fixtures.verify.reject.axiom_impure_try

pub protocol ImpureP {
    fun f() -> u64
    axiom bad(a: Self) { try a.f() == 0 }
}

pub struct Box: ImpureP {
    pub let v: u64

    pub fun f() -> u64 {
        self.v
    }
}

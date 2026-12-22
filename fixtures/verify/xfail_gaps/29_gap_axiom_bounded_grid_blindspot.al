/// Soundness gap (inherent to bounded 512-point refutation): `self.v != 1337` holds on all 9 `AxiomLawVerifier.edgeValue`
/// points (`0, 1, 2, -1, i64.min/max, ...`) and passes `ProtocolAxiomVerifier` (`rc=0`), illustrating why full SMT discharge
/// is needed beyond bounded boundary testing!
proven mod fixtures.verify.xfail_gaps.gap_axiom_bounded_grid_blindspot

pub protocol MagicFree {
    fun check() -> bool
    axiom alwaysTrue(a: Self) { a.check() }
}

pub struct MagicBomb: MagicFree {
    pub let v: u64

    pub fun check() -> bool {
        self.v != 1337
    }
}

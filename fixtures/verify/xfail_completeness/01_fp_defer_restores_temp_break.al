/// Completeness challenge (false positive): `defer { self.n = 5 }` restores `self.n <= 10` at function exit after
/// temporarily setting `self.n = 99`, so the invariant DOES hold at exit — yet `InvariantVerifier` currently rejects
/// it (`rc=4`)! Tracked here as a completeness (precision) benchmark rather than a soundness bug.
proven mod fixtures.verify.xfail_completeness.fp_defer_restores_temp_break

pub struct DeferRestore {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        DeferRestore(n: 0)
    }

    pub mutating fun tempBreakRestored() {
        defer { self.n = 5 }
        self.n = 99
    }
}

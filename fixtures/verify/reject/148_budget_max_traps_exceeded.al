/// Phase 33 Soundness Fixture #148: exceeding `@budget(maxTraps: 0)` with an explicit trap call
/// (`fatalError(...)`) MUST be rejected at compile/verify time.
proven mod fixtures.verify.reject.budget_max_traps_exceeded

@budget(maxTraps: 0)
pub fun explicitTrap(_ x: u64) -> u64 {
    if x == 0 {
        fatalError("boom")
    }
    x
}

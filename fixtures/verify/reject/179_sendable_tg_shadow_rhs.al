/// Negative Soundness Fixture 179: `let ns = ns.x` inside `TaskGroup.run` captures outer `~Sendable` `ns`
/// on its RHS BEFORE shadowing `ns`, and MUST be rejected by `al verify` (R2-P0-3 / 1I).
proven mod fixtures.verify.reject.sendable_tg_shadow_rhs

pub struct LocalItem: ~Sendable {
    pub let x: u64
}

pub fun badShadowRhs() -> u64 {
    let ns = LocalItem(x: 9)
    TaskGroup.run(2) { wid in
        let ns: u64 = ns.x +% (wid as u64)
        let _u: u64 = ns
    }
    ns.x
}

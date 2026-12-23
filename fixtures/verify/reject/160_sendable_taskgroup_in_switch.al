/// Negative Soundness Fixture 160: spawning `TaskGroup.run` inside a `switch` arm capturing a
/// `~Sendable` struct MUST be rejected by `al verify` (Audit P0-2 / 2D).
proven mod fixtures.verify.reject.sendable_taskgroup_in_switch

pub struct LocalToken: ~Sendable {
    pub let id: u64
}

pub fun badTaskGroupInSwitch(_ mode: i64) -> u64 {
    let tok = LocalToken(id: 7)
    switch mode {
        case 1 {
            TaskGroup.run(2) { wid in
                let _x: u64 = tok.id +% (wid as u64)
            }
        }
        default {}
    }
    tok.id
}

/// Negative Soundness Fixture 164: `defer { TaskGroup.run(...) }` capturing a `~Sendable` struct
/// MUST be rejected by `al verify` (Audit P0-2 / 2R).
proven mod fixtures.verify.reject.sendable_taskgroup_in_defer

pub struct LocalGuard: ~Sendable {
    pub let id: u64
}

pub fun badDeferTaskGroup() -> u64 {
    let g = LocalGuard(id: 9)
    defer {
        TaskGroup.run(2) { wid in
            let _x: u64 = g.id +% (wid as u64)
        }
    }
    g.id
}

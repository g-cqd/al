/// Negative Soundness Fixture 155: capturing an explicitly `~Sendable` struct across a
/// `TaskGroup.run` OS-thread boundary MUST be rejected by `al verify` even when all its fields are scalars!
proven mod fixtures.verify.reject.sendable_optout_capture

pub struct ThreadConfinedToken: ~Sendable {
    pub let slot: u64
}

pub fun spawnWithOptOutToken() -> u64 {
    let tok = ThreadConfinedToken(slot: 7)
    TaskGroup.run(2) { wid in
        let _x: u64 = tok.slot +% (wid as u64)
    }
    tok.slot
}

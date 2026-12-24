/// Negative soundness fixture: `Releasable` linear struct move-alias double-free must be rejected.
proven mod fixtures.verify.reject.r192

pub linear struct Tracked: Releasable {
    pub let id: i64
    pub consuming fun release() {}
}

pub fun aliasAfterMove() -> i64 {
    let a = Tracked(id: 1)
    let b = a
    a.release()
    b.id
}

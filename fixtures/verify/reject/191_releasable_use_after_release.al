/// Negative soundness fixture: `Releasable` linear struct use-after-release must be rejected.
proven mod fixtures.verify.reject.r191

pub linear struct Tracked: Releasable {
    pub let id: i64
    pub consuming fun release() {}
}

pub fun useAfterRelease() -> i64 {
    let a = Tracked(id: 1)
    a.release()
    a.id
}

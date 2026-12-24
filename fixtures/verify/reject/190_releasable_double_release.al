/// Negative soundness fixture: `Releasable` linear struct double-release must be rejected.
proven mod fixtures.verify.reject.r190

pub linear struct Tracked: Releasable {
    pub let id: i64
    pub consuming fun release() {}
}

pub fun doubleRelease() {
    let a = Tracked(id: 1)
    a.release()
    a.release()
}

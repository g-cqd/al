/// Negative Soundness Fixture 156: capturing a struct containing a nested non-`Sendable` struct
/// (recursive `Sendable` propagation) across an `async let` OS-thread boundary MUST be rejected!
proven mod fixtures.verify.reject.sendable_nested_non_sendable

pub struct InnerCursor {
    pub let ptr: *u8
}

pub struct OuterFrame {
    pub let tag: u64
    pub let cursor: InnerCursor
}

pub fun spawnNestedNonSendable(_ f: OuterFrame) -> i64 {
    async let r: i64 = {
        let _x: OuterFrame = f
        1
    }
    await r
}

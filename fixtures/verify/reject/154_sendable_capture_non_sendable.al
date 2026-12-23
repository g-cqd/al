/// Negative Soundness Fixture 154: capturing a non-`Sendable` struct (holding a raw `*u8` pointer)
/// across an `async let` OS-thread boundary MUST be rejected by `al verify`.
proven mod fixtures.verify.reject.sendable_capture_non_sendable

pub struct UnsafeCursor {
    pub let ptr: *u8
}

pub fun spawnWithRawCursor(_ c: UnsafeCursor) -> i64 {
    async let r: i64 = {
        let _u: UnsafeCursor = c
        1
    }
    await r
}

/// Negative Soundness Fixture 162: capturing an unannotated local initialized from a function call
/// returning a non-`Sendable` struct (`let h = makeHandle(x)`) across `async let` MUST be rejected (Audit P0-3 / 2F).
proven mod fixtures.verify.reject.sendable_inferred_fn_return

pub struct RawHandle {
    pub let p: *u8
}

pub fun makeHandle(_ x: *u8) -> RawHandle {
    RawHandle(p: x)
}

pub fun badInferredFnReturn(_ x: *u8) -> i64 {
    let h = makeHandle(x)
    async let r: i64 = {
        let _u: RawHandle = h
        1
    }
    await r
}

/// Negative Soundness Fixture 178: nested `async let` inside `TaskGroup.run` capturing an inner
/// `~Sendable` local MUST be rejected by `al verify` (R2-P0-3 / 1G2).
proven mod fixtures.verify.reject.sendable_nested_async_in_tg

pub struct LocalItem: ~Sendable {
    pub let x: u64
}

pub fun badNestedAsyncInTg() -> u64 {
    TaskGroup.run(2) { wid in
        let ns = LocalItem(x: wid as u64)
        async let r: u64 = {
            ns.x
        }
        let _v: u64 = await r
    }
    0
}

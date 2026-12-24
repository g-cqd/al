/// Negative Soundness Fixture 177: nested `TaskGroup.run` inside `async let` capturing an outer
/// `~Sendable` local MUST be rejected by `al verify` (R2-P0-3 / 1G1).
proven mod fixtures.verify.reject.sendable_nested_tg_in_async

pub struct LocalItem: ~Sendable {
    pub let x: u64
}

pub fun badNestedTgInAsync() -> u64 {
    let ns = LocalItem(x: 7)
    async let r: u64 = {
        TaskGroup.run(2) { wid in
            let _v: u64 = ns.x +% (wid as u64)
        }
        1
    }
    await r
}

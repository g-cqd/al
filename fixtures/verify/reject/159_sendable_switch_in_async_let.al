/// Negative Soundness Fixture 159: capturing a non-`Sendable` struct inside a `switch` arm
/// within an `async let` body MUST be rejected by `al verify` (Audit P0-2 / 2B).
proven mod fixtures.verify.reject.sendable_switch_in_async_let

pub struct LocalCursor: ~Sendable {
    pub let x: u64
}

pub fun badSwitchInAsync(_ tag: i64) -> u64 {
    let ns = LocalCursor(x: 42)
    async let r: u64 = {
        switch tag {
            case 0 { ns.x }
            default { 0 }
        }
    }
    await r
}

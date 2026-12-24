/// Negative Soundness Fixture 181: mutating an outer `var` directly inside an `async let` body
/// is an unsynchronized data race and MUST be rejected by `al verify` (R2-P0-4 / 1K1).
proven mod fixtures.verify.reject.sendable_mutable_var_race_async

pub fun badMutableVarRace() -> u64 {
    var counter: u64 = 0
    async let r: u64 = {
        counter = counter +% 1
        counter
    }
    counter = counter +% 1
    (await r) +% counter
}

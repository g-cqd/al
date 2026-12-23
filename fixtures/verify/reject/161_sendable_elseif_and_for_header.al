/// Negative Soundness Fixture 161: capturing a `~Sendable` struct inside an `else if` branch
/// or inside a `for`-loop range header within `async let` MUST be rejected (Audit P0-2 / 2U & 2K).
proven mod fixtures.verify.reject.sendable_elseif_and_for_header

pub struct LocalLimit: ~Sendable {
    pub let bound: usize
}

pub fun badElseIfAndForHeader(_ a: bool, _ b: bool) -> usize {
    let lim = LocalLimit(bound: 4)
    if a {
        return 0
    } else if b {
        async let r: usize = {
            var acc: usize = 0
            for i in 0..lim.bound {
                acc +%= i
            }
            acc
        }
        return await r
    }
    1
}

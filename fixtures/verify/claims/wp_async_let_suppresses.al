/// Claim fixture (`SR-30` `--whole-program` atomic demotion): presence of `async let` MUST suppress single-thread atomic demotion
/// and preserve hardware `seq_cst` atomics.
proven mod fixtures.verify.claims.wp_async_let_suppresses

use al.std.concurrency.atomic

pub fun worker(v: u64) -> u64 {
    v +% 1
}

pub fun main() -> i32 {
    var c = Atomic<u64>(0)
    async let h: u64 = worker(41)
    let _ = c.fetchAdd(1)
    let res: u64 = await h
    (res == 42 && c.load() == 1) ? 0 : 1
}

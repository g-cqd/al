/// Claim gap fixture (`--whole-program` FFI blindspot): `extern "C"` function that could spawn OS threads outside
/// `async`/`TaskGroup`/`pthread_create` tokens currently still enables single-thread atomic demotion!
proven mod fixtures.verify.claims.wp_extern_c_thread_gap

use al.std.concurrency.atomic

extern "C" fun customSpawnWrapper() -> i32

pub fun main() -> i32 {
    var c = Atomic<u64>(0)
    let _ = c.fetchAdd(1)
    c.load() == 1 ? 0 : 1
}

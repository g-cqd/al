/// Executable Phase 33 showcase: transitive `effects io.*` capability checking,
/// compile-time `@budget(maxTraps, maxHeapAllocs)` enforcement, and `proven mod` SIMD intrinsics.
// al:region caps_and_budget
proven mod docs.snippets.capabilities_and_budget

use al.std.intrinsics.simd

pub struct NetService {
    /// Declares `effects io.net`; any caller must also declare `io.net` or fail `al check`/`al verify`.
    pub static fun sendRaw(_ n: u64) -> u64
    spec {
        effects io.net
    } {
        n +% 1
    }

    pub static fun sendChecked(_ n: u64) -> u64
    spec {
        effects io.net, io.stdio
    } {
        NetService.sendRaw(n)
    }

    /// Compile-time trap and heap-allocation budgets enforced by `al check`/`al verify`/`al build`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun zeroBudgetPure(_ a: u64, _ b: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        Simd.clmul64(a, b)
    }
}

test "Phase 33 transitive effects io.*, @budget & proven Simd.clmul64" {
    expect(NetService.sendChecked(41) == 42)
    expect(NetService.zeroBudgetPure(3, 3) == 5)
}
// al:endregion caps_and_budget

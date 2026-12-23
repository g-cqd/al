/// Phase 33 E2E Regression Suite — Real Transitive `effects io.*` Capability Enforcement,
/// Compile-Time `@budget(maxTraps, maxHeapAllocs)` Enforcement, and `proven mod` `std.intrinsics.simd`.
proven mod al.compiler.tests.sh45_phase33_caps_budget

use al.std.intrinsics.simd

pub struct NetService {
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

    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun zeroBudgetPure(_ a: u64, _ b: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        Simd.clmul64(a, b)
    }

    @budget(maxTraps: 0, maxHeapAllocs: 1)
    pub static fun oneHeapBudget(_ n: usize) -> usize {
        var tmp = Span<u32>(heap: n > 0 ? n : 1)
        let c: usize = tmp.count
        tmp.deallocate()
        c
    }
}

test "Phase 33: declared transitive effects io.net, @budget compliance & proven Simd.clmul64" {
    expect(NetService.sendChecked(41) == 42)
    expect(NetService.zeroBudgetPure(3, 3) == 5)
    expect(NetService.oneHeapBudget(8) == 8)
}

/// Wave 120 (`t1248` / `W120-D` / `PRF-P0-5`) — End-to-End Verification for `pub use`
/// Re-Export Discovery (`ImportScanner`) & Multi-Root Positional Files under `--auto`
/// (`DriverDiscover.collectAutoRoots`, `DriverDiscover.loadAutoGraph`, `DriverFS.discoverGraphRoots`).
mod compiler.tests.t_w120_auto_pub_use_multiroot

use compiler.driver.al_discover
use compiler.driver.al_fs
use compiler.graph.imports

private fun spanContains(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    for i in 0..(len -% needle.count +% 1) {
        var ok = true
        for k in 0..needle.count {
            if hay[i +% k] != needle[k] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

suite "W120-D (PRF-P0-5) — pub use Re-Export Discovery & Multi-Root --auto Loading" {
    test "1. ImportScanner extracts both `use` and `pub use` (incl. indented & multi-space) while skipping comments & nested blocks" {
        let src: Span<u8> = b"proven mod al.std.ml\n// pub use ignored.comment\nuse al.std.core.ops\npub use al.std.ml.quant_types\n  pub   use   al.std.ml.rope\npub fun f() -> u32 {\n    pub use nested.ignored\n    0\n}\n"
        var toks = Span<u64>(stack: 4)
        var scratch = Span<u8>(stack: 4)
        var out = Span<u8>(stack: 512)
        var cur = Span<u32>(stack: 1)
        let n: u32 = ImportScanner.extractImports(src, &toks, &scratch, &out, &cur)
        expect(n == 3)
        expect(spanContains(out, len: cur[0] as usize, b"std/core/ops.al\n"))
        expect(spanContains(out, len: cur[0] as usize, b"std/ml/quant_types.al\n"))
        expect(spanContains(out, len: cur[0] as usize, b"std/ml/rope.al\n"))
        expect(!spanContains(out, len: cur[0] as usize, b"ignored"))
        expect(!spanContains(out, len: cur[0] as usize, b"nested"))
    }

    test "2. DriverFS.discoverGraph follows `pub use` across std/ml/mod.al (>= 30 files) and std/intrinsics/mod.al" {
        var pathPool = Span<u8>.allocate(count: 262_144)
        var pathOffs = Span<u32>.allocate(count: 512)
        var srcPool = Span<u8>.allocate(count: 4_194_304)
        var srcMeta = Span<u32>.allocate(count: 1024)
        var order = Span<u32>.allocate(count: 512)
        defer {
            pathPool.deallocate()
            pathOffs.deallocate()
            srcPool.deallocate()
            srcMeta.deallocate()
            order.deallocate()
        }
        let mlCount: usize = DriverFS.discoverGraph("std/ml/mod.al", &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        expect(mlCount >= 30)
        let intrCount: usize = DriverFS.discoverGraph("std/intrinsics/mod.al", &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        expect(intrCount >= 6)
    }

    test "3. DriverDiscover.collectAutoRoots & loadAutoGraph honor all positional roots, skip flags & stop at -- (0 leaks)" {
        var argvBuf = Span<u64>(stack: 12)
        argvBuf[0] = "al" as u64
        argvBuf[1] = "verify" as u64
        argvBuf[2] = "--auto" as u64
        argvBuf[3] = "--target" as u64
        argvBuf[4] = "arm64" as u64
        argvBuf[5] = "std/text/ascii.al" as u64
        argvBuf[6] = "--color" as u64
        argvBuf[7] = "never" as u64
        argvBuf[8] = "std/math/stats.al" as u64
        argvBuf[9] = "std/text/ascii.al" as u64
        argvBuf[10] = "--" as u64
        argvBuf[11] = "ignored_after_dashdash.al" as u64
        var roots = Span<u64>(stack: 8)
        let nRoots: usize = DriverDiscover.collectAutoRoots(argc: 12, argvBuf.ptr, firstArg: 2, &roots)
        expect(nRoots == 3)
        expect(DriverFS.strEquals(roots[0] as Str, "std/text/ascii.al"))
        expect(DriverFS.strEquals(roots[1] as Str, "std/math/stats.al"))
        expect(DriverFS.strEquals(roots[2] as Str, "std/text/ascii.al"))

        var pathPool = Span<u8>.allocate(count: 131_072)
        var pathOffs = Span<u32>.allocate(count: 256)
        var srcPool = Span<u8>.allocate(count: 2_097_152)
        var srcMeta = Span<u32>.allocate(count: 512)
        var order = Span<u32>.allocate(count: 256)
        defer {
            pathPool.deallocate()
            pathOffs.deallocate()
            srcPool.deallocate()
            srcMeta.deallocate()
            order.deallocate()
        }
        // Duplicate root `std/text/ascii.al` is cleanly deduplicated; BOTH ascii.al and stats.al + deps are discovered
        let total: usize = DriverDiscover.loadAutoGraph(argc: 12, argvBuf.ptr, firstArg: 2, fallbackPath: "", &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        let statsOnly: usize = DriverFS.discoverGraph("std/math/stats.al", &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        expect(total == statsOnly +% 1)
    }
}

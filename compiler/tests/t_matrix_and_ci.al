/// Unit & Integration Tests — `t755` (`BSOTA-16` Phase 3: Multi-Target Matrix Expansion, Cross-Runner Probe & `al ci --emit-matrix` JSON).
mod al.compiler.tests.t_matrix_and_ci

use compiler.driver.al_fs
use compiler.driver.al_matrix
use compiler.driver.al_runner

private fun containsSub(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] { ok = false
                break }
        }
        if ok { return true }
    }
    false
}

test "expandTargetList handles groups (all, native, cross, wasm), CSV, deduplication, and invalid tokens" {
    var ids = Span<u32>(stack: 16)
    expect(DriverMatrix.expandTargetList("all", &ids) == 9)
    for i in 0..9 { expect(ids[i] == (i as u32)) }

    expect(DriverMatrix.expandTargetList("native", &ids) == 3)
    expect(ids[0] == 0 && ids[1] == 1 && ids[2] == 2)

    expect(DriverMatrix.expandTargetList("cross", &ids) == 3)
    expect(ids[0] == 3 && ids[1] == 4 && ids[2] == 5)

    expect(DriverMatrix.expandTargetList("wasm", &ids) == 3)
    expect(ids[0] == 6 && ids[1] == 7 && ids[2] == 8)

    expect(DriverMatrix.expandTargetList("arm64,x86_64", &ids) == 2)
    expect((ids[0] == 0 || ids[0] == 2) && ids[1] == 1)

    // Deduplication preserves first-seen order
    expect(DriverMatrix.expandTargetList("wasm32-node, wasm, wasm32-bun", &ids) == 3)
    expect(ids[0] == 6 && ids[1] == 7 && ids[2] == 8)

    // Invalid specs fail closed (return 0)
    expect(DriverMatrix.expandTargetList("", &ids) == 0)
    expect(DriverMatrix.expandTargetList("arm64,bogus", &ids) == 0)
    expect(DriverMatrix.isMatrixTargetSpec("all") && DriverMatrix.isMatrixTargetSpec("wasm") && DriverMatrix.isMatrixTargetSpec("arm64,x86_64"))
    expect(!DriverMatrix.isMatrixTargetSpec("x86_64") && !DriverMatrix.isMatrixTargetSpec("wasm32"))
}

test "probeRunnerForTarget recognizes current host natively and detects executable tools via access(X_OK)" {
    let hostTid: u32 = Target.os == .macOS ? 0 : (Target.arch == .arm64 ? 2 : 1)
    expect(DriverMatrix.probeRunnerForTarget(hostTid))
    expect(!DriverMatrix.probeRunnerForTarget(99))
    expect(DriverMatrix.hasExecTool("sh"))
    expect(!DriverMatrix.hasExecTool("__al_definitely_missing_binary__"))
    expect(DriverRunner.isRunnerInlineFlag("--emit-matrix"))
    expect(DriverFS.strEquals(DriverMatrix.cliTargetName(5), "riscv64-rvv"))
}

test "emitCiMatrixJson emits deterministic GitHub Actions fromJSON-compatible JSON" {
    var out = Span<u8>(stack: 4096)
    let nAll: usize = DriverMatrix.emitCiMatrixJson("all", &out)
    expect(nAll > 200 && out[0] == '{' && out[nAll -% 1] == '}')
    expect(containsSub(out, nAll, b"{\"include\":["))
    expect(containsSub(out, nAll, b"\"target\":\"arm64-macos\",\"os\":\"macos-15\",\"runner\":\"native\",\"mode\":\"native\""))
    expect(containsSub(out, nAll, b"\"target\":\"x86_64-linux\",\"os\":\"ubuntu-24.04\",\"runner\":\"native\",\"mode\":\"native\""))
    expect(containsSub(out, nAll, b"\"target\":\"riscv64-rvv-linux\",\"os\":\"ubuntu-24.04\",\"runner\":\"qemu-riscv64-rvv\",\"mode\":\"cross\""))
    expect(containsSub(out, nAll, b"\"target\":\"wasm32-node\",\"os\":\"ubuntu-24.04\",\"runner\":\"node\",\"mode\":\"wasm\""))
    expect(containsSub(out, nAll, b"\"target\":\"wasm32-bun\",\"os\":\"ubuntu-24.04\",\"runner\":\"bun\",\"mode\":\"wasm\""))

    let nWasm: usize = DriverMatrix.emitCiMatrixJson("wasm", &out)
    expect(nWasm > 100 && containsSub(out, nWasm, b"wasm32-deno") && !containsSub(out, nWasm, b"arm64-macos"))
    expect(DriverMatrix.emitCiMatrixJson("nonexistent", &out) == 0)
}

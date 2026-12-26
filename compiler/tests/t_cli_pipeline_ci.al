/// E2E Unit & Dispatch Suite — `t759` (`BSOTA-16` Phase 5: Top-Level `al pipeline` & `al ci --emit-matrix` + `hello-project` DAG).
mod al.compiler.tests.t_cli_pipeline_ci

use compiler.driver.al_dev_tools
use compiler.driver.al_fs
use compiler.driver.al_matrix
use compiler.driver.al_pipeline

private fun hasSub(_ buf: Span<u8>, len: usize, _ pat: Span<u8>) -> bool {
    if pat.count == 0 || pat.count > len { return false }
    let lim: usize = len -% pat.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..pat.count {
            if buf[i +% j] != pat[j] { ok = false
                break }
        }
        if ok { return true }
    }
    false
}

test "hello-project al.toml plans a 2-wave DAG (parallel lint+check -> exclusive verify) cleanly" {
    var toml = Span<u8>.allocate(count: 16_384)
    defer { toml.deallocate() }
    let n: usize = DriverFS.readFileInto("examples/hello-project/al.toml", &toml, at: 0)
    expect(n > 0 && n != 0xFFFF_FFFF)
    var meta = Span<u32>(stack: 512)
    var rawDeps = Span<u32>(stack: 768)
    var pipeSteps = Span<u32>(stack: 128)
    var counts = Span<u32>(stack: 8)
    let err: u32 = DriverPipeline.planPipeline(toml[0..n], "ci", &meta, &rawDeps, &pipeSteps, &counts)
    expect(err == 0 && counts[0] == 3 && counts[4] == 2)
    var out = Span<u8>.allocate(count: 8192)
    defer { out.deallocate() }
    let jLen: usize = DriverPipeline.formatPlan(toml[0..n], meta, counts, asJson: true, &out)
    expect(jLen > 60 && hasSub(out, jLen, b"\"status\":\"ok\",\"steps\":3") && hasSub(out, jLen, b"\"wave\":0,\"exclusive\":false") && hasSub(out, jLen, b"\"wave\":1,\"exclusive\":true"))
}

test "DriverDevTools.tryRunDevCmd dispatches ci --emit-matrix, pipeline --dry-run, and returns -1 for unknown commands" {
    var argvUnk = Span<u64>(stack: 3)
    argvUnk[0] = "al" as u64
    argvUnk[1] = "build" as u64
    expect(DriverDevTools.tryRunDevCmd(t0: 0, argc: 2, argvUnk.ptr, "build") == -1)

    var argvCiHelp = Span<u64>(stack: 4)
    argvCiHelp[0] = "al" as u64
    argvCiHelp[1] = "ci" as u64
    argvCiHelp[2] = "--help" as u64
    expect(DriverDevTools.tryRunDevCmd(t0: 0, argc: 3, argvCiHelp.ptr, "ci") == 0)

    var argvCiBad = Span<u64>(stack: 3)
    argvCiBad[0] = "al" as u64
    argvCiBad[1] = "ci" as u64
    expect(DriverDevTools.tryRunDevCmd(t0: 0, argc: 2, argvCiBad.ptr, "ci") == 2)

    var argvPipeMissing = Span<u64>(stack: 5)
    argvPipeMissing[0] = "al" as u64
    argvPipeMissing[1] = "pipeline" as u64
    argvPipeMissing[2] = "--manifest" as u64
    argvPipeMissing[3] = "/tmp/__al_nonexistent_manifest_759__.toml" as u64
    expect(DriverDevTools.tryRunDevCmd(t0: 0, argc: 4, argvPipeMissing.ptr, "pipeline") == 1)

    var out = Span<u8>(stack: 4096)
    let mLen: usize = DriverMatrix.emitCiMatrixJson("wasm", &out)
    expect(mLen > 80 && hasSub(out, mLen, b"wasm32-node") && hasSub(out, mLen, b"wasm32-deno") && hasSub(out, mLen, b"wasm32-bun"))
}

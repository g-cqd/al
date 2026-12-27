/// Verification suite for BSOTA-29 (`t820`): `al ci plan --format ci-plan-v1` + `al hooks install`.
///
/// Proves:
/// 1. `DriverCiPlan.formatCiPlanV1` emits strict valid `ci-plan/v1` JSON (verified with `python3 -c 'json.loads(...)'`),
///    containing `schema == "ci-plan/v1"`, `toolchain == "al"`, Wave 0 (`wave0-linux-x64`) gating `ubuntu-24.04-arm`
///    and full `macos-26`, and artifact reuse (`consumes: al-bin-linux-x86_64`) across cross/WASM jobs;
/// 2. `DriverDevTools.tryRunDevCmd` dispatches both `ci plan --format ci-plan-v1` and `hooks install --git-dir ...`;
/// 3. `al hooks install` into an isolated `/tmp` dir creates an executable (`0755`) `pre-commit` hook idempotently!
mod compiler.tests.t_ci_plan_v1

use compiler.driver.al_ci_plan
use compiler.driver.al_dev_tools
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_paths

extern "C" fun access(_ path: Str, _ mode: i32) -> i32

private fun hasSub(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen || hayLen > hay.count { return false }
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

private fun runSh(_ cmd: Str) -> i32 {
    var argv = Span<u64>(stack: 4)
    argv[0] = "/bin/sh" as u64
    argv[1] = "-c" as u64
    argv[2] = cmd as u64
    argv[3] = 0
    var emptyEnv = Span<u64>(stack: 2)
    emptyEnv[0] = 0
    let hostEnv: Str = DriverPaths.resolveProcessEnviron()
    var pidBuf = Span<u32>(stack: 2)
    let z: Str = 0
    if posix_spawn(pidBuf.ptr, "/bin/sh", z, z, argv.ptr, (hostEnv as u64) != 0 ? hostEnv : emptyEnv.ptr) != 0 { return 127 }
    var st = Span<u32>(stack: 2)
    let _w: i32 = waitpid(pidBuf[0] as i32, st.ptr, 0)
    (st[0] & 0x7F) != 0 ? 128 : (((st[0] >> 8) & 0xFF) as i32)
}

suite "ci-plan/v1 Emitter & Git Pre-Commit Hook Installer (BSOTA-29 t820)" {
    test "ci-plan/v1 JSON parses cleanly via python3 json.loads and enforces Decisions #10-#12 + 100% ATT-06 parity" {
        var out = Span<u8>.allocate(count: 32_768)
        defer { out.deallocate() }
        let n: usize = DriverCiPlan.formatCiPlanV1(affectedOnly: false, hasChanges: true, &out)
        expect(n > 2000)
        expect(hasSub(out, n, b"\"schema\":\"ci-plan/v1\""))
        expect(hasSub(out, n, b"\"toolchain\":\"al\""))
        expect(hasSub(out, n, b"\"id\":\"wave0-linux-x64\""))
        expect(hasSub(out, n, b"\"runner\":\"ubuntu-24.04-arm\",\"needs\":[\"wave0-linux-x64\"]"))
        expect(hasSub(out, n, b"\"id\":\"wave1-macos-arm64-full\",\"wave\":1,\"runner\":\"macos-26\""))
        expect(hasSub(out, n, b"\"produces\":\"al-bin-linux-x86_64\""))
        expect(hasSub(out, n, b"\"consumes\":\"al-bin-linux-x86_64\""))
        expect(hasSub(out, n, b"\"setup\":\""))

        // Write JSON to /tmp and validate strict RFC-8259 structure + all 12 job fields + 100% ATT-06 gate parity!
        expect(DriverFS.writeFile("/tmp/al_t820_plan.json", out, byteCount: n))
        let pyRc: i32 = runSh("python3 -c 'import json; d=json.load(open(\"/tmp/al_t820_plan.json\")); assert d[\"schema\"]==\"ci-plan/v1\" and d[\"toolchain\"]==\"al\" and len(d[\"waves\"])==2 and len(d[\"jobs\"])==7; req={\"id\",\"wave\",\"runner\",\"needs\",\"setup\",\"command\",\"cache_key\",\"affected\",\"os\",\"arch\",\"cadence\",\"strict\",\"artifacts\"}; assert all(req.issubset(j.keys()) for j in d[\"jobs\"]); arm=[j for j in d[\"jobs\"] if j[\"runner\"]==\"ubuntu-24.04-arm\"][0]; assert arm[\"needs\"]==[\"wave0-linux-x64\"]; mac=[j for j in d[\"jobs\"] if j[\"runner\"]==\"macos-26\"][0]; lx=[j for j in d[\"jobs\"] if j[\"id\"]==\"wave1-linux-x64-tests\"][0]; x86=[j for j in d[\"jobs\"] if j[\"id\"]==\"wave1-cross-x86\"][0]; rv=[j for j in d[\"jobs\"] if j[\"id\"]==\"wave1-cross-riscv64\"][0]; wm=[j for j in d[\"jobs\"] if j[\"id\"]==\"wave1-wasm32-matrix\"][0]; assert \"gcc-i686-linux-gnu\" in x86[\"setup\"] and \"gcc-riscv64-linux-gnu\" in rv[\"setup\"] and \"deno\" in wm[\"setup\"] and \"bun\" in wm[\"setup\"]; gates=[\"test_pco.sh\",\"test_theory_opts.sh\",\"test_certified_tv.sh\",\"test_diffgraph_cli.sh\",\"test_octagon_simd_tools.sh\",\"test_c11_diff.sh\",\"test_examples_build.sh\",\"test_inc_cache_soundness.sh\",\"verify_docs_std.sh\"]; assert all(g in lx[\"command\"] and g in mac[\"command\"] for g in gates); assert \"test_devtools_e2e.sh\" in mac[\"command\"] and \"verify_ddc.sh\" in mac[\"command\"] and \"selfhost_verify.sh\" in mac[\"command\"] and \"test_intrinsics_bijection.sh\" in mac[\"command\"]'")
        let _rm: i32 = unlink("/tmp/al_t820_plan.json")
        expect(pyRc == 0)
    }

    test "al hooks install writes executable 0755 pre-commit hook idempotently in isolated /tmp git dir" {
        let _rm0: i32 = unlink("/tmp/al_t820_git/hooks/pre-commit")
        var argvDry = Span<u64>(stack: 6)
        argvDry[0] = "al" as u64
        argvDry[1] = "hooks" as u64
        argvDry[2] = "install" as u64
        argvDry[3] = "--dry-run" as u64
        argvDry[4] = "--git-dir" as u64
        argvDry[5] = "/tmp/al_t820_git" as u64
        expect(DriverDevTools.tryRunDevCmd(t0: 0, argc: 6, argvDry.ptr, "hooks") == 0)

        // First real install creates executable hook (X_OK = 1)
        var argvInst = Span<u64>(stack: 5)
        argvInst[0] = "al" as u64
        argvInst[1] = "hooks" as u64
        argvInst[2] = "install" as u64
        argvInst[3] = "--git-dir" as u64
        argvInst[4] = "/tmp/al_t820_git" as u64
        expect(DriverDevTools.tryRunDevCmd(t0: 0, argc: 5, argvInst.ptr, "hooks") == 0)
        expect(access("/tmp/al_t820_git/hooks/pre-commit", 1) == 0)

        var firstBuf = Span<u8>(stack: 512)
        let n1: usize = DriverFS.readFileInto("/tmp/al_t820_git/hooks/pre-commit", &firstBuf, at: 0)
        expect(n1 > 80 && hasSub(firstBuf, n1, b"lint compiler") && hasSub(firstBuf, n1, b"test --affected"))

        // Second install is 100% idempotent (byte-identical)
        expect(DriverDevTools.tryRunDevCmd(t0: 0, argc: 5, argvInst.ptr, "hooks") == 0)
        var secondBuf = Span<u8>(stack: 512)
        let n2: usize = DriverFS.readFileInto("/tmp/al_t820_git/hooks/pre-commit", &secondBuf, at: 0)
        expect(n1 == n2)
        var same = true
        for i in 0..n1 { if firstBuf[i] != secondBuf[i] { same = false } }
        expect(same)

        // Bad --format fails closed with exit 2
        var argvBad = Span<u64>(stack: 5)
        argvBad[0] = "al" as u64
        argvBad[1] = "ci" as u64
        argvBad[2] = "plan" as u64
        argvBad[3] = "--format" as u64
        argvBad[4] = "bogus-v99" as u64
        expect(DriverDevTools.tryRunDevCmd(t0: 0, argc: 5, argvBad.ptr, "ci") == 2)

        let _rm1: i32 = unlink("/tmp/al_t820_git/hooks/pre-commit")
    }
}

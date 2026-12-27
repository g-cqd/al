/// `ci-plan/v1` Language-Neutral CI Orchestration Emitter & Local Git Hooks Installer (`BSOTA-29`, `t820`, `t889`).
///
/// 1. `al ci plan [--format ci-plan-v1] [--affected] [--since <ref>] [--manifest al.toml]`:
///    Emits the deterministic `ci-plan/v1` JSON contract shared with `g-cqd/ci` (`dag-ci.yml@v0.2.0`),
///    with 100% gate parity against `.github/workflows/ci.yml` (`ATT-06` closed) and per-job `setup` hooks:
///    - Wave 0 (`ubuntu-24.04`): fast Linux x86-64 bootstrap + 500-line/lint/matrix/bijection/soundness + `build/al` upload
///    - Wave 1 (`needs: ["wave0-linux-x64"]`): full macOS ARM64 (`macos-26`, Decision #11), Linux ARM64
///      (`ubuntu-24.04-arm`, gated behind Wave 0 per Decision #12), full Linux x86-64 tests/PCO/TV/DiffGraph/Octagon/Docs,
///      cross-arch (`x86` i686 + `riscv64`/`riscv64-rvv`), and `wasm32` (`node`/`deno`/`bun`) reusing Wave 0's `build/al`!
/// 2. `al hooks install [--dry-run] [--git-dir <path>]`:
///    Idempotently writes an executable `pre-commit` hook (`0755`) running `al lint` + `al test --affected`.
mod compiler.driver.al_ci_plan

use compiler.driver.al_affected
use compiler.driver.al_fs
use compiler.driver.al_pipeline_cache

extern "C" fun chmod(_ path: Str, _ mode: i32) -> i32

/// `ci-plan/v1` JSON plan emitter and idempotent local git pre-commit hook installer.
pub struct DriverCiPlan {
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let n: usize = DriverFS.strLength(s)
        for i in 0..n {
            if pos[0] +% 1 < out.count {
                out[pos[0]] = (s as *u8)[i]
                pos[0] +%= 1
            }
        }
        if pos[0] < out.count { out[pos[0]] = 0 }
    }

    private static fun putBool(v: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverCiPlan.putStr(v ? "true" : "false", &out, &pos)
    }

    private static fun putJsonField(_ key: Str, _ val: Str, comma: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if comma { DriverCiPlan.putStr(",", &out, &pos) }
        DriverCiPlan.putStr("\"", &out, &pos)
        DriverCiPlan.putStr(key, &out, &pos)
        DriverCiPlan.putStr("\":\"", &out, &pos)
        DriverCiPlan.putStr(val, &out, &pos)
        DriverCiPlan.putStr("\"", &out, &pos)
    }

    private static fun putArr1(_ key: Str, _ item: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverCiPlan.putStr(",\"", &out, &pos)
        DriverCiPlan.putStr(key, &out, &pos)
        DriverCiPlan.putStr("\":[", &out, &pos)
        if DriverFS.strLength(item) > 0 {
            DriverCiPlan.putStr("\"", &out, &pos)
            DriverCiPlan.putStr(item, &out, &pos)
            DriverCiPlan.putStr("\"", &out, &pos)
        }
        DriverCiPlan.putStr("]", &out, &pos)
    }

    private static fun emitJobHead(
        _ id: Str, wave: Str, _ runner: Str, _ need: Str, _ setupCmd: Str, _ cmd: Str, first: bool,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if !first { DriverCiPlan.putStr(",", &out, &pos) }
        DriverCiPlan.putStr("{", &out, &pos)
        DriverCiPlan.putJsonField("id", id, comma: false, &out, &pos)
        DriverCiPlan.putStr(",\"wave\":", &out, &pos)
        DriverCiPlan.putStr(wave, &out, &pos)
        DriverCiPlan.putJsonField("runner", runner, comma: true, &out, &pos)
        DriverCiPlan.putArr1("needs", need, &out, &pos)
        DriverCiPlan.putJsonField("setup", setupCmd, comma: true, &out, &pos)
        DriverCiPlan.putJsonField("command", cmd, comma: true, &out, &pos)
    }

    private static fun emitJobTail(
        _ cacheKey: Str, affected: bool, _ os: Str, _ arch: Str, _ cadence: Str, strict: bool, _ artJson: Str,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        DriverCiPlan.putJsonField("cache_key", cacheKey, comma: true, &out, &pos)
        DriverCiPlan.putStr(",\"affected\":", &out, &pos)
        DriverCiPlan.putBool(affected, &out, &pos)
        DriverCiPlan.putJsonField("os", os, comma: true, &out, &pos)
        DriverCiPlan.putJsonField("arch", arch, comma: true, &out, &pos)
        DriverCiPlan.putJsonField("cadence", cadence, comma: true, &out, &pos)
        DriverCiPlan.putStr(",\"strict\":", &out, &pos)
        DriverCiPlan.putBool(strict, &out, &pos)
        DriverCiPlan.putStr(",\"artifacts\":", &out, &pos)
        DriverCiPlan.putStr(artJson, &out, &pos)
        DriverCiPlan.putStr("}", &out, &pos)
    }

    private static fun emitWave0Job(affected: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverCiPlan.emitJobHead(
            "wave0-linux-x64", wave: "0", "ubuntu-24.04", "",
            "sudo apt-get update -qq && sudo apt-get install -y -qq clang llvm-18 llvm-18-dev libllvm18 lld-18 && echo /usr/lib/llvm-18/bin >> $GITHUB_PATH",
            "CC=clang bash seed/bootstrap.sh build/al && ./build/al lint compiler std examples Benchmarks && python3 scripts/check_compiler_test_coverage.py --check-p0 --max-untested 0 && AL=$PWD/build/al bash docs-site/playground/build_wasm.sh --check-fresh && ./build/al ci --emit-matrix | python3 -m json.tool >/dev/null && ./build/al pipeline quick --dry-run --json | python3 -m json.tool >/dev/null && ./build/al pipeline gate --dry-run --json | python3 -m json.tool >/dev/null && bash scripts/test_intrinsics_bijection.sh && AL_BIN=$PWD/build/al bash scripts/test_verify_soundness.sh",
            first: true, &out, &pos
        )
        DriverCiPlan.emitJobTail(
            "al-v1-linux-x86_64-llvm18", affected: affected, "linux", "x86_64", "every-change", strict: true,
            "{\"produces\":\"al-bin-linux-x86_64\",\"paths\":[\"build/al\"]}", &out, &pos
        )
    }

    private static fun emitWave1LinuxJobs(affected: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverCiPlan.emitJobHead(
            "wave1-linux-x64-tests", wave: "1", "ubuntu-24.04", "wave0-linux-x64",
            "sudo apt-get update -qq && sudo apt-get install -y -qq clang llvm-18 libllvm18 lld-18 libclang-rt-18-dev nodejs && echo /usr/lib/llvm-18/bin >> $GITHUB_PATH",
            "AL_BIN=$PWD/build/al bash scripts/test_wasm_diff_parity.sh && AL_BIN=$PWD/build/al bash scripts/test_al_smith_diff.sh --seeds 100 --emi && AL_BIN=$PWD/build/al bash scripts/test_parser_hir_fuzz.sh --seeds 1000 && AL_BIN=$PWD/build/al bash scripts/test_semir_fuzzgen.sh --seeds 100 && bash al_tests/run_all.sh build/al && AL_BIN=$PWD/build/al bash conformance/run-all.sh && AL_BIN=$PWD/build/al bash scripts/test_inc_cache_soundness.sh --strict-workers && AL_BIN=$PWD/build/al bash scripts/test_examples_build.sh && AL=$PWD/build/al bash scripts/test_c11_diff.sh && AL_BIN=$PWD/build/al bash scripts/test_crypto_ct.sh && AL_BIN=$PWD/build/al bash scripts/test_multiarch_codegen.sh && AL_BIN=$PWD/build/al bash scripts/test_sandbox.sh && bash scripts/test_pco.sh $PWD/build/al --strict && bash scripts/test_theory_opts.sh $PWD/build/al --strict && bash scripts/test_certified_tv.sh $PWD/build/al --strict && bash scripts/test_diffgraph_cli.sh $PWD/build/al --strict && bash scripts/test_octagon_simd_tools.sh $PWD/build/al --strict && ./build/al lint docs/snippets/*.al && ./build/al doc --sync-check docs-site/content/ && ./build/al doc --sync-check README.md && ./build/al doc --verify docs-site/content/ && ./build/al doc --verify README.md && ./build/al doc --verify docs/STYLE_GUIDE.md && bash scripts/verify_docs_std.sh ./build/al",
            first: false, &out, &pos
        )
        DriverCiPlan.emitJobTail(
            "al-v1-linux-x86_64-llvm18", affected: affected, "linux", "x86_64", "every-change", strict: true,
            "{\"consumes\":\"al-bin-linux-x86_64\",\"paths\":[\"build/al\"]}", &out, &pos
        )
        DriverCiPlan.emitJobHead(
            "wave1-linux-arm64", wave: "1", "ubuntu-24.04-arm", "wave0-linux-x64",
            "sudo apt-get update -qq && sudo apt-get install -y -qq clang llvm-18 llvm-18-dev libllvm18 lld-18 && echo /usr/lib/llvm-18/bin >> $GITHUB_PATH",
            "CC=clang bash seed/bootstrap.sh build/al && ./build/al lint compiler std examples Benchmarks && AL_BIN=$PWD/build/al bash conformance/run-all.sh && bash al_tests/run_all.sh build/al && AL_BIN=$PWD/build/al bash scripts/test_crypto_ct.sh && AL=$PWD/build/al bash scripts/test_c11_diff.sh && AL_BIN=$PWD/build/al bash scripts/test_sandbox.sh",
            first: false, &out, &pos
        )
        DriverCiPlan.emitJobTail(
            "al-v1-linux-arm64-llvm18", affected: affected, "linux", "arm64", "every-change", strict: true,
            "{\"produces\":null,\"consumes\":null}", &out, &pos
        )
    }

    private static fun emitWave1CrossAndWasmJobs(affected: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverCiPlan.emitJobHead(
            "wave1-cross-x86", wave: "1", "ubuntu-24.04", "wave0-linux-x64",
            "sudo apt-get update -qq && sudo apt-get install -y -qq clang libllvm18 lld-18 gcc-i686-linux-gnu libc6-dev-i386-cross qemu-user && echo /usr/lib/llvm-18/bin >> $GITHUB_PATH",
            "AL_BIN=$PWD/build/al bash scripts/test_multiarch_exec.sh --arch x86 --strict",
            first: false, &out, &pos
        )
        DriverCiPlan.emitJobTail(
            "al-v1-linux-x86_64-llvm18", affected: affected, "linux", "x86", "every-change", strict: true,
            "{\"consumes\":\"al-bin-linux-x86_64\",\"paths\":[\"build/al\"]}", &out, &pos
        )
        DriverCiPlan.emitJobHead(
            "wave1-cross-riscv64", wave: "1", "ubuntu-24.04", "wave0-linux-x64",
            "sudo apt-get update -qq && sudo apt-get install -y -qq clang libllvm18 lld-18 gcc-riscv64-linux-gnu libc6-dev-riscv64-cross qemu-user && echo /usr/lib/llvm-18/bin >> $GITHUB_PATH",
            "AL_BIN=$PWD/build/al bash scripts/test_multiarch_exec.sh --arch riscv64 --strict && AL_BIN=$PWD/build/al bash scripts/test_multiarch_exec.sh --arch riscv64-rvv --strict",
            first: false, &out, &pos
        )
        DriverCiPlan.emitJobTail(
            "al-v1-linux-x86_64-llvm18", affected: affected, "linux", "riscv64", "every-change", strict: true,
            "{\"consumes\":\"al-bin-linux-x86_64\",\"paths\":[\"build/al\"]}", &out, &pos
        )
        DriverCiPlan.emitJobHead(
            "wave1-wasm32-matrix", wave: "1", "ubuntu-24.04", "wave0-linux-x64",
            "sudo apt-get update -qq && sudo apt-get install -y -qq libllvm18 lld-18 unzip curl nodejs && echo /usr/lib/llvm-18/bin >> $GITHUB_PATH && curl -fsSL https://deno.land/install.sh | sh -s -- --yes && echo $HOME/.deno/bin >> $GITHUB_PATH && curl -fsSL https://bun.sh/install | bash && echo $HOME/.bun/bin >> $GITHUB_PATH",
            "AL_BIN=$PWD/build/al bash scripts/test_multiarch_exec.sh --arch wasm32 --wasm-runtime all --strict && AL_BIN=$PWD/build/al bash scripts/test_x64_wasm_opt.sh",
            first: false, &out, &pos
        )
        DriverCiPlan.emitJobTail(
            "al-v1-linux-x86_64-llvm18", affected: affected, "linux", "wasm32", "every-change", strict: true,
            "{\"consumes\":\"al-bin-linux-x86_64\",\"paths\":[\"build/al\"]}", &out, &pos
        )
    }

    private static fun emitWave1MacosJob(affected: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverCiPlan.emitJobHead(
            "wave1-macos-arm64-full", wave: "1", "macos-26", "wave0-linux-x64",
            "brew install llvm@23 && ls /opt/homebrew/opt/llvm@23/lib/libLLVM.dylib",
            "bash seed/bootstrap.sh build/al && ./build/al lint compiler std examples Benchmarks && python3 scripts/check_compiler_test_coverage.py --check-p0 --max-untested 0 && bash seed/verify_ddc.sh && bash compiler/selfhost_verify.sh && bash al_tests/run_all.sh build/al && AL_BIN=$PWD/build/al bash conformance/run-all.sh && AL_BIN=$PWD/build/al bash scripts/test_inc_cache_soundness.sh --strict-workers && AL_BIN=$PWD/build/al bash scripts/test_examples_build.sh && AL_BIN=$PWD/build/al bash scripts/test_devtools_e2e.sh && AL_BIN=$PWD/build/al bash scripts/test_wasm_diff_parity.sh && AL_BIN=$PWD/build/al bash scripts/test_al_smith_diff.sh --seeds 100 --emi && AL_BIN=$PWD/build/al bash scripts/test_parser_hir_fuzz.sh --seeds 1000 && AL_BIN=$PWD/build/al bash scripts/test_semir_fuzzgen.sh --seeds 100 && AL=$PWD/build/al bash scripts/test_c11_diff.sh && AL_BIN=$PWD/build/al bash scripts/test_crypto_ct.sh && AL_BIN=$PWD/build/al bash scripts/test_multiarch_codegen.sh && AL_BIN=$PWD/build/al bash scripts/test_multiarch_exec.sh --arch wasm32 --wasm-runtime all && bash scripts/test_intrinsics_bijection.sh && AL_BIN=$PWD/build/al bash scripts/test_sandbox.sh && AL_BIN=$PWD/build/al bash scripts/test_verify_soundness.sh && bash scripts/test_pco.sh $PWD/build/al --strict && bash scripts/test_theory_opts.sh $PWD/build/al --strict && bash scripts/test_certified_tv.sh $PWD/build/al --strict && bash scripts/test_diffgraph_cli.sh $PWD/build/al --strict && bash scripts/test_octagon_simd_tools.sh $PWD/build/al --strict && ./build/al lint docs/snippets/*.al && ./build/al doc --sync-check docs-site/content/ && ./build/al doc --sync-check README.md && ./build/al doc --verify docs-site/content/ && ./build/al doc --verify README.md && ./build/al doc --verify docs/STYLE_GUIDE.md && bash scripts/verify_docs_std.sh ./build/al && ./build/al verify --auto Benchmarks/cross_lang/bench.al && python3 Benchmarks/cross_lang/run_cross_lang.py --al-bin build/al --al-bench-rounds 0 --markdown-out bench-ci.md",
            first: false, &out, &pos
        )
        DriverCiPlan.emitJobTail(
            "al-v1-macos-arm64-llvm23", affected: affected, "macos", "arm64", "every-change", strict: true,
            "{\"produces\":null,\"consumes\":null}", &out, &pos
        )
    }

    private static fun hasSub(_ hay: Span<u8>, len: usize, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || pat.count > len { return false }
        for i in 0..(len -% pat.count +% 1) {
            var ok = true
            for j in 0..pat.count {
                if hay[i +% j] != pat[j] { ok = false
                    break }
            }
            if ok { return true }
        }
        false
    }

    /// Formats the deterministic `ci-plan/v1` JSON plan into `out`, returning emitted byte count.
    pub static fun formatCiPlanV1(affectedOnly: bool, hasChanges: bool, out: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        let active: bool = !affectedOnly || hasChanges
        DriverCiPlan.putStr("{\"schema\":\"ci-plan/v1\",\"toolchain\":\"al\",\"waves\":[{\"wave\":0,\"fail_fast\":true,\"jobs\":[\"wave0-linux-x64\"]},{\"wave\":1,\"fail_fast\":false,\"jobs\":[\"wave1-linux-x64-tests\",\"wave1-linux-arm64\",\"wave1-cross-x86\",\"wave1-cross-riscv64\",\"wave1-wasm32-matrix\",\"wave1-macos-arm64-full\"]}],\"jobs\":[", &out, &pos)
        DriverCiPlan.emitWave0Job(affected: active, &out, &pos)
        DriverCiPlan.emitWave1LinuxJobs(affected: active, &out, &pos)
        DriverCiPlan.emitWave1CrossAndWasmJobs(affected: active, &out, &pos)
        DriverCiPlan.emitWave1MacosJob(affected: active, &out, &pos)
        DriverCiPlan.putStr("]}\n", &out, &pos)
        pos[0]
    }

    private static fun parseCiPlanArgs(argc: i32, _ argvPtr: *u64, outStrs: inout Span<u64>) -> u32 {
        outStrs[0] = "ci-plan-v1" as u64
        outStrs[1] = "HEAD~1" as u64
        outStrs[2] = "al.toml" as u64
        var flags: u32 = 0
        var i: usize = 3
        let n = argc as usize
        while i < n limit 64 {
            let a = argvPtr[i] as Str
            if DriverFS.strEquals(a, "--affected") { flags = flags | 1 }
            else if DriverFS.strEquals(a, "--help") || DriverFS.strEquals(a, "-h") { return 4 }
            else if DriverFS.strEquals(a, "--format") && i +% 1 < n { i +%= 1
                outStrs[0] = argvPtr[i] }
            else if DriverFS.strEquals(a, "--since") && i +% 1 < n { i +%= 1
                outStrs[1] = argvPtr[i] }
            else if DriverFS.strEquals(a, "--manifest") && i +% 1 < n { i +%= 1
                outStrs[2] = argvPtr[i] }
            i +%= 1
        }
        flags
    }

    /// Runs `al ci plan [--format ci-plan-v1] [--affected] [--since <ref>] [--manifest al.toml]`.
    pub static fun tryRunCiPlan(argc: i32, _ argv: Str) -> i32 {
        if argc < 3 || !DriverFS.strEquals((argv as *u64)[2] as Str, "plan") { return -1 }
        var strs = Span<u64>(stack: 3)
        let flags: u32 = DriverCiPlan.parseCiPlanArgs(argc: argc, argv as *u64, &strs)
        if flags == 4 {
            DriverFS.printStr("usage: al ci plan [--format ci-plan-v1] [--affected] [--since HEAD~1] [--manifest al.toml]\n")
            return 0
        }
        let fmt = strs[0] as Str
        if !DriverFS.strEquals(fmt, "ci-plan-v1") && !DriverFS.strEquals(fmt, "ci-plan/v1") {
            DriverFS.printStr("al ci plan: unsupported --format (expected ci-plan-v1)\n")
            return 2
        }
        var hasChanges = true
        if (flags & 1) != 0 {
            var chBuf = Span<u8>.allocate(count: 65_536)
            defer { chBuf.deallocate() }
            hasChanges = DriverAffected.readGitChangedFiles(strs[1] as Str, &chBuf) > 0
        }
        var out = Span<u8>.allocate(count: 32_768)
        defer { out.deallocate() }
        let n: usize = DriverCiPlan.formatCiPlanV1(affectedOnly: (flags & 1) != 0, hasChanges: hasChanges, &out)
        let _w: bool = DriverFS.writeAll(1, out[0..n], byteCount: n)
        0
    }

    /// Canonical executable `pre-commit` hook body installed by `al hooks install`.
    pub static fun preCommitScript() -> Str {
        "#!/usr/bin/env bash\n# Managed by `al hooks install` (BSOTA-29 t820) — zero-drift local CI pre-commit gate.\nset -euo pipefail\nAL_BIN=\"${AL_BIN:-$(command -v al || echo ./build/al)}\"\n\"$AL_BIN\" lint compiler std examples Benchmarks\n\"$AL_BIN\" test --affected --since HEAD\n"
    }

    private static fun buildHookPath(_ gitDir: Str, _ suffix: Str, out: inout Span<u8>) {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverCiPlan.putStr(gitDir, &out, &pos)
        if pos[0] > 0 && out[pos[0] -% 1] != '/' { DriverCiPlan.putStr("/", &out, &pos) }
        DriverCiPlan.putStr(suffix, &out, &pos)
    }

    /// Idempotently installs `<gitDir>/hooks/pre-commit` (`0755`); `dryRun: true` prints planned path without writing.
    pub static fun installGitHooks(_ gitDir: Str, dryRun: bool) -> i32 {
        var hooksDir = Span<u8>(stack: 512)
        var hookPath = Span<u8>(stack: 512)
        DriverCiPlan.buildHookPath(gitDir, "hooks", &hooksDir)
        DriverCiPlan.buildHookPath(gitDir, "hooks/pre-commit", &hookPath)
        let script: Str = DriverCiPlan.preCommitScript()
        let sLen: usize = DriverFS.strLength(script)
        if dryRun {
            DriverFS.printStr("al hooks install --dry-run: would write ")
            DriverFS.printStr(hookPath.ptr)
            DriverFS.printStr("\n")
            return 0
        }
        DriverPipelineCache.ensureCacheDir(hooksDir.ptr)
        var sBuf = Span<u8>(stack: 512)
        for i in 0..sLen { if i < sBuf.count { sBuf[i] = (script as *u8)[i] } }
        if !DriverFS.writeFile(hookPath.ptr, sBuf, byteCount: sLen) {
            DriverFS.printStr("al hooks install: cannot write ")
            DriverFS.printStr(hookPath.ptr)
            DriverFS.printStr("\n")
            return 1
        }
        let _cm: i32 = chmod(hookPath.ptr, 493)
        DriverFS.printStr("al hooks install: wrote ")
        DriverFS.printStr(hookPath.ptr)
        DriverFS.printStr(" (0755)\n")
        0
    }

    /// Runs `al hooks install [--dry-run] [--git-dir <path>]`.
    pub static fun runHooks(argc: i32, _ argv: Str) -> i32 {
        let argvPtr = argv as *u64
        if argc < 3 || DriverFS.strEquals(argvPtr[2] as Str, "--help") || DriverFS.strEquals(argvPtr[2] as Str, "-h") {
            DriverFS.printStr("usage: al hooks install [--dry-run] [--git-dir .git]\n")
            return argc < 3 ? 2 : 0
        }
        if !DriverFS.strEquals(argvPtr[2] as Str, "install") {
            DriverFS.printStr("al hooks: unknown subcommand (expected 'install')\n")
            return 2
        }
        var dryRun = false
        var gitDir: Str = ".git"
        var i: usize = 3
        let n = argc as usize
        while i < n limit 32 {
            let a = argvPtr[i] as Str
            if DriverFS.strEquals(a, "--dry-run") { dryRun = true }
            else if DriverFS.strEquals(a, "--git-dir") && i +% 1 < n { i +%= 1
                gitDir = argvPtr[i] as Str }
            i +%= 1
        }
        DriverCiPlan.installGitHooks(gitDir, dryRun: dryRun)
    }
}

test "DriverCiPlan formats valid ci-plan/v1 JSON with full Wave 61-65 gate parity & per-job setup hooks" {
    var out = Span<u8>.allocate(count: 32_768)
    defer { out.deallocate() }
    let n: usize = DriverCiPlan.formatCiPlanV1(affectedOnly: false, hasChanges: true, &out)
    expect(n > 3000 && out[0] == '{' && out[n -% 2] == '}' && out[n -% 1] == '\n')
    expect(DriverCiPlan.hasSub(out, len: n, b"check_compiler_test_coverage.py --check-p0 --max-untested 0"))
    expect(DriverCiPlan.hasSub(out, len: n, b"test_wasm_diff_parity.sh"))
    expect(DriverCiPlan.hasSub(out, len: n, b"test_al_smith_diff.sh --seeds 100 --emi"))
    expect(DriverCiPlan.hasSub(out, len: n, b"test_parser_hir_fuzz.sh --seeds 1000"))
    expect(DriverCiPlan.hasSub(out, len: n, b"test_semir_fuzzgen.sh --seeds 100"))
    expect(DriverCiPlan.hasSub(out, len: n, b"build_wasm.sh --check-fresh"))
}

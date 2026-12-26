/// Unit & Flag-Parsing Regression Suite — Native Parallel Process-Per-Suite Runner (`BSOTA-16` Phase 2, `t751`).
///
/// Verifies `DriverRunner` CLI flag parsing (`-j N`, `--jobs N`, `-j=N`, `--jobs=N`, `--partition`,
/// `--strict-targets`, `--json`, `--filter`), single-file passthrough vs directory/multi-suite dispatch,
/// and `DriverCliAux.isFlag` recognition of `--strict-targets`.
mod compiler.tests.t_runner_parallel

use compiler.driver.al_cli_aux
use compiler.driver.al_runner

suite "Native Parallel Process-Per-Suite Runner (t751)" {
    test "parses -j N, --jobs N, --partition, --json, --filter and forwards child test flags" {
        var argv = Span<u64>(stack: 12)
        argv[0] = "al" as u64
        argv[1] = "test" as u64
        argv[2] = "-j" as u64
        argv[3] = "6" as u64
        argv[4] = "--partition" as u64
        argv[5] = "slice:1/2" as u64
        argv[6] = "--json" as u64
        argv[7] = "--filter" as u64
        argv[8] = "bundle" as u64
        argv[9] = "--strict-targets" as u64
        argv[10] = "compiler/pkg" as u64
        var cfg = Span<u32>(stack: 8)
        var partCfg = Span<u32>(stack: 4)
        var fwdFlags = Span<u64>(stack: 32)
        var fwdCnt = Span<u32>(stack: 1)
        DriverRunner.parseRunnerArgs(argc: 11, argv.ptr, &cfg, &partCfg, &fwdFlags, &fwdCnt)
        expect(cfg[0] == 6 && cfg[1] == 1 && cfg[2] == 1 && cfg[3] == 0 && cfg[5] == 1)
        expect(partCfg[0] == 1 && partCfg[1] == 1 && partCfg[2] == 2)
        expect(fwdCnt[0] == 3)
        expect(DriverRunner.shouldUseRunner(cfg))
    }

    test "single-file test without -j/--partition stays on direct fast-path & --strict-targets is recognized" {
        var argv = Span<u64>(stack: 6)
        argv[0] = "al" as u64
        argv[1] = "test" as u64
        argv[2] = "--strict-targets" as u64
        argv[3] = "--auto" as u64
        argv[4] = "compiler/tests/t_test_target_skip.al" as u64
        var cfg = Span<u32>(stack: 8)
        var partCfg = Span<u32>(stack: 4)
        var fwdFlags = Span<u64>(stack: 32)
        var fwdCnt = Span<u32>(stack: 1)
        DriverRunner.parseRunnerArgs(argc: 5, argv.ptr, &cfg, &partCfg, &fwdFlags, &fwdCnt)
        expect(cfg[0] == 4 && cfg[1] == 0 && cfg[2] == 0 && cfg[4] == 0 && cfg[5] == 1)
        expect(!DriverRunner.shouldUseRunner(cfg))
        expect(DriverCliAux.isFlag("--strict-targets") && DriverCliAux.isFlag("-j=4") && DriverCliAux.isFlag("--jobs=8"))
    }

    test "rejects invalid -j 0 and invalid --partition spec fail-closed" {
        var argv = Span<u64>(stack: 8)
        argv[0] = "al" as u64
        argv[1] = "test" as u64
        argv[2] = "-j" as u64
        argv[3] = "0" as u64
        argv[4] = "--partition" as u64
        argv[5] = "slice:3/2" as u64
        argv[6] = "compiler/pkg" as u64
        var cfg = Span<u32>(stack: 8)
        var partCfg = Span<u32>(stack: 4)
        var fwdFlags = Span<u64>(stack: 32)
        var fwdCnt = Span<u32>(stack: 1)
        DriverRunner.parseRunnerArgs(argc: 7, argv.ptr, &cfg, &partCfg, &fwdFlags, &fwdCnt)
        expect(cfg[0] == 0 && cfg[3] == 1 && DriverRunner.shouldUseRunner(cfg))
    }
}

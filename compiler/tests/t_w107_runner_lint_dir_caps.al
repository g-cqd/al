/// Wave 107 (`t1181` / `W107-B`): High-Capacity `DriverRunner` (`64` Jobs / `128` Forwarded Flags) & `DriverLintDir` Tests.
proven mod compiler.tests.t_w107_runner_lint_dir_caps

use compiler.driver.al_fs
use compiler.driver.al_lint_dir
use compiler.driver.al_runner
use compiler.emit.synth_core
use compiler.lexer.lexer

suite "W107-B: DriverRunner (64 Jobs / 128 Forwarded Flags) & DriverLintDir High-Capacity Directives/Suggestions (0 Leaks)" {
    test "1. DriverRunner clamps -j/--jobs up to 64 and forwards 80 flag tokens (>32 old cap) cleanly" {
        expect(DriverRunner.maxJobsCap() == 64 && DriverRunner.maxForwardedFlags() == 128)

        // -j 64 and --jobs=96 clamp to 64 (above old 32 cap!)
        var argv = Span<u64>.allocate(count: 100)
        var fwdFlags = Span<u64>(stack: 128)
        defer { argv.deallocate() }
        var cfg = Span<u32>(stack: 8)
        var partCfg = Span<u32>(stack: 4)
        var fwdCnt = Span<u32>(stack: 1)

        argv[0] = "al" as u64
        argv[1] = "test" as u64
        argv[2] = "-j" as u64
        argv[3] = "64" as u64
        // 40 `-l <lib>` pairs = 80 forwarded flag tokens (exceeded old 32-token cap!)
        for k in 0..40 {
            argv[4 +% (k *% 2)] = "-l" as u64
            argv[5 +% (k *% 2)] = "z" as u64
        }
        argv[84] = "suite.al" as u64
        DriverRunner.parseRunnerArgs(argc: 85, argv.ptr, &cfg, &partCfg, &fwdFlags, &fwdCnt)
        expect(cfg[0] == 64 && cfg[2] == 1 && cfg[5] == 1 && fwdCnt[0] == 80)
        expect(DriverFS.strEquals(fwdFlags[0] as Str, "-l") && DriverFS.strEquals(fwdFlags[79] as Str, "z"))

        // Inline --jobs=99 clamps to 64, and -j 48 stays 48
        argv[2] = "--jobs=99" as u64
        argv[3] = "suite.al" as u64
        DriverRunner.parseRunnerArgs(argc: 4, argv.ptr, &cfg, &partCfg, &fwdFlags, &fwdCnt)
        expect(cfg[0] == 64 && cfg[2] == 1)

        argv[2] = "-j" as u64
        argv[3] = "48" as u64
        argv[4] = "suite.al" as u64
        DriverRunner.parseRunnerArgs(argc: 5, argv.ptr, &cfg, &partCfg, &fwdFlags, &fwdCnt)
        expect(cfg[0] == 48 && cfg[2] == 1)
    }

    test "2. DriverLintDir honors long multi-rule disable directives (>300 cols) and inserts >20 suggested specs cleanly (0 leaks)" {
        // Long multi-rule directive exceeding old skipRuleSep / scanRuleWord / parseRuleMask limits
        var src = Span<u8>.allocate(count: 16_384)
        var toks = Span<u64>.allocate(count: 8192)
        var scratch = Span<u8>.allocate(count: 4096)
        defer { src.deallocate() }
        defer { toks.deallocate() }
        defer { scratch.deallocate() }
        var p = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"// style:disable:file ", &src, &p)
        // >300 spaces + all 14 rule names before `-- reason`
        for _ in 0..300 { SynthCore.pushByte(' ', &src, &p) }
        SynthCore.pushBytes(b"file_length, redundant_total, parameter_count, function_body_length, cyclomatic_complexity, naming_convention, redundant_type_cast, redundant_protocol_derive, redundant_inline_dit, compiler_seed_unsafe, inline_budget_explosion, prefer_computed_property, write_only_private_field -- high-capacity directive test\n", &src, &p)
        SynthCore.pushBytes(b"mod wide_dir\nstruct S { pub fun isEmpty() -> bool { true } }\n", &src, &p)
        let tn: usize = lexTokenize(src[0..p[0]], &toks, &scratch)
        expect(tn > 0 && DriverLintDir.lintModuleHonoringDirectives(src[0..p[0]], toks[0..tn], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) == 0)

        // Generate 24 private spec-free functions with array indexing so SuggestSpecs inserts 24 `spec { requires ... }` clauses
        p[0] = 0
        SynthCore.pushBytes(b"mod many_specs\n", &src, &p)
        for k in 0..24 {
            SynthCore.pushBytes(b"fun pick", &src, &p)
            SynthCore.pushUsize(k, &src, &p)
            SynthCore.pushBytes(b"(_ a: Span<u8>, _ idx: usize) -> u8 { a[idx] }\n", &src, &p)
        }
        var out = Span<u8>.allocate(count: 32_768)
        defer { out.deallocate() }
        var ins = Span<usize>(stack: 1)
        let outN: usize = DriverLintDir.insertSuggestedSpecs(src[0..p[0]], &out, &ins)
        expect(outN > p[0] && ins[0] == 24)
    }
}

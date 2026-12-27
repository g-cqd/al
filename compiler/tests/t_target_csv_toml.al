/// E2E Regression Suite — BSOTA-18 Phase 2: Multi-Predicate `target(a, b)`, CSV `--target a,b`, & `al.toml` `[package] targets` (`t754`).
mod compiler.tests.t_target_csv_toml

use compiler.ast.parse_mod
use compiler.checker.target_prop
use compiler.driver.al_project
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

struct TargetCsvHarness {
    static fun checkUnderMask(_ src: Span<u8>, ctxMask: u32) -> u32 {
        var toks = Span<u64>(stack: 1024)
        var scratch = Span<u8>(stack: 256)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var ast = Span<u32>(stack: 4096)
        var extra = Span<u32>(stack: 2048)
        var st = Span<u32>(stack: 8)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        var syms = Span<u64>(stack: 512)
        var sSt = Span<u32>(stack: 4)
        let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &sSt)
        var rep = Span<u32>(stack: 12)
        rep[10] = TargetProp.encodeCtxMask(ctxMask)
        let _ok: bool = SelfHostCheck.checkModule(src, toks[0..tn], ast, extra, syms, symbolCount: sc, moduleRoot: root, &rep)
        rep[2]
    }
}

suite "BSOTA-18 Phase 2 Multi-Predicate target(a, b), CSV --target, and al.toml targets (t754)" {
    test "multi-predicate target(arm64, x86_64) unions archs and target(arm64, macos) intersects axes" {
        let src: Span<u8> = b"pub @target(arm64, x86_64) fun bothSha2() {}\npub @target(arm64, macos) fun macArm() {}\npub @target(posix, ptr64) fun posix64() {}\n"
        var toks = Span<u64>(stack: 128)
        var sc = Span<u8>(stack: 64)
        let tn: usize = lexTokenize(src, &toks, &sc)
        var mBoth: u32 = 0
        var mMac: u32 = 0
        var mPosix: u32 = 0
        for i in 0..tn {
            if AstArena.tokenMatches(src, toks[i], b"bothSha2") { mBoth = TargetProp.funVariantMask(src, toks[0..tn], nameToken: i as u32) }
            if AstArena.tokenMatches(src, toks[i], b"macArm") { mMac = TargetProp.funVariantMask(src, toks[0..tn], nameToken: i as u32) }
            if AstArena.tokenMatches(src, toks[i], b"posix64") { mPosix = TargetProp.funVariantMask(src, toks[0..tn], nameToken: i as u32) }
        }
        expect(mBoth == ((TargetProp.arm64 | TargetProp.x8664) | TargetProp.allOs))
        expect(mMac == (TargetProp.arm64 | TargetProp.osMacos))
        expect(mPosix == ((TargetProp.arm64 | TargetProp.x8664 | TargetProp.riscv64 | TargetProp.riscv64Rvv) | (TargetProp.osMacos | TargetProp.osLinux | TargetProp.osIos)))

        // End-to-end: target(arm64, x86_64) allows sha256h (supported by both) under --target all,
        // but rejects arm64-only sha512h (missing on x86_64)!
        let okMulti: Span<u8> = b"mod m\npub @target(arm64, x86_64) fun f(_ a: Simd4<u32>, _ b: Simd4<u32>, _ c: Simd4<u32>) -> Simd4<u32> {\n    a.sha256h(b, c)\n}\n"
        expect(TargetCsvHarness.checkUnderMask(okMulti, ctxMask: TargetProp.allMask()) == 0)
        let badMulti: Span<u8> = b"mod m\npub @target(arm64, x86_64) fun f(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> {\n    a.sha512h(b, c)\n}\n"
        expect(TargetCsvHarness.checkUnderMask(badMulti, ctxMask: TargetProp.allMask()) == 1)
    }

    test "CSV --target parser builds exact arch/OS union masks and rejects unknown items" {
        let mAw: u32 = TargetProp.parseCsvTargetMask(b"arm64,wasm32")
        expect((mAw & TargetProp.allCpu) == (TargetProp.arm64 | TargetProp.wasm32))
        let mAx: u32 = TargetProp.parseCsvTargetMask(b"arm64-macos, x86_64-linux")
        expect(mAx == (TargetProp.arm64 | TargetProp.x8664 | TargetProp.osMacos | TargetProp.osLinux))
        expect(TargetProp.parseCsvTargetMask(b"all") == TargetProp.allMask())
        expect(TargetProp.parseCsvTargetMask(b"arm64,bogus_cpu") == 0)
        let encAw: u32 = DriverProject.parseTargetCsvStr("arm64,wasm32")
        expect(TargetProp.hasCtxMask(encAw) && !TargetProp.isFeatureAvailable(encAw, reqFeat: 2))
        let encAx: u32 = DriverProject.parseTargetCsvStr("arm64,x86_64")
        expect(TargetProp.isFeatureAvailable(encAx, reqFeat: 2) && !TargetProp.isFeatureAvailable(encAx, reqFeat: 8))
    }

    test "al.toml [package] targets supports both array and quoted string forms" {
        let tomlArr: Span<u8> = b"[package]\nname = \"demo\"\ntargets = [\"arm64\", \"x86_64\", \"wasm32\"]\n\n[lint]\nfile_length = 500\n"
        var out = Span<u8>(stack: 256)
        let n1: usize = DriverProject.extractPackageTargets(tomlArr, &out)
        expect(n1 > 0)
        let m1: u32 = TargetProp.parseCsvTargetMask(out[0..n1])
        expect((m1 & TargetProp.allCpu) == (TargetProp.arm64 | TargetProp.x8664 | TargetProp.wasm32))

        let tomlAll: Span<u8> = b"[package]\nname = \"demo\"\ntargets = \"all\"\n"
        let n2: usize = DriverProject.extractPackageTargets(tomlAll, &out)
        expect(n2 == 3 && TargetProp.parseCsvTargetMask(out[0..n2]) == TargetProp.allMask())
    }
}

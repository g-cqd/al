/// E2E Regression Suite — BSOTA-18 TypeChef Single-Pass `TargetMask` Presence-Condition Propagation (`t744`).
///
/// Exercises `SelfHostCheck.checkModule` under `--target all` (`TargetProp.encodeCtxMask(TargetProp.allMask())`)
/// across all positive guarded patterns (`if`/`else`, `!=`, `!`, `&&`, `||`, `guard ... else`,
/// early-return post-domination, `switch Target.arch`, `Target.hasNeon`/`hasSha512`, `target(neon)`)
/// and negative unguarded / wrong-arch intrinsic bugs (including `sha256h` inside `if Target.arch == .wasm32`,
/// unguarded `sha256h`, ARMv8.2 `sha512h` inside `if Target.arch == .x86_64`, and `target(scalar)` calling `sha256h`).
mod compiler.tests.t_target_all_propagation

use compiler.ast.parse_mod
use compiler.checker.target_prop
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

struct TargetPropHarness {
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

suite "BSOTA-18 TypeChef TargetMask Presence-Condition Propagation (t744)" {
    test "positive: if/else, guard, early-return, switch Target.arch, Target.hasSha512 & target(neon) pass under --target all" {
        let allM: u32 = TargetProp.allMask()
        let okSrc: Span<u8> = b"mod m\npub fun f1(_ a: Simd4<u32>, _ b: Simd4<u32>, _ c: Simd4<u32>) -> Simd4<u32> {\n    if Target.arch == .arm64 || Target.arch == .x86_64 {\n        return a.sha256h(b, c)\n    }\n    a\n}\npub fun f2(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> {\n    guard Target.arch == .arm64 else { return a }\n    a.sha512h(b, c)\n}\npub fun f3(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> {\n    if Target.arch != .arm64 { return a }\n    a.sha512h(b, c)\n}\npub fun f4(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> {\n    if Target.hasSha512 {\n        return a.sha512h(b, c)\n    }\n    a\n}\npub fun f5(_ a: Simd4<u32>, _ b: Simd4<u32>, _ c: Simd4<u32>) -> Simd4<u32> {\n    switch Target.arch {\n        case .arm64, .x86_64 { a.sha256h(b, c) }\n        default { a }\n    }\n}\npub @target(neon) fun f6(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> {\n    a.sha512h(b, c)\n}\n"
        expect(TargetPropHarness.checkUnderMask(okSrc, ctxMask: allM) == 0)

        // Dead branch under single-target arm64: `if Target.arch == .wasm32` is unreachable -> 0 false errors!
        let deadWasm: Span<u8> = b"mod m\npub fun g(_ a: Simd4<u32>, _ b: Simd4<u32>, _ c: Simd4<u32>) -> Simd4<u32> {\n    if Target.arch == .wasm32 { return a.sha256h(b, c) }\n    a\n}\n"
        expect(TargetPropHarness.checkUnderMask(deadWasm, ctxMask: TargetProp.arm64 | TargetProp.osMacos) == 0)
    }

    test "negative: rejects unguarded sha256h, sha256h in wasm32 branch, sha512h in x86_64 branch, and target(scalar) crypto" {
        let allM: u32 = TargetProp.allMask()

        let badWasm: Span<u8> = b"mod m\npub fun bad(_ a: Simd4<u32>, _ b: Simd4<u32>, _ c: Simd4<u32>) -> Simd4<u32> {\n    if Target.arch == .wasm32 { return a.sha256h(b, c) }\n    a\n}\n"
        expect(TargetPropHarness.checkUnderMask(badWasm, ctxMask: allM) == 1)
        expect(TargetPropHarness.checkUnderMask(badWasm, ctxMask: TargetProp.wasm32 | TargetProp.osWasi) == 1)

        let unguarded: Span<u8> = b"mod m\npub fun bad(_ a: Simd4<u32>, _ b: Simd4<u32>, _ c: Simd4<u32>) -> Simd4<u32> {\n    a.sha256h(b, c)\n}\n"
        expect(TargetPropHarness.checkUnderMask(unguarded, ctxMask: allM) == 1)

        let badX64Sha512: Span<u8> = b"mod m\npub fun bad(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> {\n    if Target.arch == .x86_64 { return a.sha512h(b, c) }\n    a\n}\n"
        expect(TargetPropHarness.checkUnderMask(badX64Sha512, ctxMask: allM) == 1)
        expect(TargetPropHarness.checkUnderMask(badX64Sha512, ctxMask: TargetProp.x8664 | TargetProp.osLinux) == 1)

        let badElse: Span<u8> = b"mod m\npub fun bad(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> {\n    if Target.arch == .arm64 { return a } else { return a.sha512h(b, c) }\n}\n"
        expect(TargetPropHarness.checkUnderMask(badElse, ctxMask: allM) == 1)

        let badScalar: Span<u8> = b"mod m\npub @target(scalar) fun bad(_ a: Simd4<u32>, _ b: Simd4<u32>, _ c: Simd4<u32>) -> Simd4<u32> {\n    a.sha256h(b, c)\n}\n"
        expect(TargetPropHarness.checkUnderMask(badScalar, ctxMask: allM) == 1)
    }
}

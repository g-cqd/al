/// Wave 36 (`t753`): Bounded Transitive Target-Mask Inference & `E0419`/`E0420` Call-Site Gate Suite.
///
/// Exercises:
/// 1. Transitive fixed-point target narrowing (`SymbolsTarget.computeTransitiveTargetMasks`) across
///    multi-hop `fun` -> `fun` -> `target(macos) extern "C"`, `test` -> `target(arm64)` helper,
///    and `fun` -> `target(ptr64)` native fun while keeping guarded callers (`if Target.os == .macOS`,
///    early-return `if Target.os != .macOS { return 0 }`) portable.
/// 2. Live `SelfHostCheck.checkModule` enforcement of `E0419` (arch/OS mismatch) and `E0420`
///    (32-bit vs 64-bit pointer-width mismatch) under `--target all` and `--target wasm32` (`ptr32`),
///    plus acceptance when guarded by `Target.os`, `Target.arch`, `Target.pointerBits`, or matching `target(...)`.
proven mod compiler.tests.t_target_transitive

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.checker.target_prop
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.sema.symbols_target
use compiler.sema.target_mask
use compiler.verify.checker

private fun findMaskByName(
    _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>,
    _ declNodes: Span<u32>, _ declMasks: Span<u32>, count: usize, _ name: Span<u8>
) -> u32 {
    for i in 0..count {
        let nt = AstArena.nodeToken(ast, declNodes[i]) as usize
        if nt < toks.count && AstArena.tokenMatches(src, toks[nt], name) { return declMasks[i] }
    }
    0
}

private fun checkSrcUnderRep10(_ src: Span<u8>, rep10: u32, rep: inout Span<u32>) -> bool {
    var toks = Span<u64>(stack: 256)
    var scr = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scr)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if st[3] != 0 { return false }
    var syms = Span<u64>(stack: 512)
    var symSt = Span<u32>(stack: 4)
    let symCount: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    for k in 0..12 { rep[k] = 0 }
    rep[10] = rep10
    let _rc: u32 = SelfHostCheck.checkModule(src, toks[0..tn], ast, extra, syms, symbolCount: symCount, moduleRoot: root, &rep)
    true
}

test "SymbolsTarget infers transitive target masks across multi-hop calls while preserving guarded callers" {
    let src: Span<u8> = b"mod m\n@target(macos) extern \"C\" { fun macRaw() -> i32 }\n@target(arm64) pub fun armRaw() -> i32 { 7 }\n@target(ptr64) extern \"C\" fun ptr64Raw() -> u64\npub fun hop1Mac() -> i32 { macRaw() }\npub fun hop2Mac() -> i32 { hop1Mac() }\npub fun guardedMac() -> i32 { if Target.os == .macOS { return macRaw() } 0 }\npub fun earlyRetMac() -> i32 { if Target.os != .macOS { return 0 } macRaw() }\npub fun callsPtr64() -> u64 { ptr64Raw() }\ntest \"armTest\" { let _x: i32 = armRaw() }\n"
    var toks = Span<u64>(stack: 256)
    var scr = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scr)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0)
    var dNodes = Span<u32>(stack: 32)
    var dMasks = Span<u32>(stack: 32)
    let cnt: usize = SymbolsTarget.computeTransitiveTargetMasks(src, toks[0..tn], ast, extra, moduleRoot: root, &dNodes, &dMasks)
    expect(cnt == 9)

    let mHop1: u32 = findMaskByName(src, toks[0..tn], ast, dNodes, dMasks, count: cnt, b"hop1Mac")
    let mHop2: u32 = findMaskByName(src, toks[0..tn], ast, dNodes, dMasks, count: cnt, b"hop2Mac")
    let mGuarded: u32 = findMaskByName(src, toks[0..tn], ast, dNodes, dMasks, count: cnt, b"guardedMac")
    let mEarly: u32 = findMaskByName(src, toks[0..tn], ast, dNodes, dMasks, count: cnt, b"earlyRetMac")
    let mPtr64: u32 = findMaskByName(src, toks[0..tn], ast, dNodes, dMasks, count: cnt, b"callsPtr64")

    expect((mHop1 & TargetMask.osMacos) != 0 && (mHop1 & TargetMask.osLinux) == 0)
    expect((mHop2 & TargetMask.osMacos) != 0 && (mHop2 & TargetMask.osLinux) == 0)
    expect(mGuarded == TargetMask.portable)
    expect(mEarly == TargetMask.portable)
    expect((mPtr64 & TargetMask.ptr64) != 0 && (mPtr64 & TargetMask.ptr32) == 0)
    // Last decl is `test "armTest"`, narrowed transitively to arm64 via `armRaw()`
    expect((dMasks[8] & TargetMask.archArm64) != 0 && (dMasks[8] & TargetMask.archX64) == 0)
}

test "SelfHostCheck enforces E0419 (arch/OS) and E0420 (ptr32/ptr64) unguarded vs guarded and matching target(...) callers" {
    let allRep10: u32 = TargetProp.encodeCtxMask(TargetProp.allMask())
    let wasmRep10: u32 = TargetProp.encodeCtxMask(TargetProp.wasm32 | TargetProp.osWasi)
    var rep = Span<u32>(stack: 12)

    // 1. Unguarded call to @target(macos) extern under --target all -> E0419
    expect(checkSrcUnderRep10(b"mod m\n@target(macos) extern \"C\" { fun macRaw() -> i32 }\npub fun bad() -> i32 { macRaw() }\n", rep10: allRep10, &rep) && rep[2] >= 1 && rep[9] == SymbolsTarget.diagArchOsMismatch)

    // 2. Guarded if Target.os == .macOS -> PASS (0 errors)
    expect(checkSrcUnderRep10(b"mod m\n@target(macos) extern \"C\" { fun macRaw() -> i32 }\npub fun ok() -> i32 { if Target.os == .macOS { return macRaw() } 0 }\n", rep10: allRep10, &rep) && rep[2] == 0)

    // 3. Guarded early-return Target.arch != .arm64 -> PASS (0 errors)
    expect(checkSrcUnderRep10(b"mod m\n@target(arm64) pub fun armOnly() -> i32 { 1 }\npub fun ok() -> i32 { if Target.arch != .arm64 { return 0 } armOnly() }\n", rep10: allRep10, &rep) && rep[2] == 0)

    // 4. Matching composable @target(arm64, macos) caller -> PASS (0 errors)
    expect(checkSrcUnderRep10(b"mod m\n@target(macos) extern \"C\" { fun macRaw() -> i32 }\n@target(arm64, macos) pub fun ok() -> i32 { macRaw() }\n", rep10: allRep10, &rep) && rep[2] == 0)

    // 5. Unguarded call to @target(ptr64) extern "C" fun under wasm32 (ptr32) -> E0420
    expect(checkSrcUnderRep10(b"mod m\n@target(ptr64) extern \"C\" fun ptr64Raw() -> u64\npub fun bad() -> u64 { ptr64Raw() }\n", rep10: wasmRep10, &rep) && rep[2] >= 1 && rep[9] == SymbolsTarget.diagPtrWidthMismatch)

    // 6. Guarded Target.pointerBits == 64 under --target all -> PASS (0 errors)
    expect(checkSrcUnderRep10(b"mod m\n@target(ptr64) extern \"C\" fun ptr64Raw() -> u64\npub fun ok() -> u64 { if Target.pointerBits == 64 { return ptr64Raw() } 0 }\n", rep10: allRep10, &rep) && rep[2] == 0)
}

test "SymbolsTarget handles forRange extra offsets and do/catch blocks without AST-ID collisions" {
    let src: Span<u8> = b"mod m\n@target(posix) extern \"C\" { fun osRaw(_ n: usize) -> i32 }\npub fun safe(_ n: usize) -> i32 {\n    var acc: i32 = 0\n    if n <= 8 {\n        switch Target.os {\n            case .macOS, .iOS, .linux { acc = osRaw(n) }\n            default { acc = -1 }\n        }\n        return acc\n    }\n    var k: usize = 0\n    while k < n limit 16 {\n        switch Target.os {\n            case .macOS, .iOS, .linux { acc = osRaw(1) }\n            default { acc = -1 }\n        }\n        for i in 0..4 { acc +%= i as i32 }\n        k +%= 1\n    }\n    acc\n}\npub fun doCatchBad() -> i32 {\n    do { return osRaw(1) } catch _ { return -1 }\n}\n"
    var toks = Span<u64>(stack: 512)
    var scr = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scr)
    var ast = Span<u32>(stack: 2048)
    var ext = Span<u32>(stack: 1024)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &st)
    expect(st[3] == 0)
    var dNodes = Span<u32>(stack: 32)
    var dMasks = Span<u32>(stack: 32)
    let cnt: usize = SymbolsTarget.computeTransitiveTargetMasks(src, toks[0..tn], ast, ext, moduleRoot: root, &dNodes, &dMasks)
    expect(cnt == 3)
    expect((dMasks[0] & TargetMask.osWasi) == 0)
    expect(dMasks[1] == TargetMask.portable)
    expect((dMasks[2] & TargetMask.osWasi) == 0)
}

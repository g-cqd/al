/// E2E Regression Suite — Wave 56 (`t870`): BSOTA-31 P1/P2 Security & Soundness Closure.
///
/// Covers all 4 findings closed in `t870`:
/// 1. **F-07 (`EffectCaps`):** `effects no_alloc` rejects heap allocations inside closure bodies (`Span(heap:)`)
///    AND dynamic `any P` / `inout any P` calls when the protocol/conformer lacks `no_alloc` (`E0103`),
///    while permitting pure `no_alloc` protocols and pure closed-world conformers.
/// 2. **F-08 (`SymbolsTarget` + `SemaIndex` + `SelfHostCheckWalk`):** Cross-module `@target(macos)` / `@target(ptr64)`
///    declarations stamp their transitive `TargetMask` into `SemaTable`, enforcing `E0419`/`E0420` across module boundaries
///    while permitting properly guarded callers (`if Target.os == .macOS`, `switch Target.os`).
/// 3. **F-10 (`OwnershipStmts`):** Non-`Releasable` `linear struct` values live across a throwing `try` expression are
///    rejected fail-closed (`E0102`) unless protected by `defer { err in ... }` / `defer { ... }`, while `: Releasable`
///    auto-released linear structs remain zero-false-positive.
/// 4. **F-11 (`DriverSandbox`):** `--sandbox=strict` emits strict W^X writable SBPL rules (no `process-exec` /
///    `file-map-executable` on writable paths) and confines temp writes to an isolated per-invocation directory rather
///    than granting blanket `/tmp` access.
mod compiler.tests.t_p1_security_hardening

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.checker.target_prop
use compiler.driver.al_sandbox
use compiler.emit.existential_synth
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.sema.symbols_target
use compiler.verify.checker

private fun runSingleModuleCheck(_ rawSrc: Span<u8>, rep10: u32, rep: inout Span<u32>) -> u32 {
    var expBuf = Span<u8>.allocate(count: 65_536)
    let expLen: usize = ExistentialSynth.containsAnyProtocol(rawSrc, off: 0, len: rawSrc.count)
        ? ExistentialSynth.expandSource(rawSrc, &expBuf)
        : 0
    let src: Span<u8> = expLen > 0 ? expBuf[0..expLen] : rawSrc
    var toks = Span<u64>.allocate(count: 4096)
    var scr = Span<u8>.allocate(count: 2048)
    var ast = Span<u32>.allocate(count: 8192)
    var ext = Span<u32>.allocate(count: 8192)
    var syms = Span<u64>.allocate(count: 4096 *% 10)
    var symSt = Span<u32>(stack: 8)
    var pSt = Span<u32>(stack: 8)
    let tn: usize = lexTokenize(src, &toks, &scr)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &pSt)
    let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, ext, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    rep[10] = rep10
    let errs: u32 = SelfHostCheck.checkModule(src, toks[0..tn], ast, ext, syms, symbolCount: sc, moduleRoot: root, &rep)
    expBuf.deallocate()
    toks.deallocate()
    scr.deallocate()
    ast.deallocate()
    ext.deallocate()
    syms.deallocate()
    errs
}

private fun runCrossModuleCheck(_ depSrc: Span<u8>, _ callerSrc: Span<u8>, rep10: u32, rep: inout Span<u32>) -> u32 {
    var dToks = Span<u64>.allocate(count: 2048)
    var dScr = Span<u8>.allocate(count: 1024)
    var dAst = Span<u32>.allocate(count: 4096)
    var dExt = Span<u32>.allocate(count: 4096)
    var cToks = Span<u64>.allocate(count: 2048)
    var cScr = Span<u8>.allocate(count: 1024)
    var cAst = Span<u32>.allocate(count: 4096)
    var cExt = Span<u32>.allocate(count: 4096)
    var syms = Span<u64>.allocate(count: 4096 *% 10)
    var symSt = Span<u32>(stack: 8)
    var dSt = Span<u32>(stack: 8)
    var cSt = Span<u32>(stack: 8)
    let dTn: usize = lexTokenize(depSrc, &dToks, &dScr)
    let dRoot: u32 = AstModParser.parseModule(depSrc, dToks[0..dTn], &dAst, &dExt, &dSt)
    let _sc0: u32 = SemaTable.indexModule(depSrc, dToks[0..dTn], dAst, dExt, moduleRoot: dRoot, fileIdentifier: 0, &syms, &symSt)
    let cTn: usize = lexTokenize(callerSrc, &cToks, &cScr)
    let cRoot: u32 = AstModParser.parseModule(callerSrc, cToks[0..cTn], &cAst, &cExt, &cSt)
    let sc: u32 = SemaTable.indexModule(callerSrc, cToks[0..cTn], cAst, cExt, moduleRoot: cRoot, fileIdentifier: 1, &syms, &symSt)
    rep[7] = 1
    rep[10] = rep10
    let errs: u32 = SelfHostCheck.checkModule(callerSrc, cToks[0..cTn], cAst, cExt, syms, symbolCount: sc, moduleRoot: cRoot, &rep)
    dToks.deallocate()
    dScr.deallocate()
    dAst.deallocate()
    dExt.deallocate()
    cToks.deallocate()
    cScr.deallocate()
    cAst.deallocate()
    cExt.deallocate()
    syms.deallocate()
    errs
}

private fun bufContains(_ buf: Span<u8>, len: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > len { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count { if buf[i +% j] != needle[j] { ok = false } }
        if ok { return true }
    }
    false
}

suite "Wave 56 (t870) BSOTA-31 P1/P2 Security & Soundness Hardening" {
    test "F-07: effects no_alloc rejects heap-allocating closures and non-no_alloc any P while allowing pure protocols" {
        let badClosure: Span<u8> = b"mod m\npub fun leak(_ n: usize) -> u64 spec { effects no_alloc, no_recursion } {\n    let f = { (k: usize) -> u64 in\n        let s = Span<u8>(heap: k)\n        s.count as u64\n    }\n    0\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runSingleModuleCheck(badClosure, rep10: 0, &r1) > 0 && r1[9] == 1)

        let badAny: Span<u8> = b"mod m\npub protocol Sneaky {\n    fun run() -> u64\n}\npub struct HeapAllocr: Sneaky {\n    pub let n: usize\n    pub fun run() -> u64 {\n        let s = Span<u8>(heap: self.n)\n        s.count as u64\n    }\n}\npub fun pureCaller(_ s: any Sneaky) -> u64 spec { effects no_alloc, no_recursion } {\n    s.run()\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runSingleModuleCheck(badAny, rep10: 0, &r2) > 0 && r2[9] == 1)

        let badOpenAny: Span<u8> = b"mod m\npub protocol OpenSneaky {\n    fun run() -> u64\n}\npub struct BigImpl: OpenSneaky {\n    pub let a: u64\n    pub let b: u64\n    pub let c: u64\n    pub let d: u64\n    pub let e: u64\n    pub fun run() -> u64 { self.a }\n}\npub fun pureOpen(_ s: inout any OpenSneaky) -> u64 spec { effects no_alloc, no_recursion } {\n    s.run()\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runSingleModuleCheck(badOpenAny, rep10: 0, &r3) > 0 && r3[9] == 1)

        let okPureAny: Span<u8> = b"mod m\npub protocol PureP {\n    fun run() -> u64 spec { effects no_alloc, no_recursion }\n}\npub struct PureImpl: PureP {\n    pub let x: u64\n    pub fun run() -> u64 spec { effects no_alloc, no_recursion } { self.x }\n}\npub fun pureOk(_ s: any PureP) -> u64 spec { effects no_alloc, no_recursion } {\n    s.run()\n}\n"
        var r4 = Span<u32>(stack: 12)
        expect(runSingleModuleCheck(okPureAny, rep10: 0, &r4) == 0)
    }

    test "F-08: cross-module @target(macos) and @target(ptr64) enforce E0419/E0420 while permitting guarded callers" {
        let depMac: Span<u8> = b"mod dep\n@target(macos) extern \"C\" fun getppid() -> i32\n@target(macos) pub fun macOnlyHelper() -> i32 { unsafe { getppid() } }\n@target(ptr64) pub fun ptr64Helper() -> u64 { 1 }\n"
        let badMacCaller: Span<u8> = b"mod app\npub fun portableCaller() -> i32 { macOnlyHelper() }\n"
        let okMacCaller: Span<u8> = b"mod app\npub fun guardedCaller() -> i32 {\n    if Target.os == .macOS { return macOnlyHelper() }\n    0\n}\n"
        let badPtrCaller: Span<u8> = b"mod app\npub fun wasmCaller() -> u64 { ptr64Helper() }\n"
        let allRep10: u32 = TargetProp.encodeCtxMask(TargetProp.allMask())
        let wasmRep10: u32 = TargetProp.encodeCtxMask(TargetProp.wasm32 | TargetProp.osWasi)

        var r1 = Span<u32>(stack: 12)
        expect(runCrossModuleCheck(depMac, badMacCaller, rep10: allRep10, &r1) > 0 && r1[9] == SymbolsTarget.diagArchOsMismatch)

        var r2 = Span<u32>(stack: 12)
        expect(runCrossModuleCheck(depMac, okMacCaller, rep10: allRep10, &r2) == 0)

        var r3 = Span<u32>(stack: 12)
        expect(runCrossModuleCheck(depMac, badPtrCaller, rep10: wasmRep10, &r3) > 0 && r3[9] == SymbolsTarget.diagPtrWidthMismatch)
    }

    test "F-10: non-Releasable linear struct live across try fails closed (E0102) unless guarded by defer { err in ... }" {
        let badLeak: Span<u8> = b"mod m\npub linear struct RawToken {\n    pub let id: u64\n    pub consuming fun close() {}\n}\npub fun mayFail(_ x: u64) throws(u64) -> u64 {\n    if x == 0 { throw 1 }\n    x\n}\npub fun leakOnTry(_ x: u64) throws(u64) -> u64 {\n    let r = RawToken(id: 7)\n    let v: u64 = try mayFail(x)\n    r.close()\n    v\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runSingleModuleCheck(badLeak, rep10: 0, &r1) >= 1)

        let okDeferErr: Span<u8> = b"mod m\npub linear struct RawToken {\n    pub let id: u64\n    pub consuming fun close() {}\n}\npub fun mayFail(_ x: u64) throws(u64) -> u64 {\n    if x == 0 { throw 1 }\n    x\n}\npub fun safeOnTry(_ x: u64) throws(u64) -> u64 {\n    let r = RawToken(id: 7)\n    defer { err in r.close() }\n    let v: u64 = try mayFail(x)\n    r.close()\n    v\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runSingleModuleCheck(okDeferErr, rep10: 0, &r2) == 0)

        let okReleasable: Span<u8> = b"mod m\npub linear struct AutoToken: Releasable {\n    pub let id: u64\n    pub consuming fun release() {}\n}\npub fun mayFail(_ x: u64) throws(u64) -> u64 {\n    if x == 0 { throw 1 }\n    x\n}\npub fun safeAuto(_ x: u64) throws(u64) -> u64 {\n    let r = AutoToken(id: 7)\n    let v: u64 = try mayFail(x)\n    v\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runSingleModuleCheck(okReleasable, rep10: 0, &r3) == 0)
    }

    test "F-11: strict SBPL enforces W^X on writable params (no process-exec) and omits inline /tmp" {
        var sbpl = Span<u8>(stack: 8_192)
        var pModes = Span<u32>(stack: 4)
        pModes[0] = 0
        pModes[1] = 1
        let n: usize = DriverSandbox.compileSbpl(allowJit: false, allowLoopback: false, pModes, pCount: 2, &sbpl)
        expect(n > 200)
        expect(bufContains(sbpl, len: n, b"(allow file-read* file-write* (subpath (param \"P1\")))"))
        expect(!bufContains(sbpl, len: n, b"file-write* file-map-executable process-exec"))
        expect(!bufContains(sbpl, len: n, b"\"/tmp\""))
        expect(!bufContains(sbpl, len: n, b"\"/private/tmp\""))
    }
}

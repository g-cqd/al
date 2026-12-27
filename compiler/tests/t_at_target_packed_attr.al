/// E2E Regression Suite — Pillar-2 `@target(...)`, `@packed(be|le)` & `@bits(N)` Attributes (`t813`).
///
/// Exercises:
/// 1. `@target(posix) extern "C"`, `@target(macos) extern "C"`, `@target(linux) native fun`,
/// 2. `@target(arm64, macos)`, `@target(neon)`/`@target(scalar)` multi-version dispatch on free `fun` & struct methods,
/// 3. `@target(arm64, macos)` on `test` declarations,
/// 4. `E0419`/`E0420` transitive enforcement on `@target(...)` via `SelfHostCheck.checkModule` + `TargetProp` + `SymbolsTarget`,
/// 5. `@packed(be)` / `@packed(le)` structs and `@bits(N)` fields (AST `aux` metadata + fail-closed invalid payloads).
proven mod compiler.tests.t_at_target_packed_attr

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.checker.target_prop
use compiler.emit.llvm_bin_pack
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.sema.symbols_target
use compiler.verify.checker

@target(posix)
extern "C" {
    pub fun getpid() -> i32
}

@target(macos)
extern "C" {
    pub fun getppid() -> i32
}

@target(linux)
extern "C" fun al_linux_only_at_probe(_ flags: u32) -> i64

@target(scalar)
pub fun atMixMulti(_ a: u64, _ b: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (a ^ b) +% 11
}

@target(neon)
pub fun atMixMulti(_ a: u64, _ b: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (a ^ b) +% 11
}

@target(arm64, macos)
pub fun atArm64MacHelper(_ x: u64) -> u64
spec { effects no_alloc, no_recursion } {
    x *% 3 +% 7
}

pub struct AtMultiArchOps {
    pub @target(scalar) static fun tag(_ x: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        x ^ 0x5A5A
    }

    pub @target(neon) static fun tag(_ x: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        x ^ 0x5A5A
    }
}

@packed(be)
pub struct H2FrameHeader {
    @bits(24) pub var length: u32
    pub var frameType: u8
    pub var flags: u8
    @bits(1) pub var reserved: u8
    @bits(31) pub var streamId: u32
}

@packed(le)
pub struct UsbSetupPacket {
    @bits(5) pub var recipient: u8
    @bits(2) pub var reqType: u8
    @bits(1) pub var dir: u8
    pub var request: u8
    pub var value: u16
    pub var index: u16
    pub var length: u16
}

private fun checkSrcWithRep10(_ src: Span<u8>, rep10: u32, rep: inout Span<u32>) -> bool {
    var toks = Span<u64>(stack: 1024)
    var scratch = Span<u8>(stack: 256)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 2048)
    var extra = Span<u32>(stack: 1024)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if st[3] != 0 || root == 0 { return false }
    var syms = Span<u64>(stack: 2048)
    var symSt = Span<u32>(stack: 8)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    for k in 0..12 { rep[k] = 0 }
    rep[10] = rep10
    let _rc: u32 = SelfHostCheck.checkModule(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &rep)
    true
}

private fun parseFailCheck(_ src: Span<u8>) -> bool {
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 64)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let _r: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    st[3] != 0
}

@target(arm64, macos)
test "@target(arm64, macos) executes live extern, multi-version dispatch & @packed structs" {
    expect(unsafe { getpid() } > 0 && unsafe { getppid() } > 0)
    expect(atMixMulti(10, 4) == 25 && AtMultiArchOps.tag(0xFF) == (0xFF ^ 0x5A5A))
    expect(atArm64MacHelper(10) == 37)
    let hdr = H2FrameHeader(length: 1024, frameType: 1, flags: 4, reserved: 0, streamId: 7)
    let pkt = UsbSetupPacket(recipient: 1, reqType: 2, dir: 1, request: 6, value: 0x0100, index: 0, length: 18)
    expect(hdr.length == 1024 && hdr.streamId == 7 && pkt.request == 6 && pkt.length == 18)
}

test "SynthCore, Parser, LlvmBinPack, SymbolsTarget & TargetProp support @target, @packed(be|le) & @bits(N)" {
    let okSrc: Span<u8> = b"mod m\n@target(arm64, macos)\npub fun f() -> i32 { 1 }\n@packed(be)\npub struct S {\n    @bits(24) pub var len: u32\n    @bits(8) pub var tag: u8\n}\n@packed(le)\npub struct L {\n    pub @bits(16) var x: u16\n}\n"
    expect(SynthCore.validateAttributes(okSrc) == 0)

    var toks = Span<u64>(stack: 512)
    var scratch = Span<u8>(stack: 64)
    let tn: usize = lexTokenize(okSrc, &toks, &scratch)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(okSrc, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0 && root != 0)
    let dOff = AstArena.nodeA(ast, root) as usize
    let fNode: u32 = extra[dOff]
    let beNode: u32 = extra[dOff +% 1]
    let leNode: u32 = extra[dOff +% 2]
    let fTok: u32 = AstArena.nodeToken(ast, fNode)
    expect(LlvmBinPack.targetPredicatesMatch(okSrc, toks[0..tn], nameToken: fTok, targetCode: 0) == (Target.arch == .arm64 && Target.os == .macOS))
    expect(!LlvmBinPack.targetPredicatesMatch(okSrc, toks[0..tn], nameToken: fTok, targetCode: 2))
    expect(TargetProp.funVariantMask(okSrc, toks[0..tn], nameToken: fTok) == (TargetProp.arm64 | TargetProp.osMacos))
    expect(SymbolsTarget.declTargetMask(okSrc, toks[0..tn], nameToken: fTok) != 0)

    // Verify @packed(be)=1 (0x0080) and @packed(le)=2 (0x0100) in struct aux (bits 7..8), without setting extend bit 5 (32)!
    let beAux: u32 = AstArena.nodeAux(ast, beNode)
    let leAux: u32 = AstArena.nodeAux(ast, leNode)
    expect(((beAux >> 7) & 3) == 1 && (beAux & 32) == 0)
    expect(((leAux >> 7) & 3) == 2 && (leAux & 32) == 0)
    let beFieldsOff = AstArena.nodeA(ast, beNode) as usize
    let f0Aux: u32 = AstArena.nodeAux(ast, extra[beFieldsOff])
    let f1Aux: u32 = AstArena.nodeAux(ast, extra[beFieldsOff +% 1])
    expect((f0Aux & 0x80) != 0 && ((f0Aux >> 8) & 0x7F) == 24)
    expect((f1Aux & 0x80) != 0 && ((f1Aux >> 8) & 0x7F) == 8)

    // Fail-closed rejection on invalid @packed, @bits, and @target payloads!
    expect(parseFailCheck(b"mod m\n@packed(mid)\npub struct Bad { pub var x: u8 }\n"))
    expect(parseFailCheck(b"mod m\n@packed\npub struct Bad { pub var x: u8 }\n"))
    expect(parseFailCheck(b"mod m\n@packed(be)\npub struct Bad { @bits(0) pub var x: u8 }\n"))
    expect(parseFailCheck(b"mod m\n@packed(be)\npub struct Bad { @bits(65) pub var x: u64 }\n"))
    expect(parseFailCheck(b"mod m\n@target(bogus_arch)\npub fun f() -> i32 { 1 }\n"))
}

test "Transitive E0419 and E0420 enforcement works identically on @target(...) declarations" {
    let allRep10: u32 = TargetProp.encodeCtxMask(TargetProp.allMask())
    let wasmRep10: u32 = TargetProp.encodeCtxMask(TargetProp.wasm32 | TargetProp.osWasi)
    var rep = Span<u32>(stack: 12)

    let badArch: Span<u8> = b"mod m\n@target(macos) extern \"C\" { fun mac_only() -> i32 }\npub fun caller() -> i32 { mac_only() }\n"
    expect(checkSrcWithRep10(badArch, rep10: allRep10, &rep) && rep[2] >= 1 && rep[9] == SymbolsTarget.diagArchOsMismatch)

    let okArch: Span<u8> = b"mod m\n@target(macos) extern \"C\" { fun mac_only() -> i32 }\n@target(arm64, macos) pub fun caller() -> i32 { mac_only() }\n"
    expect(checkSrcWithRep10(okArch, rep10: allRep10, &rep) && rep[2] == 0)

    let badPtr: Span<u8> = b"mod m\n@target(ptr64) extern \"C\" fun ptr64_only() -> u64\npub fun caller() -> u64 { ptr64_only() }\n"
    expect(checkSrcWithRep10(badPtr, rep10: wasmRep10, &rep) && rep[2] >= 1 && rep[9] == SymbolsTarget.diagPtrWidthMismatch)

    // Retired legacy forms MUST be rejected fail-closed (`t863`)
    expect(parseFailCheck(b"mod m\nnative fun legacy_c() -> i32\n"))
    expect(parseFailCheck(b"mod m\ntarget(macos) extern \"C\" fun legacy_t() -> i32\n"))
    expect(parseFailCheck(b"mod m\npacked struct LegacyP { pub var x: u8 }\n"))
}

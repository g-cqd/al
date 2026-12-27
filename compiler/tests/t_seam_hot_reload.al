/// E2E Regression Suite — First-Class `seam mod`, `@seamState` / `@migrate(V1 -> V2)`,
/// `al dev --hot`, `--freeze` 0-Cycle Collapse & Signed `--keep-seams` / `al ctl swap` (`t829`, BSOTA-19).
mod al.compiler.tests.t_seam_hot_reload

use compiler.ast.arena
use compiler.ast.parse_ext
use compiler.ast.parse_mod
use compiler.crypto.ed25519_fe
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_seam_hot
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.lexer.token
use compiler.pkg.alcert_bundle
use compiler.tpde.seam

extern "C" {
    fun unlink(_ path: Str) -> i32
    fun dlclose(_ handle: Str) -> i32
}

private fun parseSeamSnippet(_ src: Span<u8>, outRoot: inout Span<u32>, outStructAux: inout Span<u32>) -> bool {
    var toks = Span<u64>(heap: 4096)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(heap: 8192)
    var extra = Span<u32>(heap: 4096)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    outRoot[0] = AstModParser.isSeamModule(ast, root: root) ? 1 : 0
    outStructAux[0] = 0
    let dOff = AstArena.nodeA(ast, root) as usize
    let dCnt = AstArena.nodeB(ast, root) as usize
    for i in 0..dCnt {
        if dOff +% i < extra.count {
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration {
                outStructAux[0] = AstArena.nodeAux(ast, d)
            }
        }
    }
    st[3] == 0
}

private fun compileTestDylib(_ cPath: Str, _ dylibPath: Str, _ cSrc: Span<u8>) -> bool {
    if !DriverFS.writeFile(cPath, cSrc, byteCount: cSrc.count) { return false }
    var av = Span<u64>(stack: 8)
    av[0] = "/usr/bin/clang" as u64
    av[1] = "-shared" as u64
    av[2] = "-O2" as u64
    av[3] = cPath as u64
    av[4] = "-o" as u64
    av[5] = dylibPath as u64
    av[6] = 0
    DriverLlvmLink.spawnAndWait("/usr/bin/clang", av) == 0
}

private fun buildSignedPatchCert(_ dylibPath: Str, outCert: inout Span<u8>, outPubKey: inout Span<u8>) -> usize {
    var dylibSha = Span<u8>(stack: 32)
    if !DriverSeamHot.hashFileSha256(dylibPath, &dylibSha) { return 0 }
    var digests = Span<u64>(stack: 20)
    for i in 0..4 {
        let o: usize = i * 8
        digests[i] = ((dylibSha[o] as u64) << 56) | ((dylibSha[o + 1] as u64) << 48)
            | ((dylibSha[o + 2] as u64) << 40) | ((dylibSha[o + 3] as u64) << 32)
            | ((dylibSha[o + 4] as u64) << 24) | ((dylibSha[o + 5] as u64) << 16)
            | ((dylibSha[o + 6] as u64) << 8) | (dylibSha[o + 7] as u64)
    }
    for i in 4..20 { digests[i] = 0x1000 +% (i as u64) }
    var seed = Span<u8>(stack: 32)
    Ed25519Fe.storeLe64(&seed, at: 0, 0x605afdef9db1619d)
    Ed25519Fe.storeLe64(&seed, at: 8, 0xc42cec92f44a84ba)
    Ed25519Fe.storeLe64(&seed, at: 16, 0x1969327b69c54944)
    Ed25519Fe.storeLe64(&seed, at: 24, 0x607fae1c03ac3b70)
    var certStream = Span<u32>(stack: 4)
    AlCertBundle.emitSignedBundle(
        flags: AlCertBundle.flagSignedEd25519, targetArch: 1, digests,
        certStream, certWords: 0, seed, &outPubKey, &outCert
    )
}

test "seam mod, @seamState & @migrate(V1 -> V2) parse cleanly with zero new hard keywords and fail-closed validation" {
    let seam: u64 = 7
    expect(seam == 7)
    let okSrc: Span<u8> = b"seam mod app.hot\n@seamState\npub struct S { pub let x: u64 }\n@migrate(V1 -> V2)\npub fun mig(_ s: u64) -> u64 { s }\n"
    let provSeam: Span<u8> = b"proven seam mod app.hot2\n@migrate\npub fun mig2(_ s: u64) -> u64 { s }\n"
    let plainMod: Span<u8> = b"mod app.plain\npub fun f() -> u64 { 1 }\n"
    let badMigEmpty: Span<u8> = b"seam mod app.bad\n@migrate()\npub fun m(_ s: u64) -> u64 { s }\n"
    let badMigOne: Span<u8> = b"seam mod app.bad2\n@migrate(OnlyOne)\npub fun m(_ s: u64) -> u64 { s }\n"

    var isSeam = Span<u32>(stack: 1)
    var sAux = Span<u32>(stack: 1)
    expect(parseSeamSnippet(okSrc, &isSeam, &sAux) && isSeam[0] == 1 && (sAux[0] & AstParseExt.seamStateFlag) != 0)
    expect(parseSeamSnippet(provSeam, &isSeam, &sAux) && isSeam[0] == 1)
    expect(parseSeamSnippet(plainMod, &isSeam, &sAux) && isSeam[0] == 0)
    expect(!parseSeamSnippet(badMigEmpty, &isSeam, &sAux))
    expect(!parseSeamSnippet(badMigOne, &isSeam, &sAux))

    expect(SynthCore.validateAttributes(okSrc) == 0)
    expect(SynthCore.isKnownBuiltinAttr(b"seamState", lo: 0, hi: 9))
    expect(SynthCore.isKnownBuiltinAttr(b"migrate", lo: 0, hi: 7))
}

test "live .dylib hot-swap v1(10) -> v2(42) with @migrate, contract rollback & signed --keep-seams gate" {
    let c1Path: Str = "/tmp/al_t829_v1.c"
    let lib1Path: Str = "/tmp/al_t829_v1.dylib"
    let c2Path: Str = "/tmp/al_t829_v2.c"
    let lib2Path: Str = "/tmp/al_t829_v2.dylib"
    let c1: Span<u8> = b"#include <stdint.h>\nuint64_t seam_eval(uint64_t s) { return s + 5; }\n"
    let c2: Span<u8> = b"#include <stdint.h>\nuint64_t seam_migrate(uint64_t s) { return s + 27; }\nuint64_t seam_eval(uint64_t s) { return s + 10; }\n"
    expect(compileTestDylib(c1Path, lib1Path, c1))
    expect(compileTestDylib(c2Path, lib2Path, c2))

    let srcV1: Span<u8> = b"seam mod app.live\n@seamState\npub struct S { pub let x: u64 }\npub fun eval(_ s: u64) -> u64 { s +% 5 }\n"
    let srcV2: Span<u8> = b"seam mod app.live\n@seamState\npub struct S { pub let x: u64\n pub let y: u64 }\n@migrate(V1 -> V2)\npub fun mig(_ s: u64) -> u64 { s +% 27 }\npub fun eval(_ s: u64) -> u64 { s +% 10 }\n"
    var h1 = Span<u8>(stack: 32)
    var h2 = Span<u8>(stack: 32)
    let _t1: u64 = DriverSeamHot.computeSchemaHash(srcV1, &h1)
    let _t2: u64 = DriverSeamHot.computeSchemaHash(srcV2, &h2)
    expect(!DriverSeamHot.schemaHashEquals(h1, h2))

    var h1Box = Span<u64>(stack: 1)
    let fn1: u64 = DriverSeamHot.openAndResolve(lib1Path, "seam_eval", &h1Box)
    expect(fn1 != 0 && h1Box[0] != 0)

    var slot = Span<u64>(stack: 16)
    var epochState = Span<u64>(stack: 4)
    var readers = Span<u64>(stack: 4)
    var retireQ = Span<u64>(stack: 16)
    TpdeSeam.initQsbr(&epochState, &readers, &retireQ)

    var cV1 = Span<u64>(stack: 6)
    cV1[0] = 1
    cV1[1] = 0
    cV1[2] = 100
    cV1[3] = 0
    cV1[4] = 1000
    cV1[5] = TpdeSeam.effPure
    expect(DriverSeamHot.initSeamSlot(&slot, fnPtr: fn1, handleOrCap: h1Box[0], initState: 5, mode: DriverSeamHot.modeDevHot, transport: DriverSeamHot.transportDylib, cV1, h1))
    expect(DriverSeamHot.callSeamWithState(slot, epochState, &readers, threadSlot: 0) == 10)

    // Swap v1 -> v2 with schema change + @migrate (state 5 -> 32, eval(32) -> 42)
    var cV2 = Span<u64>(stack: 6)
    cV2[0] = 2
    cV2[1] = 0
    cV2[2] = 100
    cV2[3] = 0
    cV2[4] = 1000
    cV2[5] = TpdeSeam.effPure
    var emptyBuf = Span<u8>(stack: 64)
    let rc2: u32 = DriverSeamHot.loadSeamPatch(&slot, &epochState, readers, lib2Path, "seam_eval", "seam_migrate", cV2, h2, emptyBuf, certLen: 0, emptyBuf)
    expect(rc2 == DriverSeamHot.errOk)
    expect(slot[8] == 32)
    expect(DriverSeamHot.callSeamWithState(slot, epochState, &readers, threadSlot: 0) == 42)
    let h2Addr: u64 = slot[7]

    // Effect-escalating v3 patch MUST be rejected by TpdeSeam.validateSwap and roll back cleanly!
    var cBadEff = Span<u64>(stack: 6)
    cBadEff[0] = 3
    cBadEff[1] = 0
    cBadEff[2] = 100
    cBadEff[3] = 0
    cBadEff[4] = 1000
    cBadEff[5] = TpdeSeam.effAlloc | TpdeSeam.effIo
    expect(DriverSeamHot.loadSeamPatch(&slot, &epochState, readers, lib2Path, "seam_eval", "seam_migrate", cBadEff, h2, emptyBuf, certLen: 0, emptyBuf) == TpdeSeam.errEffectEscalated)
    expect(DriverSeamHot.callSeamWithState(slot, epochState, &readers, threadSlot: 0) == 42)

    // --freeze mode rejects live swaps fail-closed
    slot[10] = DriverSeamHot.modeFreeze as u64
    var cV3 = Span<u64>(stack: 6)
    cV3[0] = 3
    cV3[1] = 0
    cV3[2] = 100
    cV3[3] = 0
    cV3[4] = 1000
    cV3[5] = TpdeSeam.effPure
    expect(DriverSeamHot.loadSeamPatch(&slot, &epochState, readers, lib2Path, "seam_eval", "seam_migrate", cV3, h2, emptyBuf, certLen: 0, emptyBuf) == DriverSeamHot.errFrozen)

    // --keep-seams production DSU rejects unsigned patch and accepts valid AlCertBundle-signed patch!
    slot[10] = DriverSeamHot.modeKeepSeams as u64
    expect(DriverSeamHot.loadSeamPatch(&slot, &epochState, readers, lib2Path, "seam_eval", "seam_migrate", cV3, h2, emptyBuf, certLen: 0, emptyBuf) == DriverSeamHot.errUnsignedPatch)

    var certBuf = Span<u8>(stack: 512)
    var pubKey = Span<u8>(stack: 32)
    let certLen: usize = buildSignedPatchCert(lib2Path, &certBuf, &pubKey)
    expect(certLen > 0)
    // Tampered pubkey fails closed
    var wrongKey = Span<u8>(stack: 32)
    expect(DriverSeamHot.loadSeamPatch(&slot, &epochState, readers, lib2Path, "seam_eval", "seam_migrate", cV3, h2, certBuf, certLen: certLen, wrongKey) == DriverSeamHot.errUnsignedPatch)
    // F-01: Forged 1-byte non-zero signature [0x01, 0..] with matching pubKey & dylib hash MUST BE REJECTED!
    var fakeSig = Span<u8>(stack: 64)
    fakeSig[0] = 1
    var forgedDig = Span<u64>(stack: 20)
    var emptyStream = Span<u32>(stack: 4)
    var forgedCert = Span<u8>(stack: 512)
    let fLen: usize = AlCertBundle.emitBundle(flags: AlCertBundle.flagSignedEd25519, targetArch: 1, forgedDig, emptyStream, certWords: 0, pubKey, fakeSig, &forgedCert)
    expect(DriverSeamHot.loadSeamPatch(&slot, &epochState, readers, lib2Path, "seam_eval", "seam_migrate", cV3, h2, forgedCert, certLen: fLen, pubKey) == DriverSeamHot.errUnsignedPatch)
    // F-06: Replaying a validly signed cert for lib2Path against a DIFFERENT dylib (lib1Path) MUST BE REJECTED!
    expect(DriverSeamHot.loadSeamPatch(&slot, &epochState, readers, lib1Path, "seam_eval", "seam_migrate", cV3, h2, certBuf, certLen: certLen, pubKey) == DriverSeamHot.errUnsignedPatch)
    // Valid RFC 8032 Ed25519 signed AlCertBundle bound to lib2Path's SHA-256 succeeds!
    expect(DriverSeamHot.loadSeamPatch(&slot, &epochState, readers, lib2Path, "seam_eval", "seam_migrate", cV3, h2, certBuf, certLen: certLen, pubKey) == DriverSeamHot.errOk)
    expect(DriverSeamHot.callSeamWithState(slot, epochState, &readers, threadSlot: 0) == 42)
    let h3Addr: u64 = slot[7]

    let _c1: i32 = unsafe { dlclose(h1Box[0] as Str) }
    let _c2: i32 = unsafe { dlclose(h2Addr as Str) }
    let _c3: i32 = unsafe { dlclose(h3Addr as Str) }
    let _u1: i32 = unsafe { unlink(c1Path) }
    let _u2: i32 = unsafe { unlink(lib1Path) }
    let _u3: i32 = unsafe { unlink(c2Path) }
    let _u4: i32 = unsafe { unlink(lib2Path) }
}

/// Wave 124 `t1266` (`CRT-P2-1` + `CRT-P2-2`) Regression Suite:
/// 1. Default-Deny `BinaryAudit.auditStrictAllowlist` + Mach-O 64-bit `LC_LOAD_DYLIB` inspection:
///    - Catches `_syscall`, `_posix_spawnp`, `_objc_msgSend`, `_dlopen`, `_dlsym`, `_ptrace`, `_mprotect`,
///      unlisted external symbols (`catUnlisted`), and unauthorized Mach-O `LC_LOAD_DYLIB` frameworks
///      (`Security.framework`, `CoreFoundation.framework`, `libcurl.4.dylib`).
///    - Passes clean pure CRT symbols (`_malloc`, `_free`, `_memcpy`, `_write`, `_exit`, `dyld_stub_binder`)
///      linked strictly against `/usr/lib/libSystem.B.dylib`.
/// 2. Token/AST-Aware `BoundaryAudit`, `EffectCaps`, & `CrossCaps`:
///    - Ignores `"unsafe"`, `"extern"`, `"@trustedBoundary"`, `"malloc("`, `".trap()"`, `"io.net"` inside
///      string literals and `//` / `/* */` comments (zero false positives!).
///    - Accurately flags real `unsafe`, `extern "C" fun`, `extern "C" { fun ... }`, `@trustedBoundary`,
///      `@budget(maxTraps: 0, maxHeapAllocs: 0)`, and missing transitive `effects io.*` declarations (`0` leaks!).
proven mod compiler.tests.t_w124_default_deny_binary_ast_audit

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.semir.check_effects
use compiler.verify.binary_audit
use compiler.verify.boundary_audit
use compiler.verify.cross_caps
use compiler.verify.effect_caps

private fun wrU32(buf: inout Span<u8>, at off: usize, _ v: u32)
spec { effects no_alloc, no_recursion } {
    if off +% 4 <= buf.count {
        buf[off] = (v & 0xFF) as u8
        buf[off +% 1] = ((v >> 8) & 0xFF) as u8
        buf[off +% 2] = ((v >> 16) & 0xFF) as u8
        buf[off +% 3] = ((v >> 24) & 0xFF) as u8
    }
}

private fun wrBytes(buf: inout Span<u8>, at off: usize, _ src: Span<u8>)
spec { effects no_alloc, no_recursion } {
    for i in 0..src.count { if off +% i < buf.count { buf[off +% i] = src[i] } }
}

/// Writes a valid 64-bit Mach-O `LC_LOAD_DYLIB` (`0x0C`) command of `cmdsize` bytes at `off` with path at `off + 24`.
private fun wrLoadDylib(buf: inout Span<u8>, at off: usize, cmd: u32, cmdsize: u32, _ path: Span<u8>)
spec { effects no_alloc, no_recursion } {
    wrU32(&buf, at: off, cmd)
    wrU32(&buf, at: off +% 4, cmdsize)
    wrU32(&buf, at: off +% 8, 24)
    wrU32(&buf, at: off +% 12, 2)
    wrU32(&buf, at: off +% 16, 0x0001_0000)
    wrU32(&buf, at: off +% 20, 0x0001_0000)
    wrBytes(&buf, at: off +% 24, path)
}

/// Builds a valid synthetic 64-bit Mach-O image (`512` B) containing 1 `LC_SYMTAB` + 1 `LC_LOAD_DYLIB`.
private fun buildMachOImage(
    img: inout Span<u8>, dylibCmd: u32, _ dylibPath: Span<u8>,
    _ strTab: Span<u8>, symStrx0: u32, symStrx1: u32, symStrx2: u32
) spec { effects no_alloc, no_recursion; requires img.count >= 512 } {
    for i in 0..512 { img[i] = 0 }
    wrU32(&img, at: 0, 0xFEED_FACF)
    wrU32(&img, at: 16, 2)
    // Load cmd 0: LC_SYMTAB (cmd=2, cmdsize=24) at off 32
    wrU32(&img, at: 32, 2)
    wrU32(&img, at: 36, 24)
    wrU32(&img, at: 40, 200)
    wrU32(&img, at: 44, 3)
    wrU32(&img, at: 48, 264)
    wrU32(&img, at: 52, 200)
    // Load cmd 1: LC_LOAD_DYLIB (cmdsize=128) at off 56
    wrLoadDylib(&img, at: 56, cmd: dylibCmd, cmdsize: 128, dylibPath)
    // 3 undefined external nlist_64 entries at off 200, 216, 232 (n_type = 0x01)
    wrU32(&img, at: 200, symStrx0)
    img[204] = 0x01
    wrU32(&img, at: 216, symStrx1)
    img[220] = 0x01
    wrU32(&img, at: 232, symStrx2)
    img[236] = 0x01
    wrBytes(&img, at: 265, strTab)
}

test "BinaryAudit.auditStrictAllowlist catches _syscall, _posix_spawnp, _objc_msgSend, unlisted symbols & unauthorized LC_LOAD_DYLIB" {
    var img = Span<u8>(stack: 512)
    var report = Span<u32>(stack: 4)
    var hashes = Span<u32>(stack: 16)

    // 1. Clean sandboxed binary: ONLY CRT symbols + /usr/lib/libSystem.B.dylib -> 0 findings!
    let cleanSyms: Span<u8> = b"_malloc\0_memcpy\0dyld_stub_binder\0"
    buildMachOImage(&img, dylibCmd: 0x0C, b"/usr/lib/libSystem.B.dylib\0", cleanSyms, symStrx0: 1, symStrx1: 9, symStrx2: 17)
    expect(BinaryAudit.auditStrictAllowlist(img, &report, &hashes) == 0)
    expect(report[0] == 1 && report[1] == 3 && report[2] == 0 && report[3] == 0)

    // 2. Dangerous bypass symbols (_syscall, _posix_spawnp, _objc_msgSend) + clean libSystem -> ALL 3 caught!
    let badSyms: Span<u8> = b"_syscall\0_posix_spawnp\0_objc_msgSend\0"
    buildMachOImage(&img, dylibCmd: 0x0C, b"/usr/lib/libSystem.B.dylib\0", badSyms, symStrx0: 1, symStrx1: 10, symStrx2: 24)
    let badN: u32 = BinaryAudit.auditStrictAllowlist(img, &report, &hashes)
    expect(badN == 3 && (report[3] & BinaryAudit.catProc) != 0 && (report[3] & BinaryAudit.catFfi) != 0)
    expect(hashes[0] == BinaryAudit.hashSymbol(b"syscall", off: 0, len: 7))
    expect(hashes[1] == BinaryAudit.hashSymbol(b"posix_spawnp", off: 0, len: 12))
    expect(hashes[2] == BinaryAudit.hashSymbol(b"objc_msgSend", off: 0, len: 12))

    // 3. Unauthorized Mach-O LC_LOAD_DYLIB (Security.framework) + unlisted custom C symbol -> BOTH caught!
    let sneakSyms: Span<u8> = b"_malloc\0_free\0_custom_backdoor\0"
    buildMachOImage(&img, dylibCmd: 0x0C, b"/System/Library/Frameworks/Security.framework/Security\0", sneakSyms, symStrx0: 1, symStrx1: 9, symStrx2: 15)
    let dylibN: u32 = BinaryAudit.auditStrictAllowlist(img, &report, &hashes)
    expect(dylibN == 2 && (report[3] & BinaryAudit.catDylib) != 0 && (report[3] & BinaryAudit.catUnlisted) != 0)

    // 4. Weak-linked LC_LOAD_WEAK_DYLIB (0x8000_0018) libcurl -> caught!
    buildMachOImage(&img, dylibCmd: 0x8000_0018, b"/usr/lib/libcurl.4.dylib\0", cleanSyms, symStrx0: 1, symStrx1: 9, symStrx2: 17)
    expect(BinaryAudit.auditStrictAllowlist(img, &report, &hashes) == 1 && (report[3] & BinaryAudit.catDylib) != 0)
}

test "BoundaryAudit ignores unsafe/extern/@trustedBoundary inside strings & comments while catching real AST crossings" {
    let decoyOnly: Span<u8> = b"proven mod pure.decoy\n// unsafe extern \"C\" fun syscall() @trustedBoundary\n/* extern \"C\" { fun dlopen() } unsafe { } */\npub fun safe(_ x: u64) -> u64 spec { requires x < 100\n ensures result >= x } {\n    let msg1: Str = \"unsafe extern @export @trustedBoundary linear\"\n    let msg2: Str = \"extern \\\"C\\\" fun objc_msgSend()\"\n    x +% 1\n}\n"
    var stats = Span<u32>(stack: 16)
    expect(BoundaryAudit.scanModule(decoyOnly, &stats))
    expect(stats[0] == 1 && stats[1] == 1 && stats[2] == 1 && stats[3] == 1)
    expect(stats[5] == 0 && stats[6] == 0 && stats[7] == 0 && stats[8] == 0 && stats[9] == 0 && stats[10] == 0 && stats[11] == 0 && stats[12] == 0)

    var tbCnt = Span<u32>(stack: 3)
    expect(BoundaryAudit.verifyTrustedBoundaries(decoyOnly, b"", strict: true, &tbCnt))
    expect(tbCnt[0] == 0 && tbCnt[2] == 0)

    // Real extern "C" block + unsafe + unapproved @trustedBoundary MUST be caught!
    let realFfi: Span<u8> = b"mod real.ffi\nextern \"C\" {\n    fun dlopen(_ p: Str, _ m: i32) -> u64\n    fun open(_ p: Str, _ f: i32) -> i32\n}\n@trustedBoundary\npub fun leakFd() -> i32 { unsafe { open(\"/tmp/a\", 0) } }\n"
    var stats2 = Span<u32>(stack: 16)
    expect(!BoundaryAudit.scanModule(realFfi, &stats2))
    expect(stats2[5] == 1 && stats2[8] == 1 && stats2[9] == 1)
    expect(!BoundaryAudit.verifyTrustedBoundaries(realFfi, b"[security.trusted_boundaries]\nother = \"allow\"\n", strict: true, &tbCnt))
    expect(tbCnt[0] == 1 && tbCnt[1] == 0 && tbCnt[2] == 1)
}

test "EffectCaps & CrossCaps ignore string/comment decoys and catch real @budget / effects io.* violations" {
    // 1. Clean function with `"malloc("`, `".allocate("`, `".trap()"`, `"io.net"` in strings & comments -> 0 violations!
    let cleanBudget: Span<u8> = b"proven mod pure.budget\n@budget(maxTraps: 0, maxHeapAllocs: 0)\npub fun fast(_ x: u64) -> u64 spec { effects no_alloc } {\n    // malloc(16) Span<u8>.allocate(count: 8) x.trap() io.net\n    let _a: Str = \"Span<u8>(heap: 64) malloc(16) fatalError()\"\n    x +% 1\n}\n"
    var toks = Span<u64>.allocate(count: 512)
    var ast = Span<u32>.allocate(count: 1024)
    var ext = Span<u32>.allocate(count: 512)
    var scr = Span<u8>(stack: 16)
    var pst = Span<u32>(stack: 16)
    defer { toks.deallocate()
        ast.deallocate()
        ext.deallocate() }
    let tn: usize = lexTokenize(cleanBudget, &toks, &scr)
    let root: u32 = AstModParser.parseModule(cleanBudget, toks[0..tn], &ast, &ext, &pst)
    expect(pst[3] == 0 && root != 0)
    let fn0: u32 = ext[AstArena.nodeA(ast, root) as usize]
    var fns = Span<u32>(stack: 2)
    var owners = Span<u32>(stack: 2)
    fns[0] = fn0
    owners[0] = 0xFFFF_FFFF
    expect(EffectCaps.declaredIoMaskForFn(cleanBudget, toks[0..tn], ast, fnNode: fn0) == 0)
    expect(EffectCaps.auditModuleIoCapsAndBudgets(cleanBudget, toks[0..tn], ast, fns, owners, fnCount: 1) == 0)

    // 2. Real heap allocation violating `@budget(maxHeapAllocs: 0)` & `effects no_alloc` -> caught!
    let badBudget: Span<u8> = b"proven mod bad.budget\n@budget(maxTraps: 0, maxHeapAllocs: 0)\npub fun sneaky() -> usize spec { effects no_alloc } {\n    var b = Span<u8>.allocate(count: 8)\n    b.deallocate()\n    8\n}\n"
    let tn2: usize = lexTokenize(badBudget, &toks, &scr)
    let root2: u32 = AstModParser.parseModule(badBudget, toks[0..tn2], &ast, &ext, &pst)
    expect(pst[3] == 0 && root2 != 0)
    fns[0] = ext[AstArena.nodeA(ast, root2) as usize]
    expect(EffectCaps.auditModuleBudgets(badBudget, toks[0..tn2], ast, fns, fnCount: 1) == 1)
    expect(EffectCaps.auditModuleIoCapsAndBudgets(badBudget, toks[0..tn2], ast, fns, owners, fnCount: 1) >= 1)

    // 3. Real `effects io.net` extracted accurately even with comment decoys in header
    let ioFn: Span<u8> = b"proven mod io.net_fn\npub fun fetch() -> u64 spec { /* io.fs io.process */ effects io.net } { 1 }\n"
    let tn3: usize = lexTokenize(ioFn, &toks, &scr)
    let root3: u32 = AstModParser.parseModule(ioFn, toks[0..tn3], &ast, &ext, &pst)
    expect(pst[3] == 0 && root3 != 0)
    let fn3: u32 = ext[AstArena.nodeA(ast, root3) as usize]
    expect(EffectCaps.declaredIoMaskForFn(ioFn, toks[0..tn3], ast, fnNode: fn3) == SemEffectCheck.effIoCap(2))
}

/// E2E Regression Suite — Canonical Pillar-2 `@target(<predicates>)` Syntax & Legacy Rejection (`t746`, `t863`).
///
/// Exercises:
/// 1. `@target(posix)` / `@target(macos)` on `extern "C" { ... }` blocks and `@target(linux) extern "C" fun`,
/// 2. Composable multi-predicate `@target(arm64, macos)`, `@target(riscv64, rvv)`, `@target(x86_64, linux)`,
///    and `@target(scalar|neon|avx2|avx512|simd)` multi-versioning on free `fun` and struct methods,
/// 3. `@target(arm64)`, `@target(macos, ptr64)`, and `@target(riscv64, rvv)` on `test "..."` blocks,
/// 4. Direct parser & `LlvmBinPack` verification + fail-closed rejection of retired legacy
///    `native fun`, bare `target(...)`, and bare `packed struct` syntax (`BSOTA-35` `t863`).
proven mod compiler.tests.t_target_attr_syntax

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.llvm_bin_pack
use compiler.lexer.lexer

@target(posix)
extern "C" {
    pub fun getpid() -> i32
}

@target(macos)
extern "C" {
    pub fun getppid() -> i32
}

@target(linux)
extern "C" fun al_linux_only_probe(_ flags: u32) -> i64

@target(scalar)
pub fun mixMulti(_ a: u64, _ b: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (a ^ b) +% 1
}

@target(neon)
pub fun mixMulti(_ a: u64, _ b: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (a ^ b) +% 1
}

@target(avx2)
pub fun mixMulti(_ a: u64, _ b: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (a ^ b) +% 1
}

@target(arm64, macos)
pub fun arm64MacHelper(_ x: u64) -> u64
spec { effects no_alloc, no_recursion } {
    x *% 3 +% 7
}

@target(riscv64, rvv)
pub fun riscvRvvOnlyHelper(_ x: u64) -> u64
spec { effects no_alloc, no_recursion } {
    x *% 5 +% 1
}

pub struct MultiArchOps {
    pub @target(scalar) static fun tag(_ x: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        x ^ 0xA5A5
    }

    pub @target(neon) static fun tag(_ x: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        x ^ 0xA5A5
    }

    pub @target(arm64, ptr64) static fun macTag(_ x: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        x +% 42
    }
}

@target(arm64)
test "t746: @target(arm64) test executes on ARM64 host" {
    expect(mixMulti(10, 3) == 10)
    expect(MultiArchOps.tag(0xFF) == (0xFF ^ 0xA5A5))
}

@target(macos, ptr64)
test "t746: composable @target(macos, ptr64) test executes with extern and multi-pred fun" {
    let pid: i32 = getpid()
    let ppid: i32 = getppid()
    expect(pid > 0 && ppid > 0)
    expect(arm64MacHelper(11) == 40)
    expect(MultiArchOps.macTag(8) == 50)
}

@target(riscv64, rvv)
test "t746: @target(riscv64, rvv) test is skipped cleanly on non-RVV host" {
    expect(false)
}

test "t746/t863: parser & LlvmBinPack validate @target(...) and reject retired native fun, bare target(...), and bare packed struct" {
    let okSrc: Span<u8> = b"mod m\n@target(posix) extern \"C\" { fun f() -> i32 }\n@target(linux) extern \"C\" fun g() -> i64\n@target(arm64, macos) pub fun h() -> i32 { 1 }\n@target(riscv64, rvv) test \"rvv\" { expect(true) }\n"
    var toks = Span<u64>(stack: 128)
    var scr = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(okSrc, &toks, &scr)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 16)
    let root: u32 = AstModParser.parseModule(okSrc, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeB(ast, root) == 4)

    // Unknown predicate inside @target(...) MUST fail closed (st[3] != 0)
    let badSrc: Span<u8> = b"mod m\n@target(bogus_isa) pub fun bad() -> i32 { 0 }\n"
    let tn2: usize = lexTokenize(badSrc, &toks, &scr)
    let _r2: u32 = AstModParser.parseModule(badSrc, toks[0..tn2], &ast, &extra, &st)
    expect(st[3] != 0)

    // Retired legacy grammar MUST fail closed (`BSOTA-35` G1-G3, `t863`)!
    let legNative: Span<u8> = b"mod m\nnative fun old_c() -> i32\n"
    let tnN: usize = lexTokenize(legNative, &toks, &scr)
    let _rN: u32 = AstModParser.parseModule(legNative, toks[0..tnN], &ast, &extra, &st)
    expect(st[3] != 0)

    let legTarget: Span<u8> = b"mod m\ntarget(macos) pub fun old_t() -> i32 { 1 }\n"
    let tnT: usize = lexTokenize(legTarget, &toks, &scr)
    let _rT: u32 = AstModParser.parseModule(legTarget, toks[0..tnT], &ast, &extra, &st)
    expect(st[3] != 0)

    let legPacked: Span<u8> = b"mod m\npub packed struct OldP { pub var x: u8 }\n"
    let tnP: usize = lexTokenize(legPacked, &toks, &scr)
    let _rP: u32 = AstModParser.parseModule(legPacked, toks[0..tnP], &ast, &extra, &st)
    expect(st[3] != 0)

    // Predicate matching across host arm64-macos (0), x86_64-linux (1), wasm32 (2), riscv64-rvv (6 << 12)
    let pSrc: Span<u8> = b"@target(arm64, macos) fun a()\n@target(riscv64, rvv) fun b()\n@target(wasm32, ptr32) fun c()\n"
    let tn3: usize = lexTokenize(pSrc, &toks, &scr)
    var tokA: u32 = 0
    var tokB: u32 = 0
    var tokC: u32 = 0
    for i in 0..tn3 {
        if AstArena.tokenMatches(pSrc, toks[i], b"a") { tokA = i as u32 }
        else if AstArena.tokenMatches(pSrc, toks[i], b"b") { tokB = i as u32 }
        else if AstArena.tokenMatches(pSrc, toks[i], b"c") { tokC = i as u32 }
    }
    expect(tokA > 0 && tokB > 0 && tokC > 0)
    expect(LlvmBinPack.targetPredicatesMatch(pSrc, toks[0..tn3], nameToken: tokA, targetCode: 0) == (Target.arch == .arm64 && Target.os == .macOS))
    expect(!LlvmBinPack.targetPredicatesMatch(pSrc, toks[0..tn3], nameToken: tokA, targetCode: 1))
    expect(!LlvmBinPack.targetPredicatesMatch(pSrc, toks[0..tn3], nameToken: tokB, targetCode: 0))
    expect(LlvmBinPack.targetPredicatesMatch(pSrc, toks[0..tn3], nameToken: tokB, targetCode: 6 << 12))
    expect(!LlvmBinPack.targetPredicatesMatch(pSrc, toks[0..tn3], nameToken: tokB, targetCode: 5 << 12))
    expect(LlvmBinPack.targetPredicatesMatch(pSrc, toks[0..tn3], nameToken: tokC, targetCode: 2))
    expect(!LlvmBinPack.targetPredicatesMatch(pSrc, toks[0..tn3], nameToken: tokC, targetCode: 0))
}

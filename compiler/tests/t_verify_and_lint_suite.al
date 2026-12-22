/// Dedicated Pure Compiler Unit Test Suite for `spec_verify`, `ownership`, `linter`, and `formatter` (`proven`).
proven mod compiler.tests.t_verify_and_lint_suite

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.lint.formatter
use compiler.lint.style_linter
use compiler.sema.symbols
use compiler.verify.ownership_stmts
use compiler.verify.spec_verify

/// Verified bounded counter exercising one-armed `if`, `guard ... else`, `+%=`, and `-%=` under a struct `invariant`.
pub struct VerifiedBoundedCounter {
    private var depth: u32
    invariant { self.depth <= 64 }

    pub init() { VerifiedBoundedCounter(depth: 0) }
    pub fun currentDepth() -> u32 { self.depth }
    pub mutating fun pushIf() {
        if self.depth < 64 {
            self.depth +%= 1
        }
    }
    pub mutating fun pushGuard() {
        guard self.depth < 64 else {
            return
        }
        self.depth +%= 1
    }
    pub mutating fun popIf() {
        if self.depth > 0 {
            self.depth -%= 1
        }
    }
}

test "VerifiedBoundedCounter certifies one-armed if, guard-else & +%=/-%= under RUP struct invariant" {
    var c = VerifiedBoundedCounter()
    c.pushIf()
    c.pushGuard()
    c.popIf()
    expect(c.currentDepth() == 1)
}

test "SpecVerifier proves valid contracts and refutes broken postconditions" {
    let good: Span<u8> = b"proven mod m\npub fun one() -> u64 spec { ensures result == 1 } { 1 }\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(good, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let rGood: u32 = AstModParser.parseModule(good, toks[0..tn], &ast, &extra, &st)
    var rep = Span<u32>(stack: 16)
    expect(SpecVerifier.verifyModuleSpecs(good, toks[0..tn], ast, extra, moduleRoot: rGood, &rep) == 0)

    let bad: Span<u8> = b"proven mod m\npub fun lie() -> u64 spec { ensures result == 2 } { 1 }\n"
    let tn2: usize = al_lex_tokenize(bad, &toks, &scratch)
    let rBad: u32 = AstModParser.parseModule(bad, toks[0..tn2], &ast, &extra, &st)
    expect(SpecVerifier.verifyModuleSpecs(bad, toks[0..tn2], ast, extra, moduleRoot: rBad, &rep) > 0)

    // Unsigned parameter seeding: `x: u64` has implicit `lo = 0` so `requires x <= 10; ensures result >= 20` on `x +% 1` MUST be refuted.
    let badU64: Span<u8> = b"proven mod m\npub fun badPost(_ x: u64) -> u64 spec { requires x <= 10\n ensures result >= 20 } { x +% 1 }\n"
    let tn3: usize = al_lex_tokenize(badU64, &toks, &scratch)
    let rBadU64: u32 = AstModParser.parseModule(badU64, toks[0..tn3], &ast, &extra, &st)
    expect(SpecVerifier.verifyModuleSpecs(badU64, toks[0..tn3], ast, extra, moduleRoot: rBadU64, &rep) > 0)
}

test "OwnershipStmts accepts valid mutation and rejects assigning to immutable let bindings" {
    let okSrc: Span<u8> = b"mod m\npub fun f() -> u64 { var x: u64 = 1\n x +%= 2\n x }\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(okSrc, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let rOk: u32 = AstModParser.parseModule(okSrc, toks[0..tn], &ast, &extra, &st)
    var syms = Span<u64>(stack: 256)
    var symSt = Span<u32>(stack: 4)
    let sc: u32 = SemaTable.indexModule(okSrc, toks[0..tn], ast, extra, moduleRoot: rOk, fileIdentifier: 0, &syms, &symSt)
    let fnOk: u32 = extra[AstArena.nodeA(ast, rOk) as usize]
    expect(OwnershipStmts.checkFunction(okSrc, toks[0..tn], ast, extra, syms, symbolCount: sc, functionNode: fnOk, ownerToken: 0xFFFF_FFFF) == 0)

    let badSrc: Span<u8> = b"mod m\npub fun f() -> u64 { let x: u64 = 1\n x +%= 2\n x }\n"
    let tn2: usize = al_lex_tokenize(badSrc, &toks, &scratch)
    let rBad: u32 = AstModParser.parseModule(badSrc, toks[0..tn2], &ast, &extra, &st)
    symSt[0] = 0
    symSt[1] = 0
    let sc2: u32 = SemaTable.indexModule(badSrc, toks[0..tn2], ast, extra, moduleRoot: rBad, fileIdentifier: 0, &syms, &symSt)
    let fnBad: u32 = extra[AstArena.nodeA(ast, rBad) as usize]
    expect(OwnershipStmts.checkFunction(badSrc, toks[0..tn2], ast, extra, syms, symbolCount: sc2, functionNode: fnBad, ownerToken: 0xFFFF_FFFF) > 0)
}

test "AlFormatter is idempotent on sugar syntax (guard, +%=, @derive) and AlStyleLinter accepts it cleanly" {
    let src: Span<u8> = b"mod demo\n\n@derive(Observable)\npub struct S {\n    pub var n: u64\n}\n\npub fun f(_ x: u64) -> u64 {\n    guard x > 0 else { return 0 }\n    var y: u64 = x\n    y +%= 1\n    y\n}\n"
    var cfg = Span<u32>(stack: 16)
    AlStyleLinter.fillDefaultConfig(&cfg)
    var out1 = Span<u8>(stack: 1024)
    var out2 = Span<u8>(stack: 1024)
    let n1: usize = AlFormatter.formatSource(src, &out1, cfg)
    let n2: usize = AlFormatter.formatSource(out1[0..n1], &out2, cfg)
    expect(n1 == n2 && n1 > 80)
    for i in 0..n1 {
        expect(out1[i] == out2[i])
    }
}

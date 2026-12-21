/// Self-hosted AX-3 relational protocol axiom verifier test suite (positive + adversarial refutations).
mod compiler.verify.axiom_tests

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.axiom_law
use compiler.verify.axiom_verify

/// Parses a helper module whose last function `law(params) -> bool` holds the axiom predicate (and optional
/// `guard(params) -> bool` holds the `where` precondition) and runs `AxiomVerifier.verifyAxiomLaw`.
pub struct AxiomTestHarness {
    private static fun extractTailExpr(_ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> u32 {
        let blk: u32 = AstArena.nodeB(ast, fnNode)
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return 0
        }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let n: usize = AstArena.nodeB(ast, blk) as usize
        if n == 0 || off +% (n -% 1) >= extra.count {
            return 0
        }
        let last: u32 = extra[off +% (n -% 1)]
        let lk: u32 = AstArena.nodeKind(ast, last)
        (lk == AstKind.returnStatement() || lk == AstKind.expressionStatement()) ? AstArena.nodeA(ast, last) : last
    }

    pub static fun run(_ bytes: Span<u8>, hasGuard: bool, rep: inout Span<u32>) -> u32 {
        if bytes.count > 1_000_000 {
            return 998
        }
        var toks: Span<u64> = Span<u64>(stack: 512)
        var scratch: Span<u8> = Span<u8>(stack: 16)
        let _tn: usize = al_lex_tokenize(bytes, &toks, &scratch)
        var ast: Span<u32> = Span<u32>(stack: 1024)
        var extra: Span<u32> = Span<u32>(stack: 512)
        var st: Span<u32> = Span<u32>(stack: 8)
        let root: u32 = AstModParser.parseModule(bytes, toks, &ast, &extra, &st)
        if st[3] != 0 || root == 0 {
            return 999
        }
        let dOff: usize = AstArena.nodeA(ast, root) as usize
        let dCnt: usize = AstArena.nodeB(ast, root) as usize
        if dCnt == 0 {
            return 997
        }
        let lawFn: u32 = extra[dOff +% (dCnt -% 1)]
        let guardFn: u32 = (hasGuard && dCnt >= 2) ? extra[dOff +% (dCnt -% 2)] : 0
        let meta: usize = AstArena.nodeA(ast, lawFn) as usize
        let pOff: usize = extra[meta] as usize
        let pCnt: usize = extra[meta +% 1] as usize
        var pHashes: Span<u32> = Span<u32>(stack: 4)
        for i in 0..pCnt {
            if i < 4 && pOff +% i < extra.count {
                pHashes[i] = AxiomVerifier.hashTok(bytes, toks, AstArena.nodeToken(ast, extra[pOff +% i]))
            }
        }
        let preN: u32 = guardFn != 0 ? AxiomTestHarness.extractTailExpr(ast, extra, fnNode: guardFn) : 0
        let predN: u32 = AxiomTestHarness.extractTailExpr(ast, extra, fnNode: lawFn)
        AxiomLawVerifier.verifyAxiomLaw(bytes, toks, ast, extra, moduleRoot: root, pHashes, pCnt: pCnt, preNode: preN, predNode: predN, &rep)
    }
}

test "AX-3 self-host: reflexivity, symmetry, transitivity, commutativity, associativity & hash consistency hold on the boundary grid" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let okRefl: u32 = AxiomTestHarness.run(
        b"mod t\nfun eq(_ x: u64, _ y: u64) -> bool { x == y }\nfun law(_ a: u64) -> bool { eq(a, a) }\n",
        hasGuard: false, &rep
    )
    let okSym: u32 = AxiomTestHarness.run(
        b"mod t\nfun eq(_ x: u64, _ y: u64) -> bool { x == y }\nfun law(_ a: u64, _ b: u64) -> bool { eq(a, b) == eq(b, a) }\n",
        hasGuard: false, &rep
    )
    let okTrans: u32 = AxiomTestHarness.run(
        b"mod t\nfun eq(_ x: u64, _ y: u64) -> bool { x == y }\nfun guard(_ a: u64, _ b: u64, _ c: u64) -> bool { eq(a, b) && eq(b, c) }\nfun law(_ a: u64, _ b: u64, _ c: u64) -> bool { eq(a, c) }\n",
        hasGuard: true, &rep
    )
    let okComm: u32 = AxiomTestHarness.run(
        b"mod t\nfun add(_ x: u64, _ y: u64) -> u64 { x +% y }\nfun law(_ a: u64, _ b: u64) -> bool { add(a, b) == add(b, a) }\n",
        hasGuard: false, &rep
    )
    let okAssoc: u32 = AxiomTestHarness.run(
        b"mod t\nfun add(_ x: u64, _ y: u64) -> u64 { x +% y }\nfun law(_ a: u64, _ b: u64, _ c: u64) -> bool { add(add(a, b), c) == add(a, add(b, c)) }\n",
        hasGuard: false, &rep
    )
    let okHash: u32 = AxiomTestHarness.run(
        b"mod t\nfun eq(_ x: u64, _ y: u64) -> bool { (x & 7) == (y & 7) }\nfun hash(_ x: u64) -> u64 { (x & 7) ^ 5 }\nfun guard(_ a: u64, _ b: u64) -> bool { eq(a, b) }\nfun law(_ a: u64, _ b: u64) -> bool { hash(a) == hash(b) }\n",
        hasGuard: true, &rep
    )
    expect(okRefl == 0)
    expect(okSym == 0)
    expect(okTrans == 0)
    expect(okComm == 0)
    expect(okAssoc == 0)
    expect(okHash == 0)
    expect(rep[4] == 6)
}

test "AX-3 self-host: broken symmetry, broken commutativity, broken associativity & broken hash consistency refuted" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let badSym: u32 = AxiomTestHarness.run(
        b"mod t\nfun eq(_ x: u64, _ y: u64) -> bool { x <= y }\nfun law(_ a: u64, _ b: u64) -> bool { eq(a, b) == eq(b, a) }\n",
        hasGuard: false, &rep
    )
    let badComm: u32 = AxiomTestHarness.run(
        b"mod t\nfun sub(_ x: u64, _ y: u64) -> u64 { x -% y }\nfun law(_ a: u64, _ b: u64) -> bool { sub(a, b) == sub(b, a) }\n",
        hasGuard: false, &rep
    )
    let badAssoc: u32 = AxiomTestHarness.run(
        b"mod t\nfun sub(_ x: u64, _ y: u64) -> u64 { x -% y }\nfun law(_ a: u64, _ b: u64, _ c: u64) -> bool { sub(sub(a, b), c) == sub(a, sub(b, c)) }\n",
        hasGuard: false, &rep
    )
    let badHash: u32 = AxiomTestHarness.run(
        b"mod t\nfun eq(_ x: u64, _ y: u64) -> bool { (x & 7) == (y & 7) }\nfun hash(_ x: u64) -> u64 { x }\nfun guard(_ a: u64, _ b: u64) -> bool { eq(a, b) }\nfun law(_ a: u64, _ b: u64) -> bool { hash(a) == hash(b) }\n",
        hasGuard: true, &rep
    )
    expect(badSym > 0)
    expect(badComm > 0)
    expect(badAssoc > 0)
    expect(badHash > 0)
    expect(rep[4] == 0)
}

test "AX-3 self-host R1 & purity: vacuous precondition & impure mut/try expressions are rejected" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let badVac: u32 = AxiomTestHarness.run(
        b"mod t\nfun guard(_ a: i64) -> bool { a < 5 && a > 10 }\nfun law(_ a: i64) -> bool { a == 999 }\n",
        hasGuard: true, &rep
    )
    let badTry: u32 = AxiomTestHarness.run(
        b"mod t\nfun f(_ a: u64) -> u64 { a }\nfun law(_ a: u64) -> bool { (try f(a)) == a }\n",
        hasGuard: false, &rep
    )
    let badMut: u32 = AxiomTestHarness.run(
        b"mod t\nfun f(mut a: u64) -> u64 { a }\nfun law(_ a: u64) -> bool { f(mut a) == a }\n",
        hasGuard: false, &rep
    )
    expect(badVac > 0)
    expect(badTry > 0)
    expect(badMut > 0)
    expect(rep[4] == 0)
}

/// Failure-Path Per-Call / Per-Statement `E0100` Diagnostic Locator (`proven mod`).
///
/// Walks a failing function's AST statements and call expressions (only when `al check` / `al verify`
/// already reported errors) so `DriverDiag` emits pinpoint `file:line:col` + source snippet carets
/// for every offending call site instead of a single line-1 module summary.
proven mod compiler.verify.checker_diag

use compiler.abi.wire
use compiler.ast.arena
use compiler.parser.cursor
use compiler.verify.checker_walk

/// Collects exact offending token indices for call/range/effect errors inside one function.
/// `out[0]` stores the emitted token count and `out[1..]` holds the offending token indices.
pub struct CheckerDiag {
    private static fun pushTok(tok: u32, out: inout Span<u32>) {
        if out.count < 2 { return }
        let n = out[0] as usize
        if n +% 1 >= out.count { return }
        if n > 0 && out[n] == tok { return }
        out[n +% 1] = tok
        out[0] = (n +% 1) as u32
    }

    private static fun seedParams(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, loc: inout Span<u32>
    ) {
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 >= extra.count || loc.count < 130 { return }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        var lk: Span<u32> = loc[0..64]
        var lo: Span<u32> = loc[64..128]
        var lc: Span<u32> = loc[128..130]
        for i in 0..pCnt {
            if pOff +% i < extra.count {
                let pn: u32 = extra[pOff +% i]
                SelfHostCheckWalk.recordLocalOwner(src, tokens, ast, nameTok: AstArena.nodeToken(ast, pn), typeNode: AstArena.nodeA(ast, pn), initNode: 0, &lk, &lo, &lc)
            }
        }
    }

    private static fun initRep(_ cfg: Span<u32>, outRep: inout Span<u32>) {
        outRep[5] = cfg[2]
        outRep[6] = cfg[3]
        outRep[7] = cfg[1]
    }

    private static fun walkExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ loc: Span<u32>, _ cfg: Span<u32>, expr: u32, depth: u32, out: inout Span<u32>
    ) {
        if expr == 0 || depth > 24 || (out[0] as usize) +% 1 >= out.count { return }
        let ek: u32 = AstArena.nodeKind(ast, expr)
        if ek == AstKind.call() {
            var cRep = Span<u32>(stack: 12)
            CheckerDiag.initRep(cfg, &cRep)
            SelfHostCheckWalk.checkCallNode(src, tokens, ast, extra, syms, symbolCount: cfg[0], loc[0..64], loc[64..128], lcnt: loc[128] as usize, node: expr, &cRep)
            if cRep[2] > 0 {
                let tok: u32 = cRep[9] != 0 ? cRep[8] : AstArena.nodeToken(ast, AstArena.nodeA(ast, expr))
                CheckerDiag.pushTok(tok: tok, &out)
            }
            let aOff = AstArena.nodeB(ast, expr) as usize
            let aCnt = AstArena.nodeAux(ast, expr) as usize
            for i in 0..aCnt {
                if aOff +% i >= extra.count { break }
                let aw: u32 = extra[aOff +% i]
                let ae: u32 = AstArena.nodeKind(ast, aw) == AstKind.callArgument() ? AstArena.nodeA(ast, aw) : aw
                CheckerDiag.walkExpr(src, tokens, ast, extra, syms, loc, cfg, expr: ae, depth: depth +% 1, &out)
            }
            return
        }
        CheckerDiag.walkExpr(src, tokens, ast, extra, syms, loc, cfg, expr: AstArena.nodeA(ast, expr), depth: depth +% 1, &out)
        CheckerDiag.walkExpr(src, tokens, ast, extra, syms, loc, cfg, expr: AstArena.nodeB(ast, expr), depth: depth +% 1, &out)
    }

    private static fun isLoopStmt(_ sk: u32) -> bool {
        sk == AstKind.forRange() || sk == AstKind.forCondition() || sk == AstKind.forIn()
    }

    private static fun walkStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        loc: inout Span<u32>, _ cfg: Span<u32>, stmt: u32, depth: u32, out: inout Span<u32>
    ) {
        if stmt == 0 || depth > 16 || (out[0] as usize) +% 1 >= out.count { return }
        let sk: u32 = AstArena.nodeKind(ast, stmt)
        if sk == AstKind.block() {
            CheckerDiag.walkBlock(src, tokens, ast, extra, syms, &loc, cfg, blk: stmt, depth: depth +% 1, &out)
            return
        }
        if sk == AstKind.ifStatement() {
            let bOff = AstArena.nodeB(ast, stmt) as usize
            CheckerDiag.walkExpr(src, tokens, ast, extra, syms, loc, cfg, expr: AstArena.nodeA(ast, stmt), depth: 0, &out)
            if bOff < extra.count { CheckerDiag.walkStmt(src, tokens, ast, extra, syms, &loc, cfg, stmt: extra[bOff], depth: depth +% 1, &out) }
            if bOff +% 1 < extra.count { CheckerDiag.walkStmt(src, tokens, ast, extra, syms, &loc, cfg, stmt: extra[bOff +% 1], depth: depth +% 1, &out) }
            return
        }
        if CheckerDiag.isLoopStmt(sk) {
            CheckerDiag.walkBlock(src, tokens, ast, extra, syms, &loc, cfg, blk: AstArena.nodeB(ast, stmt), depth: depth +% 1, &out)
            return
        }
        var sRep = Span<u32>(stack: 12)
        CheckerDiag.initRep(cfg, &sRep)
        var lk: Span<u32> = loc[0..64]
        var lo: Span<u32> = loc[64..128]
        var lc: Span<u32> = loc[128..130]
        SelfHostCheckWalk.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: cfg[0], &lk, &lo, &lc, stmt: stmt, depth: 0, &sRep)
        if sRep[2] > 0 {
            let before: u32 = out[0]
            CheckerDiag.walkExpr(src, tokens, ast, extra, syms, loc, cfg, expr: AstArena.nodeA(ast, stmt), depth: 0, &out)
            CheckerDiag.walkExpr(src, tokens, ast, extra, syms, loc, cfg, expr: AstArena.nodeB(ast, stmt), depth: 0, &out)
            if out[0] == before {
                CheckerDiag.pushTok(tok: sRep[9] != 0 ? sRep[8] : AstArena.nodeToken(ast, stmt), &out)
            }
        }
    }

    private static fun walkBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        loc: inout Span<u32>, _ cfg: Span<u32>, blk: u32, depth: u32, out: inout Span<u32>
    ) {
        if blk == 0 || depth > 16 || (out[0] as usize) +% 1 >= out.count { return }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count || (out[0] as usize) +% 1 >= out.count { break }
            CheckerDiag.walkStmt(src, tokens, ast, extra, syms, &loc, cfg, stmt: extra[off +% i], depth: depth +% 1, &out)
        }
    }

    /// Collects offending call/statement token indices inside `functionNode` into `out[1..]` (`out[0]` = count).
    pub static fun collectFunctionErrTokens(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, fIdx: u32, functionNode: u32, out: inout Span<u32>
    ) -> usize {
        if out.count < 2 { return 0 }
        out[0] = 0
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body == 0 { return 0 }
        var cfg = Span<u32>(stack: 6)
        cfg[0] = symbolCount
        cfg[1] = fIdx
        cfg[2] = tokens.count > 0 && AstArena.tokenIsWord(src, tokens[0], 0x6E65766F7270, len: 6) ? 2 : 0
        let fnAux: u32 = AstArena.nodeAux(ast, functionNode)
        cfg[3] = ((fnAux & Wire.funDivFlag()) != 0 ? 1 : 0) | ((fnAux & 256) != 0 ? 2 : 0)
        var loc = Span<u32>(stack: 130)
        CheckerDiag.seedParams(src, tokens, ast, extra, functionNode: functionNode, &loc)
        CheckerDiag.walkBlock(src, tokens, ast, extra, syms, &loc, cfg, blk: body, depth: 0, &out)
        out[0] as usize
    }
}

test "CheckerDiag returns 0 error tokens for an empty function" {
    let src: Span<u8> = "fun f() {}"
    var toks = Span<u64>(stack: 4)
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 4)
    var syms = Span<u64>(stack: 8)
    var out = Span<u32>(stack: 6)
    expect(CheckerDiag.collectFunctionErrTokens(src, toks, ast, extra, syms, symbolCount: 0, fIdx: 0, functionNode: 0, &out) == 0)
}

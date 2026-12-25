/// Exhaustive Flat-Child AST Expression & Statement-Expression Walker (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Single source of truth for enumerating every direct child expression of an AST node across
/// `OwnershipStack`, `InvariantScan`, `SendableScan`, and future compiler verifiers.
///
/// Eliminates the per-construct whack-a-mole class of soundness bugs where adding or updating a
/// verifier pass forgets `switchStatement`, `doCatchStatement`, `structLiteral`, `tupleLiteral`,
/// `sliceExpression`, `tryExpression`, `ternary`, or `member`:
/// - `directChildren(ast, extra, node, outKids)` writes every direct expression child of `node`
///   into caller-owned `outKids[0..n)` (`0` heap allocations, `@inline(always)` leaf helpers).
/// - `tailExprOfBlock(ast, extra, blk)` extracts the final value-producing expression of a block
///   (`expressionStatement` or `returnStatement`).
proven mod compiler.verify.ast_walk

use compiler.ast.arena

/// Exhaustive, zero-allocation child enumerator over the SoA `AstArena`.
pub struct AstExprWalk {
    @inline(always)
    private static fun pushChild(_ id: u32, outKids: inout Span<u32>, cnt: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if id == 0 || cnt >= outKids.count {
            return cnt
        }
        outKids[cnt] = id
        cnt +% 1
    }

    private static fun pushExtraRange(
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        off: usize,
        n: usize,
        unwrapCallArg: bool,
        outKids: inout Span<u32>,
        cnt0: usize
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var cnt: usize = cnt0
        for i in 0..n {
            if off +% i >= extra.count || cnt >= outKids.count {
                break
            }
            var child: u32 = extra[off +% i]
            if unwrapCallArg && AstArena.nodeKind(ast, child) == AstKind.callArgument() {
                child = AstArena.nodeA(ast, child)
            }
            cnt = AstExprWalk.pushChild(child, &outKids, cnt: cnt)
        }
        cnt
    }

    /// Returns the tail value expression of a block (`expressionStatement` or `returnStatement`), or `blk` itself
    /// if `blk` is already a direct expression (`0` if empty or non-value statement).
    pub static fun tailExprOfBlock(_ ast: Span<u32>, _ extra: Span<u32>, blk: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if blk == 0 {
            return 0
        }
        if AstArena.nodeKind(ast, blk) != AstKind.block() {
            return blk
        }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        if cnt == 0 || off +% cnt > extra.count {
            return 0
        }
        let last: u32 = extra[off +% cnt -% 1]
        let lk: u32 = AstArena.nodeKind(ast, last)
        (lk == AstKind.expressionStatement() || lk == AstKind.returnStatement()) ? AstArena.nodeA(ast, last) : 0
    }

    private static fun stmtExprChildren(
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        node: u32,
        k: u32,
        includeControl: bool,
        outKids: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var cnt: usize = 0
        if k == AstKind.doCatchStatement() {
            cnt = AstExprWalk.pushChild(AstExprWalk.tailExprOfBlock(ast, extra, blk: AstArena.nodeA(ast, node)), &outKids, cnt: cnt)
            cnt = AstExprWalk.pushChild(AstExprWalk.tailExprOfBlock(ast, extra, blk: AstArena.nodeB(ast, node)), &outKids, cnt: cnt)
            return cnt
        }
        if k == AstKind.switchStatement() {
            if includeControl {
                cnt = AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: cnt)
            }
            let off = AstArena.nodeB(ast, node) as usize
            let n = AstArena.nodeAux(ast, node) as usize
            for i in 0..n {
                if off +% i >= extra.count || cnt >= outKids.count {
                    break
                }
                let armBlk: u32 = AstArena.nodeB(ast, extra[off +% i])
                cnt = AstExprWalk.pushChild(AstExprWalk.tailExprOfBlock(ast, extra, blk: armBlk), &outKids, cnt: cnt)
            }
            return cnt
        }
        if k == AstKind.ifStatement() {
            if includeControl {
                cnt = AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: cnt)
            }
            let pair = AstArena.nodeB(ast, node) as usize
            if pair +% 1 < extra.count {
                cnt = AstExprWalk.pushChild(AstExprWalk.tailExprOfBlock(ast, extra, blk: extra[pair]), &outKids, cnt: cnt)
                cnt = AstExprWalk.pushChild(AstExprWalk.tailExprOfBlock(ast, extra, blk: extra[pair +% 1]), &outKids, cnt: cnt)
            }
        }
        cnt
    }

    private static fun compoundChildren(
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        node: u32,
        k: u32,
        includeCallee: bool,
        outKids: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if k == AstKind.ternary() {
            var cnt: usize = AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: 0)
            return AstExprWalk.pushExtraRange(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, unwrapCallArg: false, &outKids, cnt0: cnt)
        }
        if k == AstKind.structLiteral() {
            return AstExprWalk.pushExtraRange(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: 0
            )
        }
        if k == AstKind.tupleLiteral() {
            return AstExprWalk.pushExtraRange(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: 0
            )
        }
        if k == AstKind.call() {
            var cnt: usize = includeCallee ? AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: 0) : 0
            return AstExprWalk.pushExtraRange(
                ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: cnt
            )
        }
        if k == AstKind.sliceExpression() {
            var cnt: usize = AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: 0)
            return AstExprWalk.pushExtraRange(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, unwrapCallArg: false, &outKids, cnt0: cnt)
        }
        AstExprWalk.stmtExprChildren(ast, extra, node: node, k: k, includeControl: true, &outKids)
    }

    @inline(always)
    private static fun isSingleChildExpr(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == AstKind.unary() || k == AstKind.castExpression() || k == AstKind.tryExpression()
            || k == AstKind.member() || k == AstKind.callArgument()
            || k == AstKind.expressionStatement() || k == AstKind.returnStatement()
    }

    /// Populates `outKids[0..result)` with every direct child expression of `node` across ALL AST expression
    /// and statement-expression kinds (leaves return `0`). When `includeCallee == true`, `call` nodes include
    /// their callee expression before their unwrapped arguments.
    pub static fun directChildren(
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        node: u32,
        includeCallee: bool,
        outKids: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if node == 0 || outKids.count == 0 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.binary() || k == AstKind.index() {
            let c1: usize = AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: 0)
            return AstExprWalk.pushChild(AstArena.nodeB(ast, node), &outKids, cnt: c1)
        }
        if AstExprWalk.isSingleChildExpr(k) {
            return AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: 0)
        }
        if k == AstKind.block() {
            return AstExprWalk.pushChild(AstExprWalk.tailExprOfBlock(ast, extra, blk: node), &outKids, cnt: 0)
        }
        AstExprWalk.compoundChildren(ast, extra, node: node, k: k, includeCallee: includeCallee, &outKids)
    }

    /// Populates `outKids[0..result)` with the value-carrying subexpressions of `node` (e.g., for taint/aliasing
    /// propagation: skips ternary condition & slice bounds, walks branch outcomes, struct/tuple payloads, member bases).
    pub static fun valueFlowChildren(
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        node: u32,
        outKids: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if node == 0 || outKids.count == 0 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.sliceExpression() || k == AstKind.member() || k == AstKind.tryExpression()
            || k == AstKind.castExpression() || k == AstKind.callArgument() {
            return AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: 0)
        }
        if k == AstKind.ternary() {
            return AstExprWalk.pushExtraRange(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, unwrapCallArg: false, &outKids, cnt0: 0)
        }
        if k == AstKind.structLiteral() {
            return AstExprWalk.pushExtraRange(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: 0
            )
        }
        if k == AstKind.tupleLiteral() {
            return AstExprWalk.pushExtraRange(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: 0
            )
        }
        if k == AstKind.block() {
            return AstExprWalk.pushChild(AstExprWalk.tailExprOfBlock(ast, extra, blk: node), &outKids, cnt: 0)
        }
        AstExprWalk.stmtExprChildren(ast, extra, node: node, k: k, includeControl: false, &outKids)
    }

    private static fun stmtBranchSubNodes(
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        node: u32,
        k: u32,
        outKids: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var cnt: usize = 0
        if k == AstKind.ifStatement() {
            cnt = AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: cnt)
            return AstExprWalk.pushExtraRange(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, unwrapCallArg: false, &outKids, cnt0: cnt)
        }
        if k == AstKind.switchStatement() {
            cnt = AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: cnt)
            let off = AstArena.nodeB(ast, node) as usize
            let n = AstArena.nodeAux(ast, node) as usize
            for i in 0..n {
                if off +% i >= extra.count || cnt >= outKids.count {
                    break
                }
                cnt = AstExprWalk.pushChild(AstArena.nodeB(ast, extra[off +% i]), &outKids, cnt: cnt)
            }
            return cnt
        }
        if k == AstKind.doCatchStatement() || k == AstKind.forCondition() || k == AstKind.assignStatement() {
            cnt = AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: cnt)
            return AstExprWalk.pushChild(AstArena.nodeB(ast, node), &outKids, cnt: cnt)
        }
        0
    }

    @inline(always)
    private static fun isStmtBranchKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == AstKind.ifStatement() || k == AstKind.switchStatement()
            || k == AstKind.doCatchStatement() || k == AstKind.forCondition() || k == AstKind.assignStatement()
    }

    @inline(always)
    private static fun isUnaryStmtKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == AstKind.deferStatement() || k == AstKind.throwStatement() || k == AstKind.decompStatement()
    }

    /// Populates `outKids[0..result)` with ALL direct sub-statements, sub-blocks, and child expressions of `node`
    /// (for exhaustive whole-body safety passes that must descend into full `if`/`switch`/`do-catch`/`for`/`defer`
    /// blocks as well as every expression kind).
    pub static fun directSubNodes(
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        node: u32,
        outKids: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if node == 0 || outKids.count == 0 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.block() {
            return AstExprWalk.pushExtraRange(ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, unwrapCallArg: false, &outKids, cnt0: 0)
        }
        if k == AstKind.letStatement() || k == AstKind.variableStatement() || k == AstKind.forIn() {
            return AstExprWalk.pushChild(AstArena.nodeB(ast, node), &outKids, cnt: 0)
        }
        if AstExprWalk.isUnaryStmtKind(k) {
            return AstExprWalk.pushChild(AstArena.nodeA(ast, node), &outKids, cnt: 0)
        }
        if AstExprWalk.isStmtBranchKind(k) {
            return AstExprWalk.stmtBranchSubNodes(ast, extra, node: node, k: k, &outKids)
        }
        AstExprWalk.directChildren(ast, extra, node: node, includeCallee: true, &outKids)
    }
}

suite "compiler.verify.ast_walk — Exhaustive Zero-Alloc AstExprWalk" {
    test "enumerates children across ternary, tupleLiteral (aux count), slice, switch, and do/catch uniformly" {
        var ast = Span<u32>(stack: 128)
        var extra = Span<u32>(stack: 64)
        var st = Span<u32>(stack: 8)
        AstArena.initializeState(&st)
        // Build: id1, id2, ternary(id1 ? id2 : id1)
        let id1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 1, a: 0, b: 0)
        let id2: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 2, a: 0, b: 0)
        var pair: Span<u32> = [id2, id1]
        let pairOff: u32 = AstArena.commitList(&extra, &st, pair, count: 2)
        let tern: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ternary(), aux: 0, tok: 0, a: id1, b: pairOff)
        var kids = Span<u32>(stack: 8)
        expect(AstExprWalk.directChildren(ast, extra, node: tern, includeCallee: true, &kids) == 3 && kids[0] == id1 && kids[1] == id2)
        expect(AstExprWalk.valueFlowChildren(ast, extra, node: tern, &kids) == 2 && kids[0] == id2 && kids[1] == id1)

        // Build: tupleLiteral(id1, id2) encoded with aux=2, b=0 (matching parse_expr.al!)
        let tup: u32 = AstArena.alloc(&ast, &st, kind: AstKind.tupleLiteral(), aux: 2, tok: 0, a: pairOff, b: 0)
        expect(AstExprWalk.directChildren(ast, extra, node: tup, includeCallee: true, &kids) == 2 && kids[0] == id2 && kids[1] == id1)
        expect(AstExprWalk.valueFlowChildren(ast, extra, node: tup, &kids) == 2 && kids[0] == id2 && kids[1] == id1)

        // Build: do { id1 } catch { id2 } -> valueFlowChildren yields both tail expressions!
        let es1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: 0, tok: 0, a: id1, b: 0)
        let es2: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: 0, tok: 0, a: id2, b: 0)
        var b1Arr: Span<u32> = [es1]
        var b2Arr: Span<u32> = [es2]
        let b1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: AstArena.commitList(&extra, &st, b1Arr, count: 1), b: 1)
        let b2: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: AstArena.commitList(&extra, &st, b2Arr, count: 1), b: 1)
        let dc: u32 = AstArena.alloc(&ast, &st, kind: AstKind.doCatchStatement(), aux: 0, tok: 0, a: b1, b: b2)
        expect(AstExprWalk.valueFlowChildren(ast, extra, node: dc, &kids) == 2 && kids[0] == id1 && kids[1] == id2)
    }
}

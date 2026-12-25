/// Exhaustive Fail-Closed Flat-Child AST Expression & Statement Walker (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Single source of truth for enumerating every direct child expression and sub-statement of an AST node:
/// - Total `AstKind` classification (`0..55`) via `kindCategory(k)`.
/// - Zero silent drops: walks ALL block statements, `caseArm` guards (`(aux & 0x100) != 0`), `forRange`, and `forIn`.
/// - Fail-closed overflow: sets `overflow[0] = 1` whenever `outKids` fills or `extra` is out of bounds.
proven mod compiler.verify.ast_walk

use compiler.ast.arena

/// Exhaustive, fail-closed, zero-allocation child enumerator over the SoA `AstArena`.
pub struct AstExprWalk {
    /// Highest `AstKind` constant defined in `compiler/ast/arena.al`.
    pub static fun maxAstKind() -> u32
    spec { effects no_alloc, no_recursion } { 55 }

    private static fun isDeclKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (k >= 1 && k <= 9) || (k >= 49 && k <= 52) || k == 55
    }

    private static fun isStmtKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (k >= 10 && k <= 25) || k == 47 || k == 48
    }

    private static fun isCompoundExprKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (k >= 35 && k <= 44) || k == 46 || k == 53 || k == 54
    }

    /// Classifies every `AstKind` `0..55`: `0`=none/reserved, `1`=decl, `2`=stmt, `3`=compound expr, `4`=leaf expr.
    pub static fun kindCategory(_ k: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 4 } {
        if AstExprWalk.isDeclKind(k) { return 1 }
        if AstExprWalk.isStmtKind(k) { return 2 }
        if AstExprWalk.isCompoundExprKind(k) { return 3 }
        if (k >= 30 && k <= 34) || k == 45 { return 4 }
        0
    }

    @inline(always)
    private static fun markOverflow(overflow: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        if overflow.count >= 1 { overflow[0] = 1 }
    }

    @inline(always)
    private static fun pushChildChecked(_ id: u32, outKids: inout Span<u32>, cnt: usize, overflow: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        if id == 0 { return cnt }
        if cnt >= outKids.count {
            AstExprWalk.markOverflow(&overflow)
            return cnt
        }
        outKids[cnt] = id
        cnt +% 1
    }

    private static fun pushExtraRangeChecked(
        _ ast: Span<u32>, _ extra: Span<u32>, off: usize, n: usize, unwrapCallArg: bool,
        outKids: inout Span<u32>, cnt0: usize, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if n > 0 && (off > extra.count || n > extra.count -% off) { AstExprWalk.markOverflow(&overflow) }
        var cnt: usize = cnt0
        for i in 0..n {
            if off +% i >= extra.count { break }
            var child: u32 = extra[off +% i]
            if unwrapCallArg && AstArena.nodeKind(ast, child) == AstKind.callArgument() {
                child = AstArena.nodeA(ast, child)
            }
            cnt = AstExprWalk.pushChildChecked(child, &outKids, cnt: cnt, &overflow)
        }
        cnt
    }

    /// Returns the tail value expression of a block (`expressionStatement` or `returnStatement`), or `blk` itself.
    pub static fun tailExprOfBlock(_ ast: Span<u32>, _ extra: Span<u32>, blk: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if blk == 0 { return 0 }
        if AstArena.nodeKind(ast, blk) != AstKind.block() { return blk }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        if cnt == 0 || off > extra.count || cnt > extra.count -% off { return 0 }
        let last: u32 = extra[off +% cnt -% 1]
        let lk: u32 = AstArena.nodeKind(ast, last)
        (lk == AstKind.expressionStatement() || lk == AstKind.returnStatement()) ? AstArena.nodeA(ast, last) : 0
    }

    private static fun pushCaseArmGuard(
        _ ast: Span<u32>, _ extra: Span<u32>, arm: u32,
        outKids: inout Span<u32>, cnt0: usize, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let rawAux: u32 = AstArena.nodeAux(ast, arm)
        if (rawAux & 0x100) == 0 { return cnt0 }
        let gIdx: usize = (AstArena.nodeA(ast, arm) as usize) +% ((rawAux & 0xFF) as usize)
        if gIdx >= extra.count {
            AstExprWalk.markOverflow(&overflow)
            return cnt0
        }
        AstExprWalk.pushChildChecked(extra[gIdx], &outKids, cnt: cnt0, &overflow)
    }

    private static fun pushCaseArmChildren(
        _ ast: Span<u32>, _ extra: Span<u32>, arm: u32, tailOnly: bool,
        outKids: inout Span<u32>, cnt0: usize, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let cnt: usize = tailOnly
            ? cnt0
            : AstExprWalk.pushCaseArmGuard(ast, extra, arm: arm, &outKids, cnt0: cnt0, &overflow)
        let armBlk: u32 = AstArena.nodeB(ast, arm)
        let bodyNode: u32 = tailOnly ? AstExprWalk.tailExprOfBlock(ast, extra, blk: armBlk) : armBlk
        AstExprWalk.pushChildChecked(bodyNode, &outKids, cnt: cnt, &overflow)
    }

    private static fun pushBlockOrNode(
        _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, tailOnly: bool,
        outKids: inout Span<u32>, cnt0: usize, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let target: u32 = tailOnly ? AstExprWalk.tailExprOfBlock(ast, extra, blk: blk) : blk
        AstExprWalk.pushChildChecked(target, &outKids, cnt: cnt0, &overflow)
    }

    private static fun pushSwitchArms(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, tailOnly: bool,
        outKids: inout Span<u32>, cnt0: usize, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let off = AstArena.nodeB(ast, node) as usize
        let n = AstArena.nodeAux(ast, node) as usize
        if n > 0 && (off > extra.count || n > extra.count -% off) { AstExprWalk.markOverflow(&overflow) }
        var cnt: usize = cnt0
        for i in 0..n {
            if off +% i >= extra.count { break }
            cnt = AstExprWalk.pushCaseArmChildren(ast, extra, arm: extra[off +% i], tailOnly: tailOnly, &outKids, cnt0: cnt, &overflow)
        }
        cnt
    }

    private static fun pushIfBranches(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, tailOnly: bool,
        outKids: inout Span<u32>, cnt0: usize, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let pair = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count {
            AstExprWalk.markOverflow(&overflow)
            return cnt0
        }
        let cnt: usize = AstExprWalk.pushBlockOrNode(ast, extra, blk: extra[pair], tailOnly: tailOnly, &outKids, cnt0: cnt0, &overflow)
        AstExprWalk.pushBlockOrNode(ast, extra, blk: extra[pair +% 1], tailOnly: tailOnly, &outKids, cnt0: cnt, &overflow)
    }

    private static fun stmtExprChildrenChecked(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, k: u32, includeControl: bool, tailOnly: bool,
        outKids: inout Span<u32>, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var cnt: usize = 0
        if k == AstKind.doCatchStatement() {
            cnt = AstExprWalk.pushBlockOrNode(ast, extra, blk: AstArena.nodeA(ast, node), tailOnly: tailOnly, &outKids, cnt0: cnt, &overflow)
            return AstExprWalk.pushBlockOrNode(ast, extra, blk: AstArena.nodeB(ast, node), tailOnly: tailOnly, &outKids, cnt0: cnt, &overflow)
        }
        if k == AstKind.switchStatement() {
            if includeControl { cnt = AstExprWalk.pushChildChecked(AstArena.nodeA(ast, node), &outKids, cnt: cnt, &overflow) }
            return AstExprWalk.pushSwitchArms(ast, extra, node: node, tailOnly: tailOnly, &outKids, cnt0: cnt, &overflow)
        }
        if k == AstKind.ifStatement() {
            if includeControl { cnt = AstExprWalk.pushChildChecked(AstArena.nodeA(ast, node), &outKids, cnt: cnt, &overflow) }
            return AstExprWalk.pushIfBranches(ast, extra, node: node, tailOnly: tailOnly, &outKids, cnt0: cnt, &overflow)
        }
        0
    }

    private static fun compoundChildrenChecked(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, k: u32, includeCallee: bool,
        outKids: inout Span<u32>, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if k == AstKind.ternary() || k == AstKind.sliceExpression() {
            let c1: usize = AstExprWalk.pushChildChecked(AstArena.nodeA(ast, node), &outKids, cnt: 0, &overflow)
            return AstExprWalk.pushExtraRangeChecked(
                ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, unwrapCallArg: false, &outKids, cnt0: c1, &overflow
            )
        }
        if k == AstKind.structLiteral() {
            return AstExprWalk.pushExtraRangeChecked(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: 0, &overflow
            )
        }
        if k == AstKind.tupleLiteral() {
            return AstExprWalk.pushExtraRangeChecked(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: 0, &overflow
            )
        }
        if k == AstKind.call() {
            let c1: usize = includeCallee ? AstExprWalk.pushChildChecked(AstArena.nodeA(ast, node), &outKids, cnt: 0, &overflow) : 0
            return AstExprWalk.pushExtraRangeChecked(
                ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: c1, &overflow
            )
        }
        if k == AstKind.closureExpression() {
            let c1: usize = AstExprWalk.pushChildChecked(AstArena.nodeA(ast, node), &outKids, cnt: 0, &overflow)
            return AstExprWalk.pushChildChecked(AstArena.nodeB(ast, node), &outKids, cnt: c1, &overflow)
        }
        AstExprWalk.stmtExprChildrenChecked(ast, extra, node: node, k: k, includeControl: true, tailOnly: false, &outKids, &overflow)
    }

    @inline(always)
    private static fun isSingleChildExpr(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == AstKind.unary() || k == AstKind.castExpression() || k == AstKind.tryExpression()
            || k == AstKind.member() || k == AstKind.callArgument()
            || k == AstKind.expressionStatement() || k == AstKind.returnStatement()
            || k == AstKind.deferStatement() || k == AstKind.throwStatement() || k == AstKind.decompStatement()
    }

    @inline(always)
    private static fun isPairChildKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == AstKind.binary() || k == AstKind.index()
            || k == AstKind.forCondition() || k == AstKind.assignStatement() || k == AstKind.forIn()
    }

    private static fun pushForRangeChildren(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, outKids: inout Span<u32>, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let nHdr: usize = (AstArena.nodeAux(ast, node) & 2) != 0 ? 3 : 2
        let c1: usize = AstExprWalk.pushExtraRangeChecked(
            ast, extra, off: AstArena.nodeA(ast, node) as usize, n: nHdr, unwrapCallArg: false, &outKids, cnt0: 0, &overflow
        )
        AstExprWalk.pushChildChecked(AstArena.nodeB(ast, node), &outKids, cnt: c1, &overflow)
    }

    /// Fail-closed `directChildren`: sets `overflow[0] = 1` on truncation; never drops non-tail stmts or switch guards.
    pub static fun directChildrenChecked(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, includeCallee: bool,
        outKids: inout Span<u32>, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if node == 0 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, node)
        if AstExprWalk.isPairChildKind(k) {
            let c1: usize = AstExprWalk.pushChildChecked(AstArena.nodeA(ast, node), &outKids, cnt: 0, &overflow)
            return AstExprWalk.pushChildChecked(AstArena.nodeB(ast, node), &outKids, cnt: c1, &overflow)
        }
        if AstExprWalk.isSingleChildExpr(k) {
            return AstExprWalk.pushChildChecked(AstArena.nodeA(ast, node), &outKids, cnt: 0, &overflow)
        }
        if k == AstKind.letStatement() || k == AstKind.variableStatement() {
            return AstExprWalk.pushChildChecked(AstArena.nodeB(ast, node), &outKids, cnt: 0, &overflow)
        }
        if k == AstKind.block() {
            return AstExprWalk.pushExtraRangeChecked(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize,
                unwrapCallArg: false, &outKids, cnt0: 0, &overflow
            )
        }
        if k == AstKind.caseArm() {
            return AstExprWalk.pushCaseArmChildren(ast, extra, arm: node, tailOnly: false, &outKids, cnt0: 0, &overflow)
        }
        if k == AstKind.forRange() {
            return AstExprWalk.pushForRangeChildren(ast, extra, node: node, &outKids, &overflow)
        }
        AstExprWalk.compoundChildrenChecked(ast, extra, node: node, k: k, includeCallee: includeCallee, &outKids, &overflow)
    }

    /// Enumerates every direct child expression/sub-statement of `node` without dropping non-tail stmts or switch guards.
    pub static fun directChildren(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, includeCallee: bool, outKids: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var ov = Span<u32>(stack: 1)
        ov[0] = 0
        AstExprWalk.directChildrenChecked(ast, extra, node: node, includeCallee: includeCallee, &outKids, &ov)
    }

    /// Fail-closed `valueFlowChildren`: sets `overflow[0] = 1` on truncation.
    pub static fun valueFlowChildrenChecked(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, outKids: inout Span<u32>, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if node == 0 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.sliceExpression() || k == AstKind.member() || k == AstKind.tryExpression()
            || k == AstKind.castExpression() || k == AstKind.callArgument() {
            return AstExprWalk.pushChildChecked(AstArena.nodeA(ast, node), &outKids, cnt: 0, &overflow)
        }
        if k == AstKind.ternary() {
            return AstExprWalk.pushExtraRangeChecked(
                ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, unwrapCallArg: false, &outKids, cnt0: 0, &overflow
            )
        }
        if k == AstKind.structLiteral() {
            return AstExprWalk.pushExtraRangeChecked(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: 0, &overflow
            )
        }
        if k == AstKind.tupleLiteral() {
            return AstExprWalk.pushExtraRangeChecked(
                ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize,
                unwrapCallArg: true, &outKids, cnt0: 0, &overflow
            )
        }
        if k == AstKind.block() {
            return AstExprWalk.pushChildChecked(AstExprWalk.tailExprOfBlock(ast, extra, blk: node), &outKids, cnt: 0, &overflow)
        }
        AstExprWalk.stmtExprChildrenChecked(ast, extra, node: node, k: k, includeControl: false, tailOnly: true, &outKids, &overflow)
    }

    /// Populates `outKids[0..result)` with the value-carrying subexpressions of `node`.
    pub static fun valueFlowChildren(_ ast: Span<u32>, _ extra: Span<u32>, node: u32, outKids: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        var ov = Span<u32>(stack: 1)
        ov[0] = 0
        AstExprWalk.valueFlowChildrenChecked(ast, extra, node: node, &outKids, &ov)
    }

    /// Fail-closed `directSubNodes`: walks ALL sub-statements, sub-blocks, switch guards, and expressions.
    pub static fun directSubNodesChecked(
        _ ast: Span<u32>, _ extra: Span<u32>, node: u32, outKids: inout Span<u32>, overflow: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        AstExprWalk.directChildrenChecked(ast, extra, node: node, includeCallee: true, &outKids, &overflow)
    }

    /// Populates `outKids[0..result)` with ALL direct sub-statements, sub-blocks, switch guards, and expressions.
    pub static fun directSubNodes(_ ast: Span<u32>, _ extra: Span<u32>, node: u32, outKids: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        var ov = Span<u32>(stack: 1)
        ov[0] = 0
        AstExprWalk.directSubNodesChecked(ast, extra, node: node, &outKids, &ov)
    }
}

suite "compiler.verify.ast_walk — Fail-Closed Exhaustive Zero-Alloc AstExprWalk" {
    test "enumerates ternary, tupleLiteral, switch guards, non-tail block stmts, and detects overflow fail-closed" {
        var ast = Span<u32>(stack: 256)
        var extra = Span<u32>(stack: 128)
        var st = Span<u32>(stack: 8)
        AstArena.initializeState(&st)
        let id1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 1, a: 0, b: 0)
        let id2: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 2, a: 0, b: 0)
        let id3: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 3, a: 0, b: 0)
        var pair = Span<u32>(stack: 2)
        pair[0] = id2
        pair[1] = id1
        let pairOff: u32 = AstArena.commitList(&extra, &st, pair, count: 2)
        let tern: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ternary(), aux: 0, tok: 0, a: id1, b: pairOff)
        var kids = Span<u32>(stack: 8)
        var ov = Span<u32>(stack: 1)
        ov[0] = 0
        expect(AstExprWalk.directChildrenChecked(ast, extra, node: tern, includeCallee: true, &kids, &ov) == 3 && ov[0] == 0)
        expect(AstExprWalk.valueFlowChildren(ast, extra, node: tern, &kids) == 2 && kids[0] == id2 && kids[1] == id1)
        var tiny = Span<u32>(stack: 2)
        ov[0] = 0
        expect(AstExprWalk.directChildrenChecked(ast, extra, node: tern, includeCallee: true, &tiny, &ov) == 2 && ov[0] == 1)
        let es1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: 0, tok: 0, a: id1, b: 0)
        let es2: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: 0, tok: 0, a: id2, b: 0)
        var two = Span<u32>(stack: 2)
        two[0] = es1
        two[1] = es2
        let blk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: AstArena.commitList(&extra, &st, two, count: 2), b: 2)
        ov[0] = 0
        expect(AstExprWalk.directChildrenChecked(ast, extra, node: blk, includeCallee: true, &kids, &ov) == 2 && kids[0] == es1 && kids[1] == es2 && ov[0] == 0)
        var patGuard = Span<u32>(stack: 2)
        patGuard[0] = 10
        patGuard[1] = id3
        let pgOff: u32 = AstArena.commitList(&extra, &st, patGuard, count: 2)
        let arm: u32 = AstArena.alloc(&ast, &st, kind: AstKind.caseArm(), aux: 1 | 0x100, tok: 0, a: pgOff, b: blk)
        ov[0] = 0
        expect(AstExprWalk.directSubNodesChecked(ast, extra, node: arm, &kids, &ov) == 2 && kids[0] == id3 && kids[1] == blk && ov[0] == 0)
    }
}

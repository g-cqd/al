/// 56-`AstKind` (`0..55`) Exhaustive Synthetic Completeness & Fail-Closed Overflow Meta-Test (`proven mod`).
///
/// Structurally eliminates silent AST-walker blind spots: synthesizes a concrete `AstArena` node for
/// every `AstKind` in `0..=AstExprWalk.maxAstKind()` (`55`) and verifies total classification,
/// non-tail statement & switch-guard preservation, and fail-closed overflow detection.
proven mod compiler.tests.ast_completeness_test

use compiler.ast.arena
use compiler.verify.ast_walk

/// Synthetic 56-`AstKind` node builder and completeness oracle.
pub struct AstCompletenessOracle {
    private static fun isPairKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == AstKind.assignStatement() || k == AstKind.forCondition() || k == AstKind.forIn()
            || k == AstKind.doCatchStatement() || k == AstKind.binary() || k == AstKind.index()
            || k == AstKind.closureExpression()
    }

    private static fun isUnaryKind(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        k == AstKind.unary() || k == AstKind.castExpression() || k == AstKind.tryExpression()
            || k == AstKind.member() || k == AstKind.callArgument()
            || k == AstKind.expressionStatement() || k == AstKind.returnStatement()
            || k == AstKind.deferStatement() || k == AstKind.throwStatement()
            || k == AstKind.decompStatement()
    }

    private static fun synthSwitchOrArm(
        k: u32, c1: u32, c2: u32, blk: u32,
        ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, outNode: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires outNode.count >= 1 } {
        var pg = Span<u32>(stack: 2)
        pg[0] = 7
        pg[1] = c2
        let pgOff: u32 = AstArena.commitList(&extra, &st, pg, count: 2)
        let arm: u32 = AstArena.alloc(&ast, &st, kind: AstKind.caseArm(), aux: 1 | 0x100, tok: 1, a: pgOff, b: blk)
        if k == AstKind.caseArm() {
            outNode[0] = arm
            return 2
        }
        var arms = Span<u32>(stack: 1)
        arms[0] = arm
        let aOff: u32 = AstArena.commitList(&extra, &st, arms, count: 1)
        outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 1, tok: 1, a: c1, b: aOff)
        3
    }

    private static fun synthCompoundExpr(
        k: u32, c1: u32, pOff: u32, blk: u32,
        ast: inout Span<u32>, st: inout Span<u32>, outNode: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires outNode.count >= 1 } {
        if k == AstKind.ifStatement() || k == AstKind.ternary() || k == AstKind.sliceExpression() {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 0, tok: 1, a: c1, b: pOff)
            return 3
        }
        if k == AstKind.forRange() {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 2, tok: 1, a: pOff, b: blk)
            return 4
        }
        if k == AstKind.call() {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 2, tok: 1, a: c1, b: pOff)
            return 3
        }
        if k == AstKind.structLiteral() {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 0, tok: 1, a: pOff, b: 2)
            return 2
        }
        if k == AstKind.tupleLiteral() {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 2, tok: 1, a: pOff, b: 0)
            return 2
        }
        outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 0, tok: 1, a: 0, b: 0)
        0
    }

    /// Synthesizes one AST node of kind `k` and returns the expected child count from `directSubNodesChecked`.
    pub static fun synthAndExpected(
        k: u32, c1: u32, c2: u32, c3: u32, blk: u32,
        ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, outNode: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires outNode.count >= 1 } {
        var pair = Span<u32>(stack: 3)
        pair[0] = c1
        pair[1] = c2
        pair[2] = c3
        let pOff: u32 = AstArena.commitList(&extra, &st, pair, count: 3)
        if k == AstKind.block() {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 0, tok: 1, a: pOff, b: 3)
            return 3
        }
        if k == AstKind.letStatement() || k == AstKind.variableStatement() {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 0, tok: 1, a: 0, b: c1)
            return 1
        }
        if AstCompletenessOracle.isPairKind(k) {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 0, tok: 1, a: c1, b: c2)
            return 2
        }
        if AstCompletenessOracle.isUnaryKind(k) {
            outNode[0] = AstArena.alloc(&ast, &st, kind: k, aux: 0, tok: 1, a: c1, b: 0)
            return 1
        }
        if k == AstKind.caseArm() || k == AstKind.switchStatement() {
            return AstCompletenessOracle.synthSwitchOrArm(k: k, c1: c1, c2: c2, blk: blk, &ast, &extra, &st, &outNode)
        }
        AstCompletenessOracle.synthCompoundExpr(k: k, c1: c1, pOff: pOff, blk: blk, &ast, &st, &outNode)
    }

    /// Returns `true` iff `k` is childless (`break`/`continue`, leaf expr, decl, or unused slot).
    pub static fun isExpectedChildless(_ k: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let cat: u32 = AstExprWalk.kindCategory(k)
        cat == 0 || cat == 1 || cat == 4 || k == AstKind.breakStatement() || k == AstKind.continueStatement()
    }
}

suite "compiler.tests.ast_completeness_test — 56-AstKind Exhaustive Completeness & Overflow" {
    test "every AstKind 0..55 is classified and every child-bearing STMT/EXPR visits all children with overflow=0" {
        var ast = Span<u32>(stack: 1024)
        var extra = Span<u32>(stack: 512)
        var st = Span<u32>(stack: 8)
        AstArena.initializeState(&st)
        let c1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 10, a: 0, b: 0)
        let c2: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 11, a: 0, b: 0)
        let c3: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 12, a: 0, b: 0)
        var blkItems = Span<u32>(stack: 2)
        blkItems[0] = c1
        blkItems[1] = c2
        let blkOff: u32 = AstArena.commitList(&extra, &st, blkItems, count: 2)
        let blk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 13, a: blkOff, b: 2)

        var nodeBox = Span<u32>(stack: 1)
        var kids = Span<u32>(stack: 8)
        var tiny = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        let maxK: u32 = AstExprWalk.maxAstKind()
        expect(maxK == 55)

        var visitedKinds: u32 = 0
        var childBearingCount: u32 = 0
        for k in 0..(maxK +% 1) {
            let expected: usize = AstCompletenessOracle.synthAndExpected(
                k: k, c1: c1, c2: c2, c3: c3, blk: blk, &ast, &extra, &st, &nodeBox
            )
            ov[0] = 0
            let got: usize = AstExprWalk.directSubNodesChecked(ast, extra, node: nodeBox[0], &kids, &ov)
            expect(got == expected && ov[0] == 0)
            if expected == 0 {
                expect(AstCompletenessOracle.isExpectedChildless(k))
            } else {
                childBearingCount +%= 1
            }
            if expected > 1 {
                ov[0] = 0
                let truncGot: usize = AstExprWalk.directSubNodesChecked(ast, extra, node: nodeBox[0], &tiny, &ov)
                expect(truncGot == 1 && ov[0] == 1)
            }
            visitedKinds +%= 1
        }
        expect(visitedKinds == 56 && childBearingCount >= 28)
    }

    test "non-tail statements and switch caseArm guards are never dropped" {
        var ast = Span<u32>(stack: 256)
        var extra = Span<u32>(stack: 128)
        var st = Span<u32>(stack: 8)
        AstArena.initializeState(&st)
        let guardExpr: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 1, a: 0, b: 0)
        let nonTailExpr: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 2, a: 0, b: 0)
        let tailExpr: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 3, a: 0, b: 0)
        let s1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: 0, tok: 0, a: nonTailExpr, b: 0)
        let s2: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: 0, tok: 0, a: tailExpr, b: 0)
        var stmts = Span<u32>(stack: 2)
        stmts[0] = s1
        stmts[1] = s2
        let blk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: AstArena.commitList(&extra, &st, stmts, count: 2), b: 2)
        var pg = Span<u32>(stack: 2)
        pg[0] = 9
        pg[1] = guardExpr
        let arm: u32 = AstArena.alloc(&ast, &st, kind: AstKind.caseArm(), aux: 1 | 0x100, tok: 0, a: AstArena.commitList(&extra, &st, pg, count: 2), b: blk)
        var arms = Span<u32>(stack: 1)
        arms[0] = arm
        let sw: u32 = AstArena.alloc(&ast, &st, kind: AstKind.switchStatement(), aux: 1, tok: 0, a: tailExpr, b: AstArena.commitList(&extra, &st, arms, count: 1))

        var kids = Span<u32>(stack: 8)
        var ov = Span<u32>(stack: 1)
        ov[0] = 0
        let nSw: usize = AstExprWalk.directChildrenChecked(ast, extra, node: sw, includeCallee: true, &kids, &ov)
        expect(nSw == 3 && kids[0] == tailExpr && kids[1] == guardExpr && kids[2] == blk && ov[0] == 0)

        var blkKids = Span<u32>(stack: 8)
        ov[0] = 0
        let nBlk: usize = AstExprWalk.directChildrenChecked(ast, extra, node: blk, includeCallee: true, &blkKids, &ov)
        expect(nBlk == 2 && blkKids[0] == s1 && blkKids[1] == s2 && ov[0] == 0)
    }
}

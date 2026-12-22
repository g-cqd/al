/// Pure-`al` AST -> Canonical 16-Byte Typed SSA `SemIR` Block & CFG Exit-Edge Lowerer (`proven`, SH-2).
///
/// Lowers flat SoA `AstArena` statement blocks into `SemInstBuf` basic blocks with explicit LIFO
/// `opDeferEdge` / `opAsyncJoin` cleanup edges on every `return`, `throw`, and block fallthrough.
proven mod compiler.semir.lower_ast

use compiler.semir.inst
use compiler.semir.lower_expr
use compiler.semir.types

/// Formally proven AST block -> `SemIR` basic-block lowerer.
pub struct SemAstLower {
    private static fun lowerReturnOrThrow(
        _ ast: Span<u32>,
        stmtID: u32,
        isThrow: bool,
        _ locals: Span<u32>,
        localCount: usize,
        _ defers: Span<u32>,
        deferCount: usize,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000
        requires words.count <= 2_000_000 && instCount.count >= 1
        requires localCount <= 256 && deferCount <= 32
    } {
        let valExpr: u32 = SemExprLower.readA(ast, stmtID)
        let rv: u32 = valExpr != 0
        ? SemExprLower.lowerIterative(ast, rootNode: valExpr, locals, localCount: localCount, &words, &instCount)
        : 0
        var emptyAsync = Span<u32>(stack: 1)
        let _ed: usize = SemInstBuf.emitExitEdges(
            &words, &instCount, emptyAsync, asyncCount: 0, defers, deferCount: deferCount
        )
        let exitOp: u8 = isThrow ? SemOp.opThrow() : SemOp.opRet()
        let w0: u64 = SemInstBuf.readWord0(words, id: rv)
        SemInstBuf.append(
            &words, &instCount, op: exitOp, qualifiers: SemInstBuf.unpackQualifiers(w0), flags: 0,
            typeID: SemInstBuf.unpackTypeID(w0), arg0: rv, arg1: 0
        )
    }

    private static fun lowerAssign(
        _ ast: Span<u32>,
        stmtID: u32,
        _ locals: Span<u32>,
        localCount: usize,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000
        requires words.count <= 2_000_000 && instCount.count >= 1 && localCount <= 256
    } {
        let lhsNode: u32 = SemExprLower.readA(ast, stmtID)
        let rhsNode: u32 = SemExprLower.readB(ast, stmtID)
        let rhsVal: u32 = SemExprLower.lowerIterative(ast, rootNode: rhsNode, locals, localCount: localCount, &words, &instCount)
        if rhsVal == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let lhsKind: u32 = SemExprLower.readKind(ast, lhsNode)
        let lhsKey: u32 = SemExprLower.readTok(ast, lhsNode)
        let lhsBound: u32 = SemExprLower.lookupLocal(locals, localCount: localCount, key: lhsKey)
        // CRITICAL IFC INVARIANT: destination qualifier MUST come from the LHS target (default 0 = public/trusted),
        // NEVER from rhsVal — otherwise secret-to-public stores would stamp dstQual == srcQual and bypass SemIfcCheck.
        let dstQual: u8 = lhsBound != 0xFFFF_FFFF
        ? SemInstBuf.unpackQualifiers(SemInstBuf.readWord0(words, id: lhsBound))
        : 0
        let w0R: u64 = SemInstBuf.readWord0(words, id: rhsVal)
        let storeOp: u8 = lhsKind == SemLowerKind.index() ? SemOp.opStoreSpan() : SemOp.opStoreField()
        let arg0Val: u32 = lhsKind == SemLowerKind.index()
        ? SemExprLower.lowerIterative(ast, rootNode: SemExprLower.readB(ast, lhsNode), locals, localCount: localCount, &words, &instCount)
        : lhsKey
        SemInstBuf.append(
            &words, &instCount, op: storeOp, qualifiers: dstQual, flags: 0,
            typeID: SemInstBuf.unpackTypeID(w0R), arg0: arg0Val, arg1: rhsVal
        )
    }

    private static fun lowerSingleStmt(
        _ ast: Span<u32>,
        sid: u32,
        locals: inout Span<u32>,
        localCountOut: inout Span<u32>,
        defers: inout Span<u32>,
        deferState: inout Span<u64>,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000 && localCountOut.count >= 1
        requires defers.count >= 32 && deferState.count >= 2
        requires words.count <= 2_000_000 && instCount.count >= 1
    } {
        let sk: u32 = SemExprLower.readKind(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        if sk == SemLowerKind.letStmt() || sk == SemLowerKind.varStmt() {
            let ssaID: u32 = SemExprLower.lowerIterative(
                ast, rootNode: SemExprLower.readB(ast, sid), locals, localCount: curLoc, &words, &instCount
            )
            let _ok: bool = SemExprLower.bindLocal(&locals, &localCountOut, key: SemExprLower.readTok(ast, sid), ssaID: ssaID)
            return ssaID
        }
        if sk == SemLowerKind.deferStmt() {
            let dc = deferState[0] as usize
            if dc < 32 {
                defers[dc] = SemExprLower.readA(ast, sid)
                deferState[0] = (dc + 1) as u64
            }
            return 0xFFFF_FFFF
        }
        if sk == SemLowerKind.returnStmt() || sk == SemLowerKind.throwStmt() {
            let dc: usize = (deferState[0] as usize) <= 32 ? (deferState[0] as usize) : 32
            deferState[1] = 1
            return SemAstLower.lowerReturnOrThrow(
                ast, stmtID: sid, isThrow: sk == SemLowerKind.throwStmt(),
                locals, localCount: curLoc, defers, deferCount: dc, &words, &instCount
            )
        }
        if sk == SemLowerKind.assignStmt() {
            return SemAstLower.lowerAssign(ast, stmtID: sid, locals, localCount: curLoc, &words, &instCount)
        }
        if sk == SemLowerKind.exprStmt() {
            return SemExprLower.lowerIterative(ast, rootNode: SemExprLower.readA(ast, sid), locals, localCount: curLoc, &words, &instCount)
        }
        0xFFFF_FFFF
    }

    /// Lowers a single `AstKind.block()` statement sequence into `SemInstBuf` basic block `blockID`,
    /// emitting LIFO `opDeferEdge` cleanup before every `return`, `throw`, and fallthrough exit.
    pub static fun lowerBlock(
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        blockNode: u32,
        locals: inout Span<u32>,
        localCountOut: inout Span<u32>,
        blocks: inout Span<u64>,
        blockID: usize,
        words: inout Span<u64>,
        instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires words.count <= 2_000_000 && instCount.count >= 1
    } {
        let _beg: bool = SemInstBuf.beginBlock(&blocks, blockID: blockID, instCount)
        let stmtOff = SemExprLower.readA(ast, blockNode) as usize
        let rawCnt = SemExprLower.readB(ast, blockNode) as usize
        let stmtCnt: usize = rawCnt <= 128 ? rawCnt : 128

        var defers = Span<u32>(stack: 32)
        var deferState = Span<u64>(stack: 2)
        deferState[0] = 0
        deferState[1] = 0
        var emptyAsync = Span<u32>(stack: 1)
        var lastVal: u32 = 0xFFFF_FFFF

        for i in 0..stmtCnt {
            if deferState[1] == 0 && stmtOff + i < extra.count {
                let outID: u32 = SemAstLower.lowerSingleStmt(
                    ast, sid: extra[stmtOff + i], &locals, &localCountOut,
                    &defers, &deferState, &words, &instCount
                )
                if outID != 0xFFFF_FFFF {
                    lastVal = outID
                }
            }
        }
        let dc: usize = (deferState[0] as usize) <= 32 ? (deferState[0] as usize) : 32
        if deferState[1] == 0 && dc > 0 {
            let _ed2: usize = SemInstBuf.emitExitEdges(
                &words, &instCount, emptyAsync, asyncCount: 0, defers, deferCount: dc
            )
        }
        let _end: bool = SemInstBuf.endBlock(&blocks, blockID: blockID, instCount)
        lastVal
    }
}

test "SemAstLower lowers an empty block cleanly and closes the basic block" {
    var ast = Span<u32>(stack: 16)
    ast[4] = 10
    var extra = Span<u32>(stack: 4)
    var locals = Span<u32>(stack: 8)
    var lcnt: Span<u32> = [0]
    var blocks = Span<u64>(stack: 8)
    var words = Span<u64>(stack: 16)
    var icnt: Span<u32> = [0]
    let res: u32 = SemAstLower.lowerBlock(ast, extra, blockNode: 1, &locals, &lcnt, &blocks, blockID: 0, &words, &icnt)
    expect(res == 0xFFFF_FFFF && icnt[0] == 0)
}

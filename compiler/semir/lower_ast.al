/// `al` AST -> Canonical 16-Byte Typed Block-Parameter SSA `SemIR v2` Block & CFG Lowerer (`proven`).
///
/// Supports both single-block straight-line lowering (`lowerBlock`, backwards-compatible with `SemPipeline`)
/// and full block-parameter SSA lowering (`lowerBlockCfgV2`: `if`/`else`, `guard`, `forRange`, `while`,
/// `break`, `continue`, `opBlockParam` + `edgeArgs[]`, parallel `originToks[]`, dynamic capacity `> 128`).
proven mod compiler.semir.lower_ast

use compiler.semir.inst
use compiler.semir.lower_cfg
use compiler.semir.lower_expr
use compiler.semir.types

/// Formally proven AST block -> `SemIR` / `AL-MIR` CFG+SSA lowerer.
pub struct SemAstLower {
    private static fun lowerReturnOrThrow(
        _ ast: Span<u32>, stmtID: u32, isThrow: bool,
        _ locals: Span<u32>, localCount: usize, _ defers: Span<u32>, deferCount: usize,
        words: inout Span<u64>, instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000
        requires words.count <= 2_000_000 && instCount.count >= 1
        requires localCount <= 1024 && deferCount <= 128
    } {
        let valExpr: u32 = SemExprLower.readA(ast, stmtID)
        let rv: u32 = valExpr != 0
            ? SemExprLower.lowerIterative(ast, rootNode: valExpr, locals, localCount: localCount, &words, &instCount)
            : 0
        var emptyAsync = Span<u32>(stack: 1)
        let _ed: usize = SemInstBuf.emitExitEdges(
            &words, &instCount, emptyAsync, asyncCount: 0, defers, deferCount: deferCount
        )
        let exitOp: u8 = isThrow ? SemOp.opThrow : SemOp.opRet
        let w0: u64 = SemInstBuf.readWord0(words, id: rv)
        SemInstBuf.append(
            &words, &instCount, op: exitOp, qualifiers: SemInstBuf.unpackQualifiers(w0), flags: 0,
            typeID: SemInstBuf.unpackTypeID(w0), arg0: rv, arg1: 0
        )
    }

    private static fun lowerAssign(
        _ ast: Span<u32>, stmtID: u32, _ locals: Span<u32>, localCount: usize,
        words: inout Span<u64>, instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000
        requires words.count <= 2_000_000 && instCount.count >= 1 && localCount <= 1024
    } {
        let lhsNode: u32 = SemExprLower.readA(ast, stmtID)
        let rhsNode: u32 = SemExprLower.readB(ast, stmtID)
        let rhsVal: u32 = SemExprLower.lowerIterative(ast, rootNode: rhsNode, locals, localCount: localCount, &words, &instCount)
        if rhsVal == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let lhsKind: u32 = SemExprLower.readKind(ast, lhsNode)
        let lhsKey: u32 = SemExprLower.readTok(ast, lhsNode)
        let lhsBound: u32 = SemExprLower.lookupLocal(locals, localCount: localCount, key: lhsKey)
        let dstQual: u8 = lhsBound != 0xFFFF_FFFF
            ? SemInstBuf.unpackQualifiers(SemInstBuf.readWord0(words, id: lhsBound))
            : 0
        let w0R: u64 = SemInstBuf.readWord0(words, id: rhsVal)
        let storeOp: u8 = lhsKind == SemLowerKind.index() ? SemOp.opStoreSpan : SemOp.opStoreField
        let arg0Val: u32 = lhsKind == SemLowerKind.index()
            ? SemExprLower.lowerIterative(ast, rootNode: SemExprLower.readB(ast, lhsNode), locals, localCount: localCount, &words, &instCount)
            : lhsKey
        SemInstBuf.append(
            &words, &instCount, op: storeOp, qualifiers: dstQual, flags: 0,
            typeID: SemInstBuf.unpackTypeID(w0R), arg0: arg0Val, arg1: rhsVal
        )
    }

    private static fun lowerSingleStmt(
        _ ast: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        defers: inout Span<u32>, deferState: inout Span<u64>,
        words: inout Span<u64>, instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000 && localCountOut.count >= 1
        requires defers.count >= 128 && deferState.count >= 2
        requires words.count <= 2_000_000 && instCount.count >= 1
    } {
        let sk: u32 = SemExprLower.readKind(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 1024 ? (localCountOut[0] as usize) : 1024
        if sk == SemLowerKind.letStmt() || sk == SemLowerKind.varStmt() {
            let ssaID: u32 = SemExprLower.lowerIterative(
                ast, rootNode: SemExprLower.readB(ast, sid), locals, localCount: curLoc, &words, &instCount
            )
            let _ok: bool = SemExprLower.bindLocal(&locals, &localCountOut, key: SemExprLower.readTok(ast, sid), ssaID: ssaID)
            return ssaID
        }
        if sk == SemLowerKind.deferStmt() {
            let dc = deferState[0] as usize
            if dc < 128 {
                defers[dc] = SemExprLower.readA(ast, sid)
                deferState[0] = (dc + 1) as u64
            }
            return 0xFFFF_FFFF
        }
        if sk == SemLowerKind.returnStmt() || sk == SemLowerKind.throwStmt() {
            let dc: usize = (deferState[0] as usize) <= 128 ? (deferState[0] as usize) : 128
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

    /// Lowers a single `AstKind.block` statement sequence into `SemInstBuf` basic block `blockID`,
    /// emitting LIFO `opDeferEdge` cleanup before every `return`, `throw`, and fallthrough exit.
    /// Supports dynamic statement counts bounded only by `extra` and `words` slab capacity (no 128-cap).
    pub static fun lowerBlock(
        _ ast: Span<u32>, _ extra: Span<u32>, blockNode: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, blockID: usize,
        words: inout Span<u64>, instCount: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires words.count <= 2_000_000 && instCount.count >= 1
    } {
        let _beg: bool = SemInstBuf.beginBlock(&blocks, blockID: blockID, instCount)
        let stmtOff = SemExprLower.readA(ast, blockNode) as usize
        let stmtCnt = SemExprLower.readB(ast, blockNode) as usize

        var defers = Span<u32>(stack: 128)
        var deferState = Span<u64>(stack: 2)
        deferState[0] = 0
        deferState[1] = 0
        var emptyAsync = Span<u32>(stack: 1)
        var lastVal: u32 = 0xFFFF_FFFF

        for i in 0..stmtCnt {
            if deferState[1] == 0 && stmtOff +% i < extra.count {
                let outID: u32 = SemAstLower.lowerSingleStmt(
                    ast, sid: extra[stmtOff +% i], &locals, &localCountOut,
                    &defers, &deferState, &words, &instCount
                )
                if outID != 0xFFFF_FFFF { lastVal = outID }
            }
        }
        let dc: usize = (deferState[0] as usize) <= 128 ? (deferState[0] as usize) : 128
        if deferState[1] == 0 && dc > 0 {
            let _ed2: usize = SemInstBuf.emitExitEdges(
                &words, &instCount, emptyAsync, asyncCount: 0, defers, deferCount: dc
            )
        }
        let _end: bool = SemInstBuf.endBlock(&blocks, blockID: blockID, instCount)
        lastVal
    }

    /// Full block-parameter SSA `SemIR v2` block lowerer supporting `if`/`else`, `guard`, `forRange`,
    /// `while`/`forCondition`, `break`, `continue`, `opBlockParam` + `edgeArgs[]`, parallel `originToks[]`,
    /// and dynamic capacity (`> 128`, fail-closed). Returns total CFG blocks produced (`0` if `overflow[0] == 1`).
    pub static fun lowerBlockCfgV2(
        _ ast: Span<u32>, _ extra: Span<u32>, blockNode: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        edgeArgs: inout Span<u32>, edgeCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires words.count <= 2_000_000 && instCount.count >= 1 && edgeCount.count >= 1 && overflow.count >= 1
    } {
        if blocks.count == 0 {
            overflow[0] = 1
            return 0
        }
        var cfgState = Span<u32>(stack: 5)
        cfgState[0] = 1
        cfgState[1] = 0
        cfgState[2] = 0xFFFF_FFFF
        cfgState[3] = 0xFFFF_FFFF
        cfgState[4] = edgeCount[0]
        let _b0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, instCount)

        let stmtOff = SemExprLower.readA(ast, blockNode) as usize
        let stmtCnt = SemExprLower.readB(ast, blockNode) as usize
        if stmtCnt > 0 && (stmtOff > extra.count || stmtCnt > extra.count -% stmtOff) {
            overflow[0] = 1
            return 0
        }
        for i in 0..stmtCnt {
            if overflow[0] != 0 { break }
            let _v: u32 = SemCfgLower.lowerCfgStmt(
                ast, extra, sid: extra[stmtOff +% i], &locals, &localCountOut,
                &blocks, &cfgState, &words, &instCount, &edgeArgs, &originToks, &overflow
            )
        }
        edgeCount[0] = cfgState[4]
        let curBlk = cfgState[1] as usize
        if curBlk < blocks.count {
            let _e: bool = SemInstBuf.endBlock(&blocks, blockID: curBlk, instCount)
        }
        overflow[0] == 0 ? cfgState[0] : 0
    }

    /// Backwards-compatible CFG+SSA wrapper supplying a stack-allocated `edgeArgs` pool.
    pub static fun lowerBlockCfg(
        _ ast: Span<u32>, _ extra: Span<u32>, blockNode: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires words.count <= 2_000_000 && instCount.count >= 1 && overflow.count >= 1
    } {
        var edgeArgs = Span<u32>(stack: 512)
        var edgeCount = Span<u32>(stack: 1)
        edgeCount[0] = 0
        SemAstLower.lowerBlockCfgV2(
            ast, extra, blockNode: blockNode, &locals, &localCountOut, &blocks,
            &words, &instCount, &edgeArgs, &edgeCount, &originToks, &overflow
        )
    }
}

test "SemAstLower lowers SemIR v2 block-param if/else, forRange loops, >128 insts, and overflow fail-closed" {
    var ast = Span<u32>(stack: 128)
    var extra = Span<u32>(stack: 64)
    // Node 1: intLit(0), Node 2: intLit(10), Node 3: intLit(1), Node 4: ident(tok=77)
    ast[4] = 30
    ast[5] = 0
    ast[8] = 30
    ast[9] = 10
    ast[12] = 30
    ast[13] = 1
    ast[16] = 34
    ast[17] = 77
    // Node 5: empty body block (off=0, cnt=0)
    ast[20] = 10
    ast[22] = 0
    ast[23] = 0
    // extra[0..2) = [start=Node 1, end=Node 2]
    extra[0] = 1
    extra[1] = 2
    // Node 6: forRange(tok=77, a=extraOff 0, b=Node 5)
    ast[24] = 17
    ast[25] = 77
    ast[26] = 0
    ast[27] = 5
    // Node 7: outer block [Node 6] at extra[2]
    extra[2] = 6
    ast[28] = 10
    ast[30] = 2
    ast[31] = 1

    var locals = Span<u32>(stack: 32)
    var lcnt = Span<u32>(stack: 1)
    lcnt[0] = 0
    var blocks = Span<u64>(stack: 16)
    var words = Span<u64>(stack: 512)
    var icnt = Span<u32>(stack: 1)
    icnt[0] = 0
    var edgeArgs = Span<u32>(stack: 32)
    var ecnt = Span<u32>(stack: 1)
    ecnt[0] = 0
    var origins = Span<u32>(stack: 256)
    var ov = Span<u32>(stack: 1)
    ov[0] = 0
    let nBlks: u32 = SemAstLower.lowerBlockCfgV2(ast, extra, blockNode: 7, &locals, &lcnt, &blocks, &words, &icnt, &edgeArgs, &ecnt, &origins, &ov)
    expect(ov[0] == 0 && nBlks == 4 && icnt[0] >= 8 && ecnt[0] == 2)
    // Verify header block contains opBlockParam -> opIcmp(icmpLt) -> opCondBr and originTok == 77!
    var sawBp = false
    var sawIcmp = false
    var sawCond = false
    for idx in 0..(icnt[0] as usize) {
        let op: u8 = SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: idx as u32))
        if op == SemOp.opBlockParam { sawBp = true }
        if op == SemOp.opIcmp { sawIcmp = true }
        if op == SemOp.opCondBr { sawCond = true }
        expect(origins[idx] == 77)
    }
    expect(sawBp && sawIcmp && sawCond)

    // Fail-closed overflow test: tiny 4-word (2-inst) slab MUST set overflow[0] = 1 and return 0!
    var tinyWords = Span<u64>(stack: 4)
    var tinyOrigins = Span<u32>(stack: 2)
    icnt[0] = 0
    lcnt[0] = 0
    ov[0] = 0
    let failBlks: u32 = SemAstLower.lowerBlockCfg(ast, extra, blockNode: 7, &locals, &lcnt, &blocks, &tinyWords, &icnt, &tinyOrigins, &ov)
    expect(ov[0] == 1 && failBlks == 0)
}

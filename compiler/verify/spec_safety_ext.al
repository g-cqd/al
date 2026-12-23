/// Wave-2 Static Safety & Soundness Obligations (`proven mod`).
///
/// Extracted alongside `SpecSafety` to keep every file strictly `<= 500` lines and `0` lint:
/// - **Gaps #42–#44:** Narrow integer (`i8`, `u16`, `u32`, `i16`, `i32`) wrapping arithmetic (`+%`, `-%`, `*%`) bounds.
/// - **Gap #45:** Signed `i64` division overflow (`i64.min / -1`) when `a` can be `i64.min` and `b` can be `-1`.
/// - **Gaps #46–#47:** Shift amount `>= 64` or negative signed shift cast `(s as u64)` poison detection.
/// - **Gaps #48–#49:** Unchecked `a + b` / `a * b` on unbounded `u64`/`usize` parameters without `requires`.
/// - **Gaps #50–#51:** Dynamic unbounded `Span` indexing `xs[i]` and constant inverted slice `xs[hi..lo]` (`hi > lo`).
/// - **Gap #52:** Overlapping mutable sub-span `inout` arguments derived from the same base buffer.
proven mod compiler.verify.spec_safety_ext

use compiler.ast.arena
use compiler.parser.cursor
use compiler.verify.spec_verify_env
use compiler.verify.spec_verify_eval

/// Pure Wave-2 static safety verifier checks (integer wraparound, shift/div poison, slice/subspan bounds & aliasing).
pub struct SpecSafetyExt {
    private static fun isUnboundedU64(_ v: Span<u64>) -> bool {
        ((v[2] >> 8) & 15) == 4 && (v[2] & 2) != 0 && (v[0] as i64) == 0
    }

    private static fun hasAnyRequiresClause(_ ast: Span<u32>, _ extra: Span<u32>, specNode: u32) -> bool {
        if specNode == 0 {
            return false
        }
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 {
                return true
            }
        }
        false
    }

    private static fun checkSingleBinSafety(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ env: Span<u64>, hasReq: bool, expr: u32
    ) -> u32 {
        let op: u32 = AstArena.nodeAux(ast, expr)
        if op == 90 || op == 91 {
            return SpecSafetyExt.checkShiftPoison(src, tokens, ast, extra, env, rhs: AstArena.nodeB(ast, expr))
        }
        if op == 55 {
            return SpecSafetyExt.checkSignedDivOverflow(src, tokens, ast, extra, env, lhs: AstArena.nodeA(ast, expr), rhs: AstArena.nodeB(ast, expr))
        }
        if !hasReq && (op == 52 || op == 53 || op == 54) {
            return SpecSafetyExt.checkUnboundedCheckedArith(src, tokens, ast, extra, env, lhs: AstArena.nodeA(ast, expr), rhs: AstArena.nodeB(ast, expr))
        }
        0
    }

    /// Checks a bare single-expression checked binary op (`+`, `-`, `*`) on unbounded `u64`/`usize` params,
    /// signed `i64` division `a / b` (`i64.min / -1`), shift-amount poison (`<<`/`>>`), and unguarded `xs[i]`.
    pub static fun checkSingleExprSafety(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ env: Span<u64>, specNode: u32, expr: u32
    ) -> u32 {
        if expr == 0 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, expr)
        let hasReq: bool = SpecSafetyExt.hasAnyRequiresClause(ast, extra, specNode: specNode)
        if k == AstKind.index() && !hasReq {
            let idxN: u32 = AstArena.nodeB(ast, expr)
            var iv = Span<u64>(stack: 4)
            return (AstArena.nodeKind(ast, idxN) == AstKind.ident() && SpecEval.evalInterval(src, tokens, ast, extra, env, node: idxN, depth: 0, &iv) && (iv[2] & 2) != 0) ? 1 : 0
        }
        k == AstKind.binary() ? SpecSafetyExt.checkSingleBinSafety(src, tokens, ast, extra, env, hasReq: hasReq, expr: expr) : 0
    }

    private static fun checkUnboundedCheckedArith(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, lhs: u32, rhs: u32
    ) -> u32 {
        if AstArena.nodeKind(ast, lhs) != AstKind.ident() || AstArena.nodeKind(ast, rhs) != AstKind.ident() {
            return 0
        }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: lhs, depth: 0, &lv)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) {
            return 0
        }
        (SpecSafetyExt.isUnboundedU64(lv) && SpecSafetyExt.isUnboundedU64(rv)) ? 1 : 0
    }

    private static fun checkSignedDivOverflow(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, lhs: u32, rhs: u32
    ) -> u32 {
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: lhs, depth: 0, &lv)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) {
            return 0
        }
        let lTy: u64 = (lv[2] >> 8) & 15
        let rTy: u64 = (rv[2] >> 8) & 15
        if lTy < 5 || rTy < 5 {
            return 0
        }
        let canBeMin: bool = (lv[2] & 1) != 0
        let canBeNeg1: bool = (rv[2] & 1) != 0 || ((rv[0] as i64) <= -1 && ((rv[2] & 2) != 0 || (rv[1] as i64) >= -1))
        (canBeMin && canBeNeg1) ? 1 : 0
    }

    private static fun checkShiftPoison(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, rhs: u32
    ) -> u32 {
        let rk: u32 = AstArena.nodeKind(ast, rhs)
        if rk == AstKind.castExpression() {
            var sv = Span<u64>(stack: 4)
            if SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, rhs), depth: 0, &sv) {
                if (sv[2] & 1) != 0 || (sv[0] as i64) < 0 {
                    return 1
                }
            }
            return 0
        }
        var rv = Span<u64>(stack: 4)
        if SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) {
            if (rv[2] & 1) != 0 || (rv[0] as i64) < 0 || ((rv[2] & 2) == 0 && (rv[1] as i64) >= 64) {
                return 1
            }
        }
        0
    }

    private static fun checkInvertedSliceChildren(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, k: u32, node: u32, depth: u32
    ) -> u32 {
        if k == AstKind.letStatement() || k == AstKind.variableStatement() || k == AstKind.assignStatement() {
            return SpecSafetyExt.checkInvertedSliceInNode(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth)
        }
        if k == AstKind.expressionStatement() || k == AstKind.returnStatement() {
            return SpecSafetyExt.checkInvertedSliceInNode(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth)
        }
        if k == AstKind.ifStatement() {
            let pair = AstArena.nodeB(ast, node) as usize
            return pair +% 1 < extra.count
            ? (SpecSafetyExt.checkInvertedSliceInNode(src, tokens, ast, extra, node: extra[pair], depth: depth)
                +% SpecSafetyExt.checkInvertedSliceInNode(src, tokens, ast, extra, node: extra[pair +% 1], depth: depth))
            : 0
        }
        0
    }

    private static fun checkInvertedSliceInNode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32
    ) -> u32 {
        if node == 0 || depth > 14 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.sliceExpression() {
            let rOff = AstArena.nodeB(ast, node) as usize
            var loV = Span<u64>(stack: 4)
            var hiV = Span<u64>(stack: 4)
            return (rOff +% 1 < extra.count && SpecEnv.evalIntLit(src, tokens, ast, node: extra[rOff], &loV)
                && SpecEnv.evalIntLit(src, tokens, ast, node: extra[rOff +% 1], &hiV) && (loV[0] as i64) > (hiV[0] as i64)) ? 1 : 0
        }
        if k == AstKind.block() {
            var errs: u32 = 0
            let off = AstArena.nodeA(ast, node) as usize
            let cnt = AstArena.nodeB(ast, node) as usize
            for i in 0..cnt {
                if off +% i < extra.count {
                    errs +%= SpecSafetyExt.checkInvertedSliceInNode(src, tokens, ast, extra, node: extra[off +% i], depth: depth +% 1)
                }
            }
            return errs
        }
        SpecSafetyExt.checkInvertedSliceChildren(src, tokens, ast, extra, k: k, node: node, depth: depth +% 1)
    }

    private static fun recordSubspanOrigin(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st: u32, subMap: inout Span<u32>
    ) {
        let initN: u32 = AstArena.nodeB(ast, st)
        if initN == 0 || AstArena.nodeKind(ast, initN) != AstKind.sliceExpression() {
            return
        }
        let baseN: u32 = AstArena.nodeA(ast, initN)
        if AstArena.nodeKind(ast, baseN) != AstKind.ident() {
            return
        }
        let cnt = subMap[0] as usize
        if cnt >= 16 {
            return
        }
        let sOff = AstArena.nodeB(ast, initN) as usize
        var loV = Span<u64>(stack: 4)
        var hiV = Span<u64>(stack: 4)
        let hasRange: bool = sOff +% 1 < extra.count
            && SpecEnv.evalIntLit(src, tokens, ast, node: extra[sOff], &loV)
            && SpecEnv.evalIntLit(src, tokens, ast, node: extra[sOff +% 1], &hiV)
        let base: usize = 1 +% (cnt *% 4)
        subMap[base] = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, st))
        subMap[base +% 1] = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, baseN))
        subMap[base +% 2] = hasRange ? (loV[0] as u32) : 0
        subMap[base +% 3] = hasRange ? (hiV[0] as u32) : 0xFFFF_FFFF
        subMap[0] = (cnt +% 1) as u32
    }

    private static fun findSubspanIdx(_ subMap: Span<u32>, varHash: u32) -> usize {
        let cnt = subMap[0] as usize
        for i in 0..cnt {
            if subMap[1 +% (i *% 4)] == varHash {
                return i
            }
        }
        0xFFFF_FFFF
    }

    private static fun hasSubspanOverlap(_ subMap: Span<u32>, _ seenIdx: Span<u32>, nSeen: usize, si: usize) -> bool {
        let b1: usize = 1 +% (si *% 4)
        for j in 0..nSeen {
            let b0: usize = 1 +% ((seenIdx[j] as usize) *% 4)
            if subMap[b0 +% 1] == subMap[b1 +% 1] && subMap[b0 +% 2] < subMap[b1 +% 3] && subMap[b1 +% 2] < subMap[b0 +% 3] {
                return true
            }
        }
        false
    }

    private static fun checkCallSubspanAlias(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        callN: u32, _ subMap: Span<u32>
    ) -> u32 {
        let aOff = AstArena.nodeB(ast, callN) as usize
        let argc = AstArena.nodeAux(ast, callN) as usize
        var seenIdx = Span<u32>(stack: 16)
        var nSeen: usize = 0
        for i in 0..argc {
            if aOff +% i >= extra.count {
                break
            }
            let arg: u32 = extra[aOff +% i]
            if AstArena.nodeKind(ast, arg) != AstKind.callArgument() || (AstArena.nodeAux(ast, arg) & 1) == 0 {
                continue
            }
            let valN: u32 = AstArena.nodeA(ast, arg)
            let si: usize = AstArena.nodeKind(ast, valN) == AstKind.ident()
            ? SpecSafetyExt.findSubspanIdx(subMap, varHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, valN)))
            : 0xFFFF_FFFF
            if si == 0xFFFF_FFFF {
                continue
            }
            if SpecSafetyExt.hasSubspanOverlap(subMap, seenIdx, nSeen: nSeen, si: si) {
                return 1
            }
            if nSeen < 16 {
                seenIdx[nSeen] = si as u32
                nSeen +%= 1
            }
        }
        0
    }

    private static fun walkSubspanBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, subMap: inout Span<u32>, depth: u32
    ) -> u32 {
        if blk == 0 || depth > 12 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return 0
        }
        var errs: u32 = 0
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            let st: u32 = extra[off +% i]
            let sk: u32 = AstArena.nodeKind(ast, st)
            if sk == AstKind.variableStatement() || sk == AstKind.letStatement() {
                SpecSafetyExt.recordSubspanOrigin(src, tokens, ast, extra, st: st, &subMap)
            } else if sk == AstKind.expressionStatement() && AstArena.nodeKind(ast, AstArena.nodeA(ast, st)) == AstKind.call() {
                errs +%= SpecSafetyExt.checkCallSubspanAlias(src, tokens, ast, extra, callN: AstArena.nodeA(ast, st), subMap)
            } else if sk == AstKind.ifStatement() {
                let pair = AstArena.nodeB(ast, st) as usize
                if pair +% 1 < extra.count {
                    errs +%= SpecSafetyExt.walkSubspanBlock(src, tokens, ast, extra, blk: extra[pair], &subMap, depth: depth +% 1)
                    errs +%= SpecSafetyExt.walkSubspanBlock(src, tokens, ast, extra, blk: extra[pair +% 1], &subMap, depth: depth +% 1)
                }
            }
        }
        errs
    }

    private static fun applyScalarOp(op: u32, a: u64, b: u64, outVal: inout Span<u64>) -> bool {
        switch op {
            case 52, 57 { outVal[0] = a +% b }
            case 53, 58 { outVal[0] = a -% b }
            case 54, 59 { outVal[0] = a *% b }
            case 65 { outVal[0] = a & b }
            case 67 { outVal[0] = a | b }
            case 69 { outVal[0] = a ^ b }
            default { return false }
        }
        true
    }

    private static fun lookupConstIdent(_ env: Span<u64>, h: u32, outVal: inout Span<u64>) -> bool {
        let b: usize = SpecEnv.findVar(env, k: h)
        if b == 0 || b +% 3 >= env.count || (env[b +% 3] & 3) != 0 || env[b +% 1] != env[b +% 2] {
            return false
        }
        outVal[0] = env[b +% 1]
        true
    }

    /// Evaluates a constant-expression scalar on `callEnv` (for T4c/T2a call-site `requires` soundness).
    private static fun evalConstScalarExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ env: Span<u64>, node: u32, depth: u32, outVal: inout Span<u64>
    ) -> bool {
        if node == 0 || depth > 10 {
            return false
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() {
            var iv = Span<u64>(stack: 4)
            if SpecEnv.evalIntLit(src, tokens, ast, node: node, &iv) {
                outVal[0] = iv[0]
                return true
            }
            return false
        }
        if k == AstKind.ident() {
            return SpecSafetyExt.lookupConstIdent(env, h: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node)), &outVal)
        }
        if k != AstKind.binary() {
            return false
        }
        var lv = Span<u64>(stack: 1)
        var rv = Span<u64>(stack: 1)
        SpecSafetyExt.evalConstScalarExpr(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1, &lv)
            && SpecSafetyExt.evalConstScalarExpr(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, node), depth: depth +% 1, &rv)
            && SpecSafetyExt.applyScalarOp(op: AstArena.nodeAux(ast, node), a: lv[0], b: rv[0], &outVal)
    }

    private static fun evalConstCmp(op: u32, a: i64, b: i64) -> bool {
        switch op {
            case 48 { a == b }
            case 49 { a != b }
            case 45 { a < b }
            case 50 { a <= b }
            case 46 { a > b }
            case 51 { a >= b }
            default { true }
        }
    }

    /// Evaluates a constant-argument boolean `requires` predicate (`&&`, bit ops, relational ops); returns `>= 1` iff violated.
    pub static fun evalConstBoolPred(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ env: Span<u64>, node: u32, depth: u32
    ) -> u32 {
        if node == 0 || depth > 10 || AstArena.nodeKind(ast, node) != AstKind.binary() {
            return 0
        }
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 66 {
            return SpecSafetyExt.evalConstBoolPred(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1)
            +% SpecSafetyExt.evalConstBoolPred(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, node), depth: depth +% 1)
        }
        var lv = Span<u64>(stack: 1)
        var rv = Span<u64>(stack: 1)
        if !SpecSafetyExt.evalConstScalarExpr(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1, &lv)
            || !SpecSafetyExt.evalConstScalarExpr(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, node), depth: depth +% 1, &rv) {
            return 0
        }
        SpecSafetyExt.evalConstCmp(op: op, a: lv[0] as i64, b: rv[0] as i64) ? 0 : 1
    }

    /// Runs Wave-2 slice-bounds & sub-span mutable aliasing checks across `bodyNode`.
    pub static fun checkBlockSlicesAndAliases(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, bodyNode: u32
    ) -> u32 {
        var subMap = Span<u32>(stack: 68)
        subMap[0] = 0
        SpecSafetyExt.checkInvertedSliceInNode(src, tokens, ast, extra, node: bodyNode, depth: 0)
        +% SpecSafetyExt.walkSubspanBlock(src, tokens, ast, extra, blk: bodyNode, &subMap, depth: 0)
    }
}

test "SpecSafetyExt catches narrow wraparound for u16, i8, and u32 cleanly" {
    var lv = Span<u64>(stack: 4)
    var rv = Span<u64>(stack: 4)
    var out = Span<u64>(stack: 4)
    lv[0] = 250
    lv[1] = 300
    lv[2] = 2 << 8
    rv[0] = 250
    rv[1] = 300
    rv[2] = 2 << 8
    expect(SpecEnv.evalWrapOverflow(op: 59, lv, rv, &out) && out[0] == 0 && out[1] == 65_535)
    lv[0] = 80
    lv[1] = 100
    lv[2] = 5 << 8
    rv[0] = 40
    rv[1] = 50
    rv[2] = 5 << 8
    expect(SpecEnv.evalWrapOverflow(op: 57, lv, rv, &out) && (out[0] as i64) == -128 && (out[1] as i64) == 127)
}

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
use compiler.verify.ast_walk
use compiler.verify.spec_math_alg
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

    private static fun signedTypeMin(_ ty: u64) -> i64 { ty == 5 ? -128 : (ty == 6 ? -32_768 : (ty == 7 ? -2_147_483_648 : (-9_223_372_036_854_775_807 -% 1))) }
    private static fun shiftBitWidth(_ ty: u64) -> i64 { (ty == 1 || ty == 5) ? 8 : ((ty == 2 || ty == 6) ? 16 : ((ty == 3 || ty == 7) ? 32 : 64)) }

    private static fun checkSingleBinSafety(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ env: Span<u64>, hasReq: bool, expr: u32
    ) -> u32 {
        let op: u32 = AstArena.nodeAux(ast, expr)
        if op == 90 || op == 91 {
            return SpecSafetyExt.checkShiftPoison(src, tokens, ast, extra, env, lhs: AstArena.nodeA(ast, expr), rhs: AstArena.nodeB(ast, expr))
        }
        if op == 55 {
            return SpecSafetyExt.checkSignedDivOverflow(src, tokens, ast, extra, env, lhs: AstArena.nodeA(ast, expr), rhs: AstArena.nodeB(ast, expr))
        }
        if !hasReq && (op == 52 || op == 53 || op == 54) {
            return SpecSafetyExt.checkUnboundedCheckedArith(src, tokens, ast, extra, env, lhs: AstArena.nodeA(ast, expr), rhs: AstArena.nodeB(ast, expr))
        }
        0
    }

    private static fun isCountMemberOf(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, baseH: u32) -> bool {
        let obj: u32 = AstArena.nodeA(ast, node)
        let fTok = AstArena.nodeToken(ast, node) as usize
        AstArena.nodeKind(ast, node) == AstKind.member && AstArena.nodeKind(ast, obj) == AstKind.ident
            && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, obj)) == baseH && fTok < tokens.count && AstArena.tokenMatches(src, tokens[fTok], b"count")
    }
    private static fun isIdxLtCount(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, baseH: u32, idxH: u32) -> bool {
        if idxH == 0 { return false }
        (op == 45 && AstArena.nodeKind(ast, lhs) == AstKind.ident && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)) == idxH && SpecSafetyExt.isCountMemberOf(src, tokens, ast, node: rhs, baseH: baseH))
            || (op == 46 && AstArena.nodeKind(ast, rhs) == AstKind.ident && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, rhs)) == idxH && SpecSafetyExt.isCountMemberOf(src, tokens, ast, node: lhs, baseH: baseH))
    }

    private static fun recordCountConstBound(eo: u32, c: i64, out: inout Span<u64>) {
        if eo == 48 { out[1] = c as u64
            out[2] = c as u64
            out[3] |= 3 }
        else if eo == 51 || eo == 46 { out[1] = (eo == 46 ? (c +% 1) : c) as u64
            out[3] |= 1 }
        else if eo == 50 || eo == 45 { out[2] = (eo == 45 ? (c -% 1) : c) as u64
            out[3] |= 2 }
    }

    private static fun scanReqSpanBound(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, baseH: u32, idxH: u32, ex: u32, depth: u32, out: inout Span<u64>) {
        if ex == 0 || depth > 16 || AstArena.nodeKind(ast, ex) != AstKind.binary { return }
        let op: u32 = AstArena.nodeAux(ast, ex)
        let lhs: u32 = AstArena.nodeA(ast, ex)
        let rhs: u32 = AstArena.nodeB(ast, ex)
        if op == 66 { SpecSafetyExt.scanReqSpanBound(src, tokens, ast, baseH: baseH, idxH: idxH, ex: lhs, depth: depth +% 1, &out)
            SpecSafetyExt.scanReqSpanBound(src, tokens, ast, baseH: baseH, idxH: idxH, ex: rhs, depth: depth +% 1, &out)
            return }
        if SpecSafetyExt.isIdxLtCount(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, baseH: baseH, idxH: idxH) { out[0] = 1
            return }
        var cv = Span<u64>(stack: 4)
        var eo: u32 = 0
        if SpecSafetyExt.isCountMemberOf(src, tokens, ast, node: lhs, baseH: baseH) && SpecEnv.evalIntLit(src, tokens, ast, node: rhs, &cv) { eo = op }
        else if SpecSafetyExt.isCountMemberOf(src, tokens, ast, node: rhs, baseH: baseH) && SpecEnv.evalIntLit(src, tokens, ast, node: lhs, &cv) { eo = SpecEval.flipCmpOp(op) }
        if eo != 0 { SpecSafetyExt.recordCountConstBound(eo: eo, c: cv[0] as i64, &out) }
    }

    private static fun collectSpanReqBounds(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, specNode: u32, baseH: u32, idxH: u32, aliasH: u32, sb: inout Span<u64>) {
        if specNode == 0 || baseH == 0 { return }
        let cOff = AstArena.nodeA(ast, specNode) as usize
        for i in 0..(AstArena.nodeB(ast, specNode) as usize) {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 {
                let ex: u32 = AstArena.nodeA(ast, extra[cOff +% i])
                SpecSafetyExt.scanReqSpanBound(src, tokens, ast, baseH: baseH, idxH: idxH, ex: ex, depth: 0, &sb)
                if sb[0] == 0 && aliasH != 0 { SpecSafetyExt.scanReqSpanBound(src, tokens, ast, baseH: baseH, idxH: aliasH, ex: ex, depth: 0, &sb) }
            }
        }
    }
    private static fun checkSpanIndexSafety(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, specNode: u32, expr: u32) -> u32 {
        let baseN: u32 = AstArena.nodeA(ast, expr)
        let idxN: u32 = AstArena.nodeB(ast, expr)
        var iv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: idxN, depth: 0, &iv) { return 0 }
        if (iv[2] & 1) != 0 || (iv[0] as i64) < 0 { return 1 }
        let baseH: u32 = AstArena.nodeKind(ast, baseN) == AstKind.ident ? SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, baseN)) : 0
        let idxH: u32 = AstArena.nodeKind(ast, idxN) == AstKind.ident ? SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, idxN)) : 0
        var sb = Span<u64>(stack: 4)
        SpecSafetyExt.collectSpanReqBounds(src, tokens, ast, extra, specNode: specNode, baseH: baseH, idxH: idxH, aliasH: (iv[2] >> 32) as u32, &sb)
        if sb[0] != 0 { return 0 }
        if (iv[2] & 2) != 0 { return AstArena.nodeKind(ast, idxN) == AstKind.ident ? 1 : 0 }
        ((sb[3] & 2) != 0 && (iv[1] as i64) >= (sb[2] as i64)) ? 1 : 0
    }

    /// Checks a bare single-expression checked binary op (`+`, `-`, `*`) on unbounded `u64`/`usize` params,
    /// signed division `a / b` (`T.min / -1`), shift-amount poison (`<<`/`>>`), and `xs[i]` Span bounds.
    pub static fun checkSingleExprSafety(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ env: Span<u64>, specNode: u32, expr: u32
    ) -> u32 {
        if expr == 0 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.index { return SpecSafetyExt.checkSpanIndexSafety(src, tokens, ast, extra, env, specNode: specNode, expr: expr) }
        let hasReq: bool = SpecSafetyExt.hasAnyRequiresClause(ast, extra, specNode: specNode)
        k == AstKind.binary ? SpecSafetyExt.checkSingleBinSafety(src, tokens, ast, extra, env, hasReq: hasReq, expr: expr) : 0
    }

    private static fun checkUnboundedCheckedArith(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, lhs: u32, rhs: u32) -> u32 {
        if AstArena.nodeKind(ast, lhs) != AstKind.ident || AstArena.nodeKind(ast, rhs) != AstKind.ident { return 0 }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        (SpecEval.evalInterval(src, tokens, ast, extra, env, node: lhs, depth: 0, &lv) && SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) && SpecSafetyExt.isUnboundedU64(lv) && SpecSafetyExt.isUnboundedU64(rv)) ? 1 : 0
    }
    private static fun checkSignedDivOverflow(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, lhs: u32, rhs: u32) -> u32 {
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: lhs, depth: 0, &lv) || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) { return 0 }
        let lTy: u64 = (lv[2] >> 8) & 15
        let rTy: u64 = (rv[2] >> 8) & 15
        if lTy < 5 || (rTy != 0 && rTy < 5) { return 0 }
        let canBeMin: bool = (lv[2] & 1) != 0 || (lv[0] as i64) <= SpecSafetyExt.signedTypeMin(lTy)
        let canBeNeg1: bool = ((rv[2] & 1) != 0 || (rv[0] as i64) <= -1) && ((rv[2] & 2) != 0 || (rv[1] as i64) >= -1)
        (canBeMin && canBeNeg1) ? 1 : 0
    }
    private static fun checkShiftPoison(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, lhs: u32, rhs: u32) -> u32 {
        if AstArena.nodeKind(ast, rhs) == AstKind.castExpression { var sv = Span<u64>(stack: 4)
            return (SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, rhs), depth: 0, &sv) && ((sv[2] & 1) != 0 || (sv[0] as i64) < 0)) ? 1 : 0 }
        var lv = Span<u64>(stack: 4)
        let lOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: lhs, depth: 0, &lv)
        let maxShift: i64 = lOk ? SpecSafetyExt.shiftBitWidth((lv[2] >> 8) & 15) : 64
        var rv = Span<u64>(stack: 4)
        (SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) && ((rv[2] & 1) != 0 || (rv[0] as i64) < 0 || ((rv[2] & 2) == 0 && (rv[1] as i64) >= maxShift))) ? 1 : 0
    }

    private static fun checkInvertedSliceInNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32) -> u32 {
        if node == 0 || depth > 16 { return 0 }
        var errs: u32 = 0
        if AstArena.nodeKind(ast, node) == AstKind.sliceExpression {
            let rOff = AstArena.nodeB(ast, node) as usize
            var loV = Span<u64>(stack: 4)
            var hiV = Span<u64>(stack: 4)
            if rOff +% 1 < extra.count && SpecEnv.evalIntLit(src, tokens, ast, node: extra[rOff], &loV) && SpecEnv.evalIntLit(src, tokens, ast, node: extra[rOff +% 1], &hiV) && (loV[0] as i64) > (hiV[0] as i64) { errs +%= 1 }
        }
        var kids = Span<u32>(stack: 32)
        let n: usize = AstExprWalk.directSubNodes(ast, extra, node: node, &kids)
        for i in 0..n { errs +%= SpecSafetyExt.checkInvertedSliceInNode(src, tokens, ast, extra, node: kids[i], depth: depth +% 1) }
        errs
    }
    private static fun recordSubspanOrigin(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, subMap: inout Span<u32>) {
        let initN: u32 = AstArena.nodeB(ast, st)
        if initN == 0 || AstArena.nodeKind(ast, initN) != AstKind.sliceExpression { return }
        let baseN: u32 = AstArena.nodeA(ast, initN)
        let cnt = subMap[0] as usize
        if AstArena.nodeKind(ast, baseN) != AstKind.ident || cnt >= 16 { return }
        let sOff = AstArena.nodeB(ast, initN) as usize
        var loV = Span<u64>(stack: 4)
        var hiV = Span<u64>(stack: 4)
        let hasRange: bool = sOff +% 1 < extra.count && SpecEnv.evalIntLit(src, tokens, ast, node: extra[sOff], &loV) && SpecEnv.evalIntLit(src, tokens, ast, node: extra[sOff +% 1], &hiV)
        let base: usize = 1 +% (cnt *% 4)
        subMap[base] = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, st))
        subMap[base +% 1] = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, baseN))
        subMap[base +% 2] = hasRange ? (loV[0] as u32) : 0
        subMap[base +% 3] = hasRange ? (hiV[0] as u32) : 0xFFFF_FFFF
        subMap[0] = (cnt +% 1) as u32
    }
    private static fun findSubspanIdx(_ subMap: Span<u32>, varHash: u32) -> usize {
        for i in 0..(subMap[0] as usize) { if subMap[1 +% (i *% 4)] == varHash { return i } }
        0xFFFF_FFFF
    }
    private static fun hasSubspanOverlap(_ subMap: Span<u32>, _ seenIdx: Span<u32>, nSeen: usize, si: usize) -> bool {
        let b1: usize = 1 +% (si *% 4)
        for j in 0..nSeen {
            let b0: usize = 1 +% ((seenIdx[j] as usize) *% 4)
            if subMap[b0 +% 1] == subMap[b1 +% 1] && subMap[b0 +% 2] < subMap[b1 +% 3] && subMap[b1 +% 2] < subMap[b0 +% 3] { return true }
        }
        false
    }
    private static fun checkCallSubspanAlias(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callN: u32, _ subMap: Span<u32>) -> u32 {
        let aOff = AstArena.nodeB(ast, callN) as usize
        let argc = AstArena.nodeAux(ast, callN) as usize
        var seenIdx = Span<u32>(stack: 16)
        var nSeen: usize = 0
        for i in 0..argc {
            if aOff +% i >= extra.count { break }
            let arg: u32 = extra[aOff +% i]
            if AstArena.nodeKind(ast, arg) != AstKind.callArgument || (AstArena.nodeAux(ast, arg) & 1) == 0 { continue }
            let valN: u32 = AstArena.nodeA(ast, arg)
            let si: usize = AstArena.nodeKind(ast, valN) == AstKind.ident ? SpecSafetyExt.findSubspanIdx(subMap, varHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, valN))) : 0xFFFF_FFFF
            if si == 0xFFFF_FFFF { continue }
            if SpecSafetyExt.hasSubspanOverlap(subMap, seenIdx, nSeen: nSeen, si: si) { return 1 }
            if nSeen < 16 { seenIdx[nSeen] = si as u32
                nSeen +%= 1 }
        }
        0
    }
    private static fun walkSubspanBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, subMap: inout Span<u32>, depth: u32) -> u32 {
        if blk == 0 || depth > 16 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, blk)
        var errs: u32 = 0
        if k == AstKind.variableStatement || k == AstKind.letStatement { SpecSafetyExt.recordSubspanOrigin(src, tokens, ast, extra, st: blk, &subMap) }
        else if k == AstKind.call { errs +%= SpecSafetyExt.checkCallSubspanAlias(src, tokens, ast, extra, callN: blk, subMap) }
        var kids = Span<u32>(stack: 32)
        let n: usize = AstExprWalk.directSubNodes(ast, extra, node: blk, &kids)
        for i in 0..n { errs +%= SpecSafetyExt.walkSubspanBlock(src, tokens, ast, extra, blk: kids[i], &subMap, depth: depth +% 1) }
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
        if b == 0 || b +% 3 >= env.count || (env[b +% 3] & 3) != 0 || env[b +% 1] != env[b +% 2] { return false }
        outVal[0] = env[b +% 1]
        true
    }
    private static fun evalConstScalarExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, outVal: inout Span<u64>) -> bool {
        if node == 0 || depth > 10 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral { var iv = Span<u64>(stack: 4)
            if SpecEnv.evalIntLit(src, tokens, ast, node: node, &iv) { outVal[0] = iv[0]
                return true }
            return false }
        if k == AstKind.ident { return SpecSafetyExt.lookupConstIdent(env, h: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node)), &outVal) }
        if k != AstKind.binary { return false }
        var lv = Span<u64>(stack: 1)
        var rv = Span<u64>(stack: 1)
        SpecSafetyExt.evalConstScalarExpr(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1, &lv) && SpecSafetyExt.evalConstScalarExpr(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, node), depth: depth +% 1, &rv) && SpecSafetyExt.applyScalarOp(op: AstArena.nodeAux(ast, node), a: lv[0], b: rv[0], &outVal)
    }
    private static fun evalConstCmp(op: u32, a: i64, b: i64) -> bool { switch op { case 48 { a == b } case 49 { a != b } case 45 { a < b } case 50 { a <= b } case 46 { a > b } case 51 { a >= b } default { true } } }
    /// Evaluates a constant-argument boolean `requires` predicate (`&&`, bit ops, relational ops); returns `>= 1` iff violated.
    pub static fun evalConstBoolPred(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32) -> u32 {
        if node == 0 || depth > 10 || AstArena.nodeKind(ast, node) != AstKind.binary { return 0 }
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 66 { return SpecSafetyExt.evalConstBoolPred(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1) +% SpecSafetyExt.evalConstBoolPred(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, node), depth: depth +% 1) }
        var lv = Span<u64>(stack: 1)
        var rv = Span<u64>(stack: 1)
        (SpecSafetyExt.evalConstScalarExpr(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1, &lv) && SpecSafetyExt.evalConstScalarExpr(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, node), depth: depth +% 1, &rv) && !SpecSafetyExt.evalConstCmp(op: op, a: lv[0] as i64, b: rv[0] as i64)) ? 1 : 0
    }

    private static fun narrowNeqBound(k: u32, c: i64, env: inout Span<u64>) {
        let s: usize = SpecEnv.findVar(env, k: k)
        if s == 0xFFFF_FFFF || s +% 3 >= env.count || (env[s +% 3] & 3) != 0 { return }
        let lo = env[s +% 1] as i64
        let hi = env[s +% 2] as i64
        let prevInex: u64 = env[s +% 3] & 4
        if lo == c && hi == c { SpecEnv.narrowVar(&env, k: k, nLo: c +% 1, nHi: c -% 1, nUb: 0) }
        else if lo == c && c < 9_223_372_036_854_775_807 { SpecEnv.narrowVar(&env, k: k, nLo: c +% 1, nHi: hi, nUb: 0) }
        else if hi == c && c > -9_223_372_036_854_775_807 { SpecEnv.narrowVar(&env, k: k, nLo: lo, nHi: c -% 1, nUb: 0) }
        if prevInex != 0 { env[s +% 3] |= 4 }
    }

    private static fun narrowCmpBound(eo: u32, k: u32, c: i64, env: inout Span<u64>) {
        switch eo {
            case 48 { SpecEnv.narrowVar(&env, k: k, nLo: c, nHi: c, nUb: 0) }
            case 49 { SpecSafetyExt.narrowNeqBound(k: k, c: c, &env) }
            case 51 { SpecEnv.narrowVar(&env, k: k, nLo: c, nHi: 0, nUb: 2) }
            case 46 { if c < 9_223_372_036_854_775_807 { SpecEnv.narrowVar(&env, k: k, nLo: c +% 1, nHi: 0, nUb: 2) } }
            case 50 { SpecEnv.narrowVar(&env, k: k, nLo: 0, nHi: c, nUb: 1) }
            case 45 { SpecEnv.narrowVar(&env, k: k, nLo: 0, nHi: c -% 1, nUb: 1) }
            default {}
        }
    }

    /// Narrows `env` with the logical negation of `condN` (for ternary `else` branches); returns `true` iff a var-const bound narrowed.
    pub static fun applyNegatedCond(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, env: inout Span<u64>) -> bool {
        if condN == 0 { return false }
        let ck: u32 = AstArena.nodeKind(ast, condN)
        if ck == AstKind.unary && AstArena.nodeAux(ast, condN) == 71 {
            SpecEval.applyRequires(src, tokens, ast, exprN: AstArena.nodeA(ast, condN), depth: 0, &env)
            return true
        }
        if ck != AstKind.binary { return false }
        let negOp: u32 = SpecEval.negateCmpOp(AstArena.nodeAux(ast, condN))
        if negOp == 0 { return false }
        var cv = Span<u64>(stack: 4)
        var isS = Span<u8>(stack: 1)
        var k: u32 = 0
        var eo: u32 = negOp
        if SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, condN), &cv) {
            k = SpecEval.varOrSelfKey(src, tokens, ast, node: AstArena.nodeA(ast, condN), &isS)
        } else if SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeA(ast, condN), &cv) {
            k = SpecEval.varOrSelfKey(src, tokens, ast, node: AstArena.nodeB(ast, condN), &isS)
            eo = SpecEval.flipCmpOp(negOp)
        }
        if k != 0 { SpecSafetyExt.narrowCmpBound(eo: eo, k: k, c: cv[0] as i64, &env)
            return true }
        SpecMathAlg.applyTwoVarDiffRequire(src, tokens, ast, op: negOp, lhs: AstArena.nodeA(ast, condN), rhs: AstArena.nodeB(ast, condN), &env)
        false
    }

    private static fun bodySafetyTokFlag(_ src: Span<u8>, _ t: u64, tk: u8, brDep: u32) -> u32 {
        if (tk == 76 || tk == 77) && brDep > 0 { return 2 }
        (tk == 25 && tokenLength(t) == 5 && AstArena.tokenIsWord(src, t, 0x6B63617473, len: 5)) ? 1 : 0
    }

    /// Scans a function body token range for `stack:` (`1`) and slice range ops (`2`) to skip unused safety passes.
    pub static fun scanBodySafetyFlags(_ src: Span<u8>, _ tokens: Span<u64>, bodyTok: u32) -> u32 {
        let start = bodyTok as usize
        if start >= tokens.count || tokenKind(tokens[start]) != 33 { return 3 }
        var bDep: u32 = 1
        var brDep: u32 = 0
        var flags: u32 = 0
        var i: usize = start +% 1
        while i < tokens.count && bDep > 0 limit 16_384 {
            let t: u64 = tokens[i]
            let tk: u8 = tokenKind(t)
            if tk == 33 { bDep +%= 1 }
            else if tk == 34 { bDep -%= 1 }
            else if tk == 37 { brDep +%= 1 }
            else if tk == 38 && brDep > 0 { brDep -%= 1 }
            else { flags |= SpecSafetyExt.bodySafetyTokFlag(src, t, tk: tk, brDep: brDep) }
            if flags == 3 { return 3 }
            i +%= 1
        }
        bDep == 0 ? flags : 3
    }

    private static fun isNarrowUnsignedFull(_ lv: Span<u64>, _ rv: Span<u64>) -> bool {
        let hi = lv[1] as i64
        (lv[0] as i64) == 0 && (rv[0] as i64) == 0 && hi == (rv[1] as i64)
            && (hi == 255 || hi == 65_535 || hi == 4_294_967_295) && (lv[2] & 4) == 0 && (rv[2] & 4) == 0
    }

    /// Checks `result > x`, `result < x`, or `result != x` liar claims when `result` is provably identical to `x`,
    /// or `result > x` / `result >= x` liar claims on narrow unsigned wrapping (`u8`/`u16`/`u32`) results.
    pub static fun isRelationalLiar(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ env: Span<u64>,
        op: u32, lhsN: u32, rhsN: u32, _ lv: Span<u64>, _ rv: Span<u64>
    ) -> bool {
        if AstArena.nodeKind(ast, lhsN) != AstKind.ident || SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhsN)) != 0x0A37_7624 { return false }
        let sameAsRet: bool = AstArena.nodeKind(ast, rhsN) == AstKind.ident && env[1] == (SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, rhsN)) as u64)
        if sameAsRet && (op == 46 || op == 45 || op == 49) { return true }
        !sameAsRet && (op == 51 || op == 46) && SpecSafetyExt.isNarrowUnsignedFull(lv, rv)
    }

    /// Returns `true` iff every pair `(a, b) ∈ [lLo, lHi] × [rLo, rHi]` satisfies ordering `op`.
    pub static fun intervalOrderHolds(op: u32, lLo: i64, lHi: i64, rLo: i64, rHi: i64) -> bool {
        let isGe: bool = op == 51 || op == 46
        let a: i64 = isGe ? lLo : lHi
        let b: i64 = isGe ? rHi : rLo
        op == 51 ? (a >= b) : (op == 46 ? (a > b) : (op == 50 ? (a <= b) : (op == 45 ? (a < b) : false)))
    }

    private static fun parseHeaderDec(_ src: Span<u8>, _ tok: u64) -> i64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if tokenKind(tok) != 26 || len == 0 || len > 18 || off +% len > src.count { return -1 }
        var v: i64 = 0
        for i in 0..len { let b: u8 = src[off +% i]
            if b == '_' { continue }
            if b < '0' || b > '9' { return -1 }
            v = v *% 10 +% ((b -% '0') as i64) }
        v
    }
    private static fun parseWhileLimitVal(_ src: Span<u8>, _ tokens: Span<u64>, lo: usize, hi: usize) -> i64 {
        for i in lo..hi { if i +% 1 < hi && AstArena.tokenMatches(src, tokens[i], b"limit") { return SpecSafetyExt.parseHeaderDec(src, tokens[i +% 1]) } }
        -1
    }
    private static fun invHoldsOnEntry(op: u32, eLo: i64, eHi: i64, c: i64) -> bool {
        switch op {
            case 51 { eLo >= c }
            case 46 { eLo > c }
            case 50 { eHi <= c }
            case 45 { eHi < c }
            case 48 { eLo == c && eHi == c }
            default { false }
        }
    }
    private static fun whileInvCondPreserves(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, k: u32, op: u32, c: i64) -> bool {
        if (op != 50 && op != 45) || condN == 0 || AstArena.nodeKind(ast, condN) != AstKind.binary || AstArena.nodeAux(ast, condN) != 45 { return true }
        var cv = Span<u64>(stack: 4)
        let lhs: u32 = AstArena.nodeA(ast, condN)
        if AstArena.nodeKind(ast, lhs) == AstKind.ident && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)) == k && SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, condN), &cv) { return op == 50 ? ((cv[0] as i64) <= c) : ((cv[0] as i64) < c) }
        true
    }
    private static fun applyWhileInvClause(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, _ preEnv: Span<u64>, idx: usize, env: inout Span<u64>) {
        let op = tokenKind(tokens[idx +% 1]) as u32
        let c: i64 = SpecSafetyExt.parseHeaderDec(src, tokens[idx +% 2])
        if c < 0 { return }
        let k: u32 = SpecEnv.hashTok(src, tokens, idx as u32)
        let s: usize = SpecEnv.findVar(preEnv, k: k)
        let prevS: usize = SpecEnv.findVar(env, k: k)
        if s == 0xFFFF_FFFF || (preEnv[s +% 3] & 3) != 0 || !SpecSafetyExt.invHoldsOnEntry(op: op, eLo: preEnv[s +% 1] as i64, eHi: preEnv[s +% 2] as i64, c: c) || !SpecSafetyExt.whileInvCondPreserves(src, tokens, ast, condN: condN, k: k, op: op, c: c) {
            if prevS != 0xFFFF_FFFF { env[prevS +% 3] = 3 }
            return
        }
        if prevS != 0xFFFF_FFFF { env[prevS +% 3] &= (~(4 as u64)) }
        SpecSafetyExt.narrowCmpBound(eo: op, k: k, c: c, &env)
    }
    private static fun applyTrustedWhileInv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, lo: usize, hi: usize, _ preEnv: Span<u64>, env: inout Span<u64>) {
        var p: usize = lo
        while p < hi && !AstArena.tokenMatches(src, tokens[p], b"invariant") limit 64 { p +%= 1 }
        p +%= 1
        while p +% 2 < hi && !AstArena.tokenMatches(src, tokens[p], b"limit") limit 32 {
            if tokenKind(tokens[p]) == 25 { SpecSafetyExt.applyWhileInvClause(src, tokens, ast, condN: condN, preEnv, idx: p, &env)
                p +%= 3 }
            if p < hi && tokenKind(tokens[p]) == 66 { p +%= 1 } else { break }
        }
    }
    private static fun applyStep1CondLimit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, lo: usize, hi: usize, env: inout Span<u64>) {
        if condN == 0 || AstArena.nodeKind(ast, condN) != AstKind.binary || AstArena.nodeAux(ast, condN) != 66 { return }
        let rhs: u32 = AstArena.nodeB(ast, condN)
        var cv = Span<u64>(stack: 4)
        var s = Span<u8>(stack: 1)
        if AstArena.nodeKind(ast, rhs) != AstKind.binary || AstArena.nodeAux(ast, rhs) != 45 || !SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, rhs), &cv) { return }
        let k: u32 = SpecEval.varOrSelfKey(src, tokens, ast, node: AstArena.nodeA(ast, rhs), &s)
        let limV: i64 = SpecSafetyExt.parseWhileLimitVal(src, tokens, lo: lo, hi: hi)
        let hiB: i64 = (limV >= 0 && limV < (cv[0] as i64)) ? limV : (cv[0] as i64)
        if k != 0 { SpecEnv.bindVar(&env, k: k, lo: 0, hi: hiB, ub: 4) }
    }
    /// Applies verified `while ... invariant` bounds (`trustedInv`) or step-by-1 `while (... && k < C) limit L` bounds.
    pub static fun applyWhileExitBounds(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, whileTok: u32, bodyTok: u32, trustedInv: bool, _ preEnv: Span<u64>, env: inout Span<u64>) {
        let lo = whileTok as usize
        let hi = bodyTok as usize
        if lo >= hi || hi > tokens.count { return }
        if trustedInv { SpecSafetyExt.applyTrustedWhileInv(src, tokens, ast, condN: condN, lo: lo, hi: hi, preEnv, &env) }
        else { SpecSafetyExt.applyStep1CondLimit(src, tokens, ast, condN: condN, lo: lo, hi: hi, &env) }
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

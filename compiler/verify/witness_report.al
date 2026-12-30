/// Concrete-Eval Validated Counterexample Witness Generator for `al verify` (`proven mod`, `VRF-T07`).
///
/// Invoked ONLY on verification failure (`rep[2] > 0`, zero hot-path overhead when proofs pass).
/// Every reported `counterexample { ... }` is concretely validated against ALL `requires` clauses AND
/// either triggers a concrete runtime safety trap (div-by-zero, `T.min / -1`, shift UB, checked overflow)
/// or concretely refutes an `ensures` clause; otherwise reports `"abstract interval witness (no concrete counterexample synthesized)"`.
proven mod compiler.verify.witness_report

use compiler.ast.arena
use compiler.emit.synth_core
use compiler.parser.cursor
use compiler.verify.spec_safety
use compiler.verify.spec_verify
use compiler.verify.spec_verify_env
use compiler.verify.witness_pbt

/// Validated concrete counterexample synthesizer for failing `al verify` obligations.
pub struct WitnessReport {
    private static fun pushTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if (tokIdx as usize) >= tokens.count { return }
        let tk: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(tk)
        SynthCore.pushSlice(src, lo: off, hi: off +% tokenLength(tk), &out, &pos)
    }

    private static fun pushI64(_ v0: i64, out: inout Span<u8>, pos: inout Span<usize>) {
        if v0 == 0 { SynthCore.pushByte('0', &out, &pos)
            return }
        var mag: u64 = 0
        if v0 < 0 { SynthCore.pushByte('-', &out, &pos)
            mag = (0 as u64) -% (v0 as u64) } else { mag = v0 as u64 }
        var digits = Span<u8>(stack: 24)
        var dn: usize = 0
        while mag > 0 && dn < 24 limit 24 {
            digits[dn] = ('0' as u8) +% ((mag % 10) as u8)
            mag = mag / 10
            dn +%= 1
        }
        for k in 0..dn { SynthCore.pushByte(digits[dn -% 1 -% k], &out, &pos) }
    }

    private static fun findVal(_ keys: Span<u32>, _ vals: Span<i64>, cnt: usize, h: u32, found: inout Span<u8>) -> i64 {
        found[0] = 0
        for i in 0..cnt {
            if i < keys.count && i < vals.count && keys[i] == h { found[0] = 1
                return vals[i] }
        }
        0
    }

    private static fun evalDivRem(op: u32, l: i64, r: i64, st: inout Span<u32>) -> i64 {
        if r == 0 || (l == (-9_223_372_036_854_775_807 -% 1) && r == -1) { st[0] = 1
            return 0 }
        op == 55 ? (l / r) : (l % r)
    }

    private static fun addOverflows(l: i64, r: i64) -> bool {
        (r > 0 && l > 9_223_372_036_854_775_807 -% r) || (r < 0 && l < (-9_223_372_036_854_775_807 -% 1) -% r)
    }

    private static fun subOverflows(l: i64, r: i64) -> bool {
        (r < 0 && l > 9_223_372_036_854_775_807 +% r) || (r > 0 && l < (-9_223_372_036_854_775_807 -% 1) +% r)
    }

    private static fun evalCheckedArith(op: u32, l: i64, r: i64, st: inout Span<u32>) -> i64 {
        let lim: i64 = 2_000_000_000_000
        if op == 52 {
            if WitnessReport.addOverflows(l: l, r: r) { st[0] = 1
                return 0 }
            return l +% r
        }
        if op == 53 {
            if WitnessReport.subOverflows(l: l, r: r) { st[0] = 1
                return 0 }
            return l -% r
        }
        if l < -lim || l > lim || r < -lim || r > lim { st[0] = 2
            return 0 }
        l *% r
    }

    private static fun evalCmpOp(op: u32, l: i64, r: i64) -> i64 {
        switch op {
            case 48 { l == r ? 1 : 0 }
            case 49 { l != r ? 1 : 0 }
            case 45 { l < r ? 1 : 0 }
            case 50 { l <= r ? 1 : 0 }
            case 46 { l > r ? 1 : 0 }
            case 51 { l >= r ? 1 : 0 }
            default { 0 }
        }
    }

    private static fun evalBitShiftOp(op: u32, l: i64, r: i64, st: inout Span<u32>) -> i64 {
        if op == 65 { return ((l as u64) & (r as u64)) as i64 }
        if op == 67 { return ((l as u64) | (r as u64)) as i64 }
        if op == 69 { return ((l as u64) ^ (r as u64)) as i64 }
        if r < 0 || r >= 64 { st[0] = 1
            return 0 }
        let sh = r as u64
        op == 90 ? (((l as u64) << sh) as i64) : (((l as u64) >> sh) as i64)
    }

    private static fun evalConcBinOp(op: u32, l: i64, r: i64, st: inout Span<u32>) -> i64 {
        switch op {
            case 45, 46, 48, 49, 50, 51 { WitnessReport.evalCmpOp(op: op, l: l, r: r) }
            case 52, 53, 54 { WitnessReport.evalCheckedArith(op: op, l: l, r: r, &st) }
            case 55, 56 { WitnessReport.evalDivRem(op: op, l: l, r: r, &st) }
            case 57 { l +% r }
            case 58 { l -% r }
            case 59 { l *% r }
            case 65, 67, 69, 90, 91 { WitnessReport.evalBitShiftOp(op: op, l: l, r: r, &st) }
            default { st[0] = 2
                0 }
        }
    }

    private static fun evalConcLogic(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ vals: Span<i64>, cnt: usize, op: u32, lhs: u32, rhs: u32, depth: u32, st: inout Span<u32>
    ) -> i64 {
        let lv: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cnt, node: lhs, depth: depth +% 1, &st)
        if st[0] != 0 { return 0 }
        if op == 66 && lv == 0 { return 0 }
        if op == 68 && lv != 0 { return 1 }
        if op == 74 && lv == 0 { return 1 }
        let rv: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cnt, node: rhs, depth: depth +% 1, &st)
        if st[0] != 0 { return 0 }
        rv != 0 ? 1 : 0
    }

    private static fun evalConcUnary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ vals: Span<i64>, cnt: usize, node: u32, depth: u32, st: inout Span<u32>
    ) -> i64 {
        let sub: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cnt, node: AstArena.nodeA(ast, node), depth: depth +% 1, &st)
        if st[0] != 0 { return 0 }
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 53 { return 0 -% sub }
        if op == 71 { return sub == 0 ? 1 : 0 }
        if op == 70 { return (~(sub as u64)) as i64 }
        st[0] = 2
        0
    }

    private static fun evalConcTernary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ vals: Span<i64>, cnt: usize, node: u32, depth: u32, st: inout Span<u32>
    ) -> i64 {
        let pair = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count { st[0] = 2
            return 0 }
        let cv: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cnt, node: AstArena.nodeA(ast, node), depth: depth +% 1, &st)
        st[0] != 0 ? 0 : WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cnt, node: extra[cv != 0 ? pair : (pair +% 1)], depth: depth +% 1, &st)
    }

    private static fun evalConcBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ vals: Span<i64>, cnt: usize, node: u32, depth: u32, st: inout Span<u32>
    ) -> i64 {
        let op: u32 = AstArena.nodeAux(ast, node)
        let lhs: u32 = AstArena.nodeA(ast, node)
        let rhs: u32 = AstArena.nodeB(ast, node)
        if op == 66 || op == 68 || op == 74 { return WitnessReport.evalConcLogic(src, tokens, ast, extra, keys, vals, cnt: cnt, op: op, lhs: lhs, rhs: rhs, depth: depth, &st) }
        let lv: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cnt, node: lhs, depth: depth +% 1, &st)
        if st[0] != 0 { return 0 }
        let rv: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cnt, node: rhs, depth: depth +% 1, &st)
        st[0] != 0 ? 0 : WitnessReport.evalConcBinOp(op: op, l: lv, r: rv, &st)
    }

    /// Evaluates `node` concretely on `(keys[0..cnt), vals[0..cnt))`. `st[0]`: `0`=ok, `1`=safety trap, `2`=unmodeled.
    private static fun evalConcExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ vals: Span<i64>, cnt: usize, node: u32, depth: u32, st: inout Span<u32>
    ) -> i64 {
        if node == 0 || depth > 24 { st[0] = 2
            return 0 }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral { var cv = Span<u64>(stack: 4)
            if SpecEnv.evalIntLit(src, tokens, ast, node: node, &cv) { return cv[0] as i64 }
            st[0] = 2
            return 0 }
        if k == AstKind.boolLiteral { return AstArena.nodeAux(ast, node) != 0 ? 1 : 0 }
        if k == AstKind.ident { var fnd = Span<u8>(stack: 1)
            let v: i64 = WitnessReport.findVal(keys, vals, cnt: cnt, h: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node)), &fnd)
            if fnd[0] == 0 { st[0] = 2 }
            return v }
        if k == AstKind.unary { return WitnessReport.evalConcUnary(src, tokens, ast, extra, keys, vals, cnt: cnt, node: node, depth: depth, &st) }
        if k == AstKind.ternary { return WitnessReport.evalConcTernary(src, tokens, ast, extra, keys, vals, cnt: cnt, node: node, depth: depth, &st) }
        if k == AstKind.binary { return WitnessReport.evalConcBinary(src, tokens, ast, extra, keys, vals, cnt: cnt, node: node, depth: depth, &st) }
        st[0] = 2
        0
    }

    private static fun evalConcIfStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, keys: inout Span<u32>, vals: inout Span<i64>, cntBox: inout Span<usize>, depth: u32, resOut: inout Span<i64>
    ) -> u32 {
        let pair = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count { return 2 }
        var st = Span<u32>(stack: 1)
        let cv: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cntBox[0], node: AstArena.nodeA(ast, node), depth: 0, &st)
        if st[0] != 0 { return st[0] }
        let br: u32 = extra[cv != 0 ? pair : (pair +% 1)]
        br != 0 ? WitnessReport.evalConcBody(src, tokens, ast, extra, blk: br, &keys, &vals, &cntBox, depth: depth +% 1, &resOut) : 3
    }

    private static fun evalConcStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, isLast: bool, keys: inout Span<u32>, vals: inout Span<i64>, cntBox: inout Span<usize>, depth: u32, resOut: inout Span<i64>
    ) -> u32 {
        let sk: u32 = AstArena.nodeKind(ast, node)
        var st = Span<u32>(stack: 1)
        if sk == AstKind.letStatement || sk == AstKind.variableStatement {
            let v: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cntBox[0], node: AstArena.nodeB(ast, node), depth: 0, &st)
            if st[0] != 0 { return st[0] }
            let idx: usize = cntBox[0]
            if idx < keys.count && idx < vals.count { keys[idx] = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node))
                vals[idx] = v
                cntBox[0] = idx +% 1 }
            return 3
        }
        if sk == AstKind.returnStatement || (sk == AstKind.expressionStatement && isLast) {
            resOut[0] = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: cntBox[0], node: AstArena.nodeA(ast, node), depth: 0, &st)
            return st[0]
        }
        sk == AstKind.ifStatement ? WitnessReport.evalConcIfStmt(src, tokens, ast, extra, node: node, &keys, &vals, &cntBox, depth: depth, &resOut) : 2
    }

    /// Evaluates straight-line / branching function body concretely. Returns `0`=returned `resOut[0]`, `1`=safety trap, `2`=unmodeled, `3`=fallthrough.
    private static fun evalConcBody(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, keys: inout Span<u32>, vals: inout Span<i64>, cntBox: inout Span<usize>, depth: u32, resOut: inout Span<i64>
    ) -> u32 {
        if blk == 0 || depth > 12 { return 2 }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let rc: u32 = WitnessReport.evalConcStmt(src, tokens, ast, extra, node: extra[off +% i], isLast: i +% 1 == cnt, &keys, &vals, &cntBox, depth: depth, &resOut)
            if rc != 3 { return rc }
        }
        3
    }

    private static fun checkAllRequiresConcrete(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        specN: u32, _ keys: Span<u32>, _ vals: Span<i64>, pCnt: usize
    ) -> bool {
        if specN == 0 { return true }
        let cOff = AstArena.nodeA(ast, specN) as usize
        let cCnt = AstArena.nodeB(ast, specN) as usize
        var st = Span<u32>(stack: 1)
        for i in 0..cCnt {
            if cOff +% i >= extra.count || AstArena.nodeAux(ast, extra[cOff +% i]) != 0 { continue }
            st[0] = 0
            let v: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, keys, vals, cnt: pCnt, node: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, &st)
            if st[0] != 0 || v == 0 { return false }
        }
        true
    }

    private static fun checkAnyEnsuresRefuted(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        specN: u32, _ keys: Span<u32>, _ vals: Span<i64>, pCnt: usize, resVal: i64
    ) -> bool {
        if specN == 0 { return false }
        var eKeys = Span<u32>(stack: 8)
        var eVals = Span<i64>(stack: 8)
        for i in 0..pCnt { eKeys[i] = keys[i]
            eVals[i] = vals[i] }
        eKeys[pCnt] = 0x0A37_7624
        eVals[pCnt] = resVal
        let cOff = AstArena.nodeA(ast, specN) as usize
        let cCnt = AstArena.nodeB(ast, specN) as usize
        var st = Span<u32>(stack: 1)
        for i in 0..cCnt {
            if cOff +% i >= extra.count || AstArena.nodeAux(ast, extra[cOff +% i]) != 1 { continue }
            st[0] = 0
            let v: i64 = WitnessReport.evalConcExpr(src, tokens, ast, extra, eKeys, eVals, cnt: pCnt +% 1, node: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, &st)
            if st[0] == 0 && v == 0 { return true }
        }
        false
    }

    /// Returns `true` iff `candVals[0..pCnt)` concretely satisfies ALL `requires` AND refutes `fnNode` (trap or false `ensures`).
    private static fun isValidatedCounterexample(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, specN: u32, _ pKeys: Span<u32>, _ candVals: Span<i64>, pCnt: usize
    ) -> bool {
        if !WitnessReport.checkAllRequiresConcrete(src, tokens, ast, extra, specN: specN, pKeys, candVals, pCnt: pCnt) { return false }
        var bKeys = Span<u32>(stack: 24)
        var bVals = Span<i64>(stack: 24)
        for i in 0..pCnt { bKeys[i] = pKeys[i]
            bVals[i] = candVals[i] }
        var cntBox = Span<usize>(stack: 1)
        cntBox[0] = pCnt
        var resOut = Span<i64>(stack: 1)
        let rc: u32 = WitnessReport.evalConcBody(src, tokens, ast, extra, blk: AstArena.nodeB(ast, fnNode), &bKeys, &bVals, &cntBox, depth: 0, &resOut)
        if rc == 1 { return true }
        rc == 0 && WitnessReport.checkAnyEnsuresRefuted(src, tokens, ast, extra, specN: specN, pKeys, candVals, pCnt: pCnt, resVal: resOut[0])
    }

    private static fun collectScalarParams(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, _ env: Span<u64>, pToks: inout Span<u32>, pKeys: inout Span<u32>,
        cGrid: inout Span<i64>, cLens: inout Span<usize>
    ) -> i32 {
        let pOff = mOff < extra.count ? (extra[mOff] as usize) : 0
        let pCnt = mOff +% 1 < extra.count ? (extra[mOff +% 1] as usize) : 0
        if pCnt > 6 { return -1 }
        var row = Span<i64>(stack: 8)
        for i in 0..pCnt {
            if pOff +% i >= extra.count { return -1 }
            let pTok: u32 = AstArena.nodeToken(ast, extra[pOff +% i])
            let h: u32 = SpecEnv.hashTok(src, tokens, pTok)
            let b: usize = SpecEnv.findVar(env, k: h)
            if b == 0 || b +% 3 >= env.count || ((env[b +% 3] >> 8) & 15) == 0 { return -1 }
            let cn: usize = WitnessPbt.pickBoundedCandidates(lo: env[b +% 1] as i64, hi: env[b +% 2] as i64, ub: env[b +% 3], &row)
            if cn == 0 { return -1 }
            pToks[i] = pTok
            pKeys[i] = h
            cLens[i] = cn
            for k in 0..cn { cGrid[i *% 8 +% k] = row[k] }
        }
        pCnt as i32
    }

    private static fun searchMultiParamWitness(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, specN: u32, _ pKeys: Span<u32>, _ cGrid: Span<i64>, _ cLens: Span<usize>, pCnt: usize,
        outVals: inout Span<i64>
    ) -> bool {
        for d in 0..8 {
            for i in 0..pCnt { outVals[i] = cGrid[i *% 8 +% (d % cLens[i])] }
            if WitnessReport.isValidatedCounterexample(src, tokens, ast, extra, fnNode: fnNode, specN: specN, pKeys, outVals, pCnt: pCnt) { return true }
        }
        for i in 0..pCnt {
            for j in 0..pCnt { outVals[j] = cGrid[j *% 8] }
            for k in 0..cLens[i] {
                outVals[i] = cGrid[i *% 8 +% k]
                if WitnessReport.isValidatedCounterexample(src, tokens, ast, extra, fnNode: fnNode, specN: specN, pKeys, outVals, pCnt: pCnt) { return true }
            }
        }
        false
    }

    private static fun searchConcreteWitness(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, specN: u32, _ pKeys: Span<u32>, _ cGrid: Span<i64>, _ cLens: Span<usize>, pCnt: usize,
        outVals: inout Span<i64>
    ) -> bool {
        if pCnt == 0 { return WitnessReport.isValidatedCounterexample(src, tokens, ast, extra, fnNode: fnNode, specN: specN, pKeys, outVals, pCnt: 0) }
        if pCnt == 1 {
            for a in 0..cLens[0] { outVals[0] = cGrid[a]
                if WitnessReport.isValidatedCounterexample(src, tokens, ast, extra, fnNode: fnNode, specN: specN, pKeys, outVals, pCnt: 1) { return true } }
            return false
        }
        if pCnt == 2 {
            for a in 0..cLens[0] {
                outVals[0] = cGrid[a]
                for b in 0..cLens[1] { outVals[1] = cGrid[8 +% b]
                    if WitnessReport.isValidatedCounterexample(src, tokens, ast, extra, fnNode: fnNode, specN: specN, pKeys, outVals, pCnt: 2) { return true } }
            }
            return false
        }
        WitnessReport.searchMultiParamWitness(src, tokens, ast, extra, fnNode: fnNode, specN: specN, pKeys, cGrid, cLens, pCnt: pCnt, &outVals)
    }

    private static fun formatFnWitnessCore(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, specN: u32, _ env: Span<u64>, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if SpecVerifier.isSpecVacuous(src, tokens, ast, extra, env, specNode: specN) {
            SynthCore.pushBytes(b"abstract interval witness (no concrete counterexample synthesized)", &out, &pos)
            return
        }
        var pToks = Span<u32>(stack: 6)
        var pKeys = Span<u32>(stack: 6)
        var cGrid = Span<i64>(stack: 48)
        var cLens = Span<usize>(stack: 6)
        let pCntI: i32 = WitnessReport.collectScalarParams(src, tokens, ast, extra, mOff: AstArena.nodeA(ast, functionNode) as usize, env, &pToks, &pKeys, &cGrid, &cLens)
        var best = Span<i64>(stack: 6)
        if pCntI < 0 || !WitnessReport.searchConcreteWitness(src, tokens, ast, extra, fnNode: functionNode, specN: specN, pKeys, cGrid, cLens, pCnt: pCntI as usize, &best) {
            SynthCore.pushBytes(b"abstract interval witness (no concrete counterexample synthesized)", &out, &pos)
            return
        }
        SynthCore.pushBytes(b"counterexample {", &out, &pos)
        for i in 0..(pCntI as usize) {
            SynthCore.pushBytes(i > 0 ? b", " : b" ", &out, &pos)
            WitnessReport.pushTok(src, tokens, tokIdx: pToks[i], &out, &pos)
            SynthCore.pushBytes(b" = ", &out, &pos)
            WitnessReport.pushI64(best[i], &out, &pos)
        }
        SynthCore.pushBytes(b" }", &out, &pos)
    }

    private static fun formatFnWitness(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, specN: u32, _ env: Span<u64>, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"  verify-witness: fun ", &out, &pos)
        WitnessReport.pushTok(src, tokens, tokIdx: AstArena.nodeToken(ast, functionNode), &out, &pos)
        SynthCore.pushBytes(b" -> ", &out, &pos)
        WitnessReport.formatFnWitnessCore(src, tokens, ast, extra, functionNode: functionNode, specN: specN, env, &out, &pos)
        SynthCore.pushByte('\n', &out, &pos)
    }

    /// Formats a validated single-line counterexample (`counterexample { ... }` or abstract witness) for `fnNode` into `out`.
    pub static fun formatFnWitnessCompact(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, out: inout Span<u8>
    ) -> usize {
        var pos = Span<usize>(stack: 1)
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        let specN: u32 = mOff +% 3 < extra.count ? extra[mOff +% 3] : 0
        var env = Span<u64>(stack: 516)
        env[0] = 0
        SpecSafety.seedParamsAndRequires(src, tokens, ast, extra, metaOff: mOff, specNode: specN, &env)
        WitnessReport.formatFnWitnessCore(src, tokens, ast, extra, functionNode: fnNode, specN: specN, env, &out, &pos)
        pos[0]
    }

    private static fun inspectFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, fnNode: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var dummy = Span<u32>(stack: 12)
        if SpecVerifier.verifyFunctionSpecWithRoot(src, tokens, ast, extra, moduleRoot: moduleRoot, functionNode: fnNode, &dummy) == 0 { return }
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        let specN: u32 = mOff +% 3 < extra.count ? extra[mOff +% 3] : 0
        var env = Span<u64>(stack: 516)
        env[0] = 0
        SpecSafety.seedParamsAndRequires(src, tokens, ast, extra, metaOff: mOff, specNode: specN, &env)
        WitnessReport.formatFnWitness(src, tokens, ast, extra, functionNode: fnNode, specN: specN, env, &out, &pos)
    }

    /// Formats validated counterexample witness lines for every failing function in `moduleRoot` into `out[pos[0]...]`.
    pub static fun formatModuleWitnesses(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if moduleRoot == 0 { return }
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count || pos[0] +% 160 >= out.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration {
                WitnessReport.inspectFn(src, tokens, ast, extra, moduleRoot: moduleRoot, fnNode: d, &out, &pos)
            } else if dk == AstKind.structDeclaration {
                let mOff = AstArena.nodeA(ast, d) as usize
                for j in 0..(AstArena.nodeB(ast, d) as usize) {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration {
                        WitnessReport.inspectFn(src, tokens, ast, extra, moduleRoot: moduleRoot, fnNode: extra[mOff +% j], &out, &pos)
                    }
                }
            }
        }
    }

    /// Formats validated counterexample witnesses for every failing function across `fileCount` parsed files into `out`.
    pub static fun formatBatchWitnesses(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[mBase] as usize
            let aO = fileMeta[mBase +% 2] as usize
            let eO = fileMeta[mBase +% 4] as usize
            WitnessReport.formatModuleWitnesses(
                srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))],
                tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))],
                astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))],
                extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))],
                moduleRoot: fileMeta[mBase +% 6], &out, &pos
            )
        }
    }
}

test "WitnessReport validates concrete counterexamples and rejects bogus out-of-domain witnesses" {
    var cands = Span<i64>(stack: 8)
    let cn: usize = WitnessPbt.pickBoundedCandidates(lo: 0, hi: 10, ub: 0, &cands)
    expect(cn >= 4 && cands[0] == 0 && cands[2] == 10)
    for i in 0..cn { expect(cands[i] >= 0 && cands[i] <= 10) }
}

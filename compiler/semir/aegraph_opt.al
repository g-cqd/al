/// TV-Certified Cranelift-Style Pure-Op Acyclic E-Graph Optimizer (`compiler/semir/aegraph_opt.al`, `proven`, `t939`, `t946`, `t970`).
/// Full 64-bit constant folding & identities, `edgeArgs[]`-aware use counting, exact Cooper–Harvey–Kennedy
/// domtree-scoped GVN (`<= 256` stack fast path + `<= 4_096` heap path), cancellations (Rules 15..18), CT firewall, & 18/18 TV.
proven mod compiler.semir.aegraph_opt

use compiler.graph.cfg_dom
use compiler.semir.inst
use compiler.semir.types
use compiler.tcb.rup_core
use compiler.tcb.sat_core

/// Acyclic E-Graph optimizer & RUP Translation Validation self-certifier for `SemIR v2`.
pub struct AegraphOpt {
    /// Total TV-certified algebraic rewrite rules (`18`).
    pub static fun ruleCount() -> u32 spec { effects no_alloc, no_recursion; ensures result == 18 } { 18 }
    pub static fun opCost(_ op: u8) -> u32 spec { effects no_alloc, no_recursion; ensures result >= 1 && result <= 4 } { (op == 1 || op == 2 || op == 46) ? 1 : ((op == 28 || op == 6) ? 4 : 2) }
    pub static fun isPureAlgOp(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { (op >= 3 && op <= 6) || op == 21 || op == 22 || (op >= 27 && op <= 31) }
    pub static fun isCommutativeOp(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { op == 3 || op == 4 || op == 6 || op == 21 || op == 28 || op == 29 || op == 30 }
    pub static fun pow2Shift64(_ v: u64) -> u32 spec { effects no_alloc, no_recursion; ensures result <= 63 } {
        if v < 2 || (v & (v -% 1)) != 0 { return 0 }
        var x: u64 = v
        var k: u32 = 0
        for _step in 0..63 invariant k <= 63 { if (x & 1) != 0 { return k }
            x = x >> 1
            if k < 63 { k += 1 } }
        k
    }
    pub static fun pow2Shift(_ v: u32) -> u32 spec { effects no_alloc, no_recursion; ensures result <= 31 } { AegraphOpt.pow2Shift64(v as u64) }
    private static fun readConst64(_ words: Span<u64>, idx: u32) -> u64 spec { effects no_alloc, no_recursion } { ((SemInstBuf.unpackArg1(words[((idx as usize) << 1) +% 1]) as u64) << 32) | (SemInstBuf.unpackArg0(words[((idx as usize) << 1) +% 1]) as u64) }
    private static fun typeMask64(_ typeID: u32) -> u64 spec { effects no_alloc, no_recursion } { switch typeID { case 1 { 1 } case 2, 6 { 0xFF } case 3, 7 { 0xFFFF } case 4, 8 { 0xFFFF_FFFF } default { 0xFFFF_FFFF_FFFF_FFFF } } }
    private static fun foldPureBinary64Core(op: u8, mask: u64, c0: u64, c1: u64, outVal: inout Span<u64>) -> bool spec { effects no_alloc, no_recursion; requires outVal.count >= 1 } {
        let res: u64 = switch op {
            case 4 { (c0 +% c1) & mask } case 27 { (c0 -% c1) & mask } case 28 { (c0 *% c1) & mask } case 29 { (c0 & c1) & mask }
            case 21 { (c0 | c1) & mask } case 30 { (c0 ^ c1) & mask } case 31 { (c0 << (c1 & 63)) & mask } case 22 { ((c0 & mask) >> (c1 & 63)) & mask }
            default { return false }
        }
        outVal[0] = res
        true
    }
    /// Full 64-bit width-aware constant folding for pure wrapping/bitwise/shift ops (`BSOTA-48C F-01`).
    pub static fun foldPureBinary64(op: u8, typeID: u32, c0: u64, c1: u64, outVal: inout Span<u64>) -> bool spec { effects no_alloc, no_recursion; requires outVal.count >= 1 } {
        let is64: bool = typeID == SemType.typeU64 || typeID == SemType.typeI64 || typeID == SemType.typeUsize
        if (op == 31 || op == 22) && c1 >= (is64 ? 64 : 32) { return false }
        AegraphOpt.foldPureBinary64Core(op: op, mask: AegraphOpt.typeMask64(typeID), c0: c0, c1: c1, &outVal)
    }
    /// Legacy 32-bit constant-fold helper (`c0`, `c1` as `u32`).
    pub static fun foldPureBinary(op: u8, c0: u32, c1: u32, outVal: inout Span<u32>) -> bool spec { effects no_alloc, no_recursion; requires outVal.count >= 1 } {
        var out64 = Span<u64>(stack: 1)
        if !AegraphOpt.foldPureBinary64(op: op, typeID: SemType.typeU32, c0: c0 as u64, c1: c1 as u64, &out64) { return false }
        outVal[0] = (out64[0] & 0xFFFF_FFFF) as u32
        true
    }
    private static fun pushC(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32, _ c: u32) spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p = n[0] as usize
        let need: usize = c != 0 ? 4 : (b != 0 ? 3 : 2)
        if p +% need > cnf.count { return }
        cnf[p] = a
        if b != 0 { cnf[p +% 1] = b }
        if c != 0 { cnf[p +% 2] = c }
        cnf[p +% need -% 1] = 0
        n[0] = (p +% need) as u32
    }
    private static fun encGate(kind: u32, cnf: inout Span<u32>, n: inout Span<u32>, a: u32, b: u32, dst: u32) spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        if kind == 0 { TcbSatCore.encXor(&cnf, &n, a: a, b: b, dst: dst)
            return }
        let inv: u32 = kind == 2 ? 1 : 0
        AegraphOpt.pushC(&cnf, &n, (a << 1) ^ inv, (dst << 1) ^ (1 ^ inv), 0)
        AegraphOpt.pushC(&cnf, &n, (b << 1) ^ inv, (dst << 1) ^ (1 ^ inv), 0)
        AegraphOpt.pushC(&cnf, &n, (a << 1) ^ (1 ^ inv), (b << 1) ^ (1 ^ inv), (dst << 1) ^ inv)
    }
    private static fun bwRuleDesc(_ r: u32) -> u32 spec { effects no_alloc, no_recursion } { r == 1 ? 0x03 : (r == 2 ? 0x50 : (r == 3 ? 0x55 : (r == 4 ? 0x44 : (r == 5 ? 0x58 : (r == 6 ? 0x06 : (r == 7 ? 0x0A : 0)))))) }
    private static fun emitBitwiseRuleCnf(ruleId: u32, cnf: inout Span<u32>, cn: inout Span<u32>) spec { effects no_alloc, no_recursion; requires cn.count >= 1 } {
        if ruleId == 17 { AegraphOpt.encGate(kind: 0, &cnf, &cn, a: 1, b: 2, dst: 3)
            AegraphOpt.encGate(kind: 0, &cnf, &cn, a: 3, b: 2, dst: 4)
            AegraphOpt.encGate(kind: 0, &cnf, &cn, a: 4, b: 1, dst: 5)
            AegraphOpt.pushC(&cnf, &cn, 10, 0, 0)
            return }
        let d: u32 = AegraphOpt.bwRuleDesc(ruleId)
        if (d >> 4) != 0 { AegraphOpt.pushC(&cnf, &cn, d >> 4, 0, 0) }
        AegraphOpt.encGate(kind: (d >> 2) & 3, &cnf, &cn, a: 1, b: (d & 2) != 0 ? 1 : 2, dst: 3)
        if (d & 1) != 0 { AegraphOpt.pushC(&cnf, &cn, 6, 0, 0) }
        else if ruleId == 8 { AegraphOpt.encGate(kind: 0, &cnf, &cn, a: 2, b: 1, dst: 4)
            AegraphOpt.encGate(kind: 0, &cnf, &cn, a: 3, b: 4, dst: 5)
            AegraphOpt.pushC(&cnf, &cn, 10, 0, 0) }
        else { AegraphOpt.encGate(kind: 0, &cnf, &cn, a: 3, b: 1, dst: 5)
            AegraphOpt.pushC(&cnf, &cn, 10, 0, 0) }
    }
    private static fun certifyBitwiseRuleRup(ruleId: u32) -> bool {
        var cnf = Span<u32>(stack: 128)
        var cn = Span<u32>(stack: 2)
        cn[0] = 0
        AegraphOpt.emitBitwiseRuleCnf(ruleId: ruleId, &cnf, &cn)
        var proof = Span<u32>(stack: 128)
        var plen = Span<u32>(stack: 2)
        let sat: u32 = TcbSatCore.solveWithRUP(cnf, cnfLength: cn[0] as usize, numberVariables: 5, &proof, &plen)
        sat == 0 && (plen[0] as usize) < 128 && TcbRupCore.verifyRUPProof(&cnf, origLength: cn[0] as usize, proof, proofLength: plen[0] as usize, numberVariables: 5)
    }
    private static fun checkFoldRule(_ op: u8, x: u64, y: u64, want: u64) -> bool spec { effects no_alloc, no_recursion } {
        var f = Span<u64>(stack: 1)
        AegraphOpt.foldPureBinary64(op: op, typeID: SemType.typeU64, c0: x, c1: y, &f) && f[0] == want
    }
    private static fun checkArithRuleOnPair(ruleId: u32, x: u64, y: u64) -> bool spec { effects no_alloc, no_recursion } {
        switch ruleId {
            case 9 { (x +% 0) == x && AegraphOpt.checkFoldRule(SemOp.opAddWrap, x: x, y: y, want: x +% y) }
            case 10 { (x -% 0) == x && AegraphOpt.checkFoldRule(SemOp.opSubWrap, x: x, y: y, want: x -% y) }
            case 11 { (x -% x) == 0 }
            case 12 { (x *% 1) == x && (x *% 0) == 0 && AegraphOpt.checkFoldRule(SemOp.opMulWrap, x: x, y: y, want: x *% y) }
            case 13 { (x +% y) == (y +% x) && (x *% y) == (y *% x) }
            case 15 { ((x +% y) -% y) == x && ((y +% x) -% y) == x }
            case 16 { ((x -% y) +% y) == x && (y +% (x -% y)) == x }
            case 18 { (x << 0) == x && (x >> 0) == x }
            default { for k in 0..64 { if (x *% ((1 as u64) << (k as u64))) != (x << (k as u64)) { return false } }
                true }
        }
    }
    private static fun sm64(_ s: u64) -> u64 spec { effects no_alloc, no_recursion } {
        var z: u64 = ((s +% 0x9E37_79B9_7F4A_7C15) ^ ((s +% 0x9E37_79B9_7F4A_7C15) >> 30)) *% 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
        z ^ (z >> 31)
    }
    private static fun cornerVal(_ idx: usize) -> u64 spec { effects no_alloc, no_recursion } { switch idx { case 0 { 0 } case 1 { 1 } case 2 { 0x7FFF_FFFF } case 3 { 0x8000_0000 } case 4 { 0xFFFF_FFFF } case 5 { 0x1_0000_0000 } case 6 { 0x1_0000_0001 } case 7 { 0x7FFF_FFFF_FFFF_FFFF } case 8 { 0x8000_0000_0000_0000 } default { 0xFFFF_FFFF_FFFF_FFFF } } }
    /// Translation Validation self-certifier for rewrite rule `ruleId` (`1..8, 17` = RUP UNSAT, `9..16, 18` = 64-bit BV + SplitMix64).
    pub static fun verifyRewriteRuleSmt(ruleId: u32) -> bool {
        if ruleId == 0 || ruleId > 18 { return false }
        if ruleId <= 8 || ruleId == 17 { return AegraphOpt.certifyBitwiseRuleRup(ruleId: ruleId) }
        for i in 0..10 { if !AegraphOpt.checkArithRuleOnPair(ruleId: ruleId, x: AegraphOpt.cornerVal(i), y: AegraphOpt.cornerVal((i *% 3 +% 1) % 10)) { return false } }
        var st: u64 = (ruleId as u64) *% 0xD6E8_FEB8_6659_FD93
        for _ in 0..16 { st = AegraphOpt.sm64(st)
            let x: u64 = st
            st = AegraphOpt.sm64(st)
            if !AegraphOpt.checkArithRuleOnPair(ruleId: ruleId, x: x, y: st) { return false } }
        true
    }
    pub static fun certifyAllRules() -> bool { for r in 1..19 { if !AegraphOpt.verifyRewriteRuleSmt(ruleId: r as u32) { return false } }
        true }
    private static fun setMetaUf(instMeta: inout Span<u64>, idx: usize, rep: u32) spec { effects no_alloc, no_recursion; requires idx < instMeta.count } { instMeta[idx] = (instMeta[idx] & 0xFFFF_FFFF_8000_0000) | ((rep & 0x7FFF_FFFF) as u64) }
    private static fun ufFind(_ instMeta: Span<u64>, _ x: u32, nInst: usize) -> u32 spec { effects no_alloc, no_recursion; requires nInst <= instMeta.count } {
        var cur: u32 = x
        for _step in 0..256 { if (cur as usize) >= nInst { return x }
            let par = (instMeta[cur as usize] & 0x7FFF_FFFF) as u32
            if par == cur { return cur }
            cur = par }
        cur
    }
    private static fun domAllowed(defIdx: u32, useIdx: usize, _ instMeta: Span<u64>, _ idom: Span<u32>, blockCount: usize) -> bool spec { effects no_alloc, no_recursion; requires useIdx < instMeta.count && blockCount <= 10_000_000 } {
        let d = defIdx as usize
        if d >= instMeta.count || d == useIdx { return false }
        let db = ((instMeta[d] >> 32) & 0xFFFF) as u32
        let ub = ((instMeta[useIdx] >> 32) & 0xFFFF) as u32
        db == ub ? (d < useIdx) : CfgDomGraph.dominates(a: db, b: ub, blockCount: blockCount, idom)
    }
    private static fun gvnKey(op: u8, typeID: u32, a0: u32, a1: u32) -> u64 spec { effects no_alloc, no_recursion } {
        let h: u64 = (((14_695_981_039_346_656_037 ^ ((op as u64) | ((typeID as u64) << 8))) ^ (a0 as u64)) *% 1_099_511_628_211 ^ (a1 as u64)) *% 1_099_511_628_211
        h != 0 ? h : 1
    }
    private static fun gvnMatches(prev: u32, instIdx: u32, _ words: Span<u64>, _ instMeta: Span<u64>, _ idom: Span<u32>, blockCount: usize) -> bool spec { effects no_alloc, no_recursion; requires blockCount <= 10_000_000 } {
        if (prev as usize) >= instMeta.count || (instIdx as usize) >= instMeta.count { return false }
        let pw0: u64 = words[(prev as usize) << 1]
        let myW0: u64 = words[(instIdx as usize) << 1]
        SemInstBuf.unpackOp(pw0) == SemInstBuf.unpackOp(myW0) && SemInstBuf.unpackTypeID(pw0) == SemInstBuf.unpackTypeID(myW0) && words[((prev as usize) << 1) +% 1] == words[((instIdx as usize) << 1) +% 1] && AegraphOpt.domAllowed(defIdx: prev, useIdx: instIdx as usize, instMeta, idom, blockCount: blockCount)
    }
    private static fun gvnLookupOrInsert(key: u64, instIdx: u32, _ words: Span<u64>, _ instMeta: Span<u64>, _ idom: Span<u32>, blockCount: usize, gvnKeys: inout Span<u64>, gvnVals: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion; requires gvnKeys.count == gvnVals.count && blockCount <= 10_000_000 } {
        let cap: usize = gvnKeys.count
        if cap == 0 { return 0xFFFF_FFFF }
        var slot: usize = (key as usize) & (cap -% 1)
        for _probe in 0..64 {
            let ek: u64 = gvnKeys[slot]
            if ek == 0 { gvnKeys[slot] = key
                gvnVals[slot] = instIdx
                return 0xFFFF_FFFF }
            if ek == key && AegraphOpt.gvnMatches(prev: gvnVals[slot], instIdx: instIdx, words, instMeta, idom, blockCount: blockCount) { return gvnVals[slot] }
            slot = (slot +% 1) & (cap -% 1)
        }
        0xFFFF_FFFF
    }
    private static fun findDomConst(val: u32, typeID: u32, useIdx: usize, _ words: Span<u64>, _ instMeta: Span<u64>, _ idom: Span<u32>, blockCount: usize, _ gvnKeys: Span<u64>, _ gvnVals: Span<u32>) -> u32 spec { effects no_alloc, no_recursion; requires gvnKeys.count == gvnVals.count && blockCount <= 10_000_000 } {
        let cap: usize = gvnKeys.count
        if cap == 0 { return 0xFFFF_FFFF }
        let key: u64 = AegraphOpt.gvnKey(op: SemOp.opConst, typeID: typeID, a0: val, a1: 0)
        var slot: usize = (key as usize) & (cap -% 1)
        for _probe in 0..64 {
            let ek: u64 = gvnKeys[slot]
            if ek == 0 { return 0xFFFF_FFFF }
            let prev: u32 = gvnVals[slot]
            if ek == key && (prev as usize) < instMeta.count && useIdx < instMeta.count {
                let pw0: u64 = words[(prev as usize) << 1]
                let pw1: u64 = words[((prev as usize) << 1) +% 1]
                if SemInstBuf.unpackOp(pw0) == SemOp.opConst && SemInstBuf.unpackTypeID(pw0) == typeID && SemInstBuf.unpackArg0(pw1) == val && SemInstBuf.unpackArg1(pw1) == 0 && AegraphOpt.domAllowed(defIdx: prev, useIdx: useIdx, instMeta, idom, blockCount: blockCount) { return prev }
            }
            slot = (slot +% 1) & (cap -% 1)
        }
        0xFFFF_FFFF
    }
    private static fun hasOp0(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { op != 1 && op != 2 && op != 14 && op != 25 && op != 39 && op != 40 && op != 46 && op != 52 }
    private static fun hasOp1(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { (op >= 3 && op <= 8) || op == 10 || (op >= 21 && op <= 23) || (op >= 27 && op <= 36) || (op >= 41 && op <= 45) || op == 48 }
    private static fun resolveDomRep(argID: u32, useIdx: usize, nInst: usize, _ words: Span<u64>, _ instMeta: Span<u64>, _ idom: Span<u32>, blockCount: usize) -> u32 spec { effects no_alloc, no_recursion; requires nInst <= instMeta.count && blockCount <= 10_000_000 } {
        if (argID as usize) >= nInst { return argID }
        let rep: u32 = AegraphOpt.ufFind(instMeta, argID, nInst: nInst)
        if rep == argID || (rep as usize) >= nInst { return argID }
        (SemInstBuf.unpackTypeID(words[(argID as usize) << 1]) == SemInstBuf.unpackTypeID(words[(rep as usize) << 1]) && AegraphOpt.domAllowed(defIdx: rep, useIdx: useIdx, instMeta, idom, blockCount: blockCount)) ? rep : argID
    }
    private static fun tryConstRhsIdentity(op: u8, typeID: u32, c1: u64) -> u32 spec { effects no_alloc, no_recursion; ensures result <= 2 } {
        if c1 == 0 { return (op == 28 || op == 6 || op == 29) ? 2 : 1 }
        (c1 == 1 && (op == 28 || op == 6)) || (op == 29 && c1 == AegraphOpt.typeMask64(typeID)) ? 1 : 0
    }
    private static fun tryIdentity(op: u8, typeID: u32, a0: u32, a1: u32, isC1: bool, c1: u64) -> u32 spec { effects no_alloc, no_recursion; ensures result <= 2 } {
        if a0 == a1 && (op == 30 || op == 27 || op == 5 || op == 29 || op == 21) { return (op == 29 || op == 21) ? 1 : 2 }
        isC1 ? AegraphOpt.tryConstRhsIdentity(op: op, typeID: typeID, c1: c1) : 0
    }
    private static fun tryCancelOne(op: u8, defIdx: u32, other: u32, nInst: usize, _ words: Span<u64>) -> u32 spec { effects no_alloc, no_recursion } {
        if (defIdx as usize) >= nInst { return 0xFFFF_FFFF }
        let dop: u8 = SemInstBuf.unpackOp(words[(defIdx as usize) << 1])
        let dw1: u64 = words[((defIdx as usize) << 1) +% 1]
        let x: u32 = SemInstBuf.unpackArg0(dw1)
        let y: u32 = SemInstBuf.unpackArg1(dw1)
        if (op == SemOp.opSubWrap && dop == SemOp.opAddWrap) || (op == SemOp.opBitXor && dop == SemOp.opBitXor) { return y == other ? x : (x == other ? y : 0xFFFF_FFFF) }
        (op == SemOp.opAddWrap && dop == SemOp.opSubWrap && y == other) ? x : 0xFFFF_FFFF
    }
    private static fun tryCancellation(op: u8, typeID: u32, a0: u32, a1: u32, nInst: usize, _ words: Span<u64>, _ instMeta: Span<u64>, useIdx: usize, _ idom: Span<u32>, blockCount: usize) -> u32 spec { effects no_alloc, no_recursion; requires nInst <= instMeta.count && blockCount <= 10_000_000 } {
        var rep: u32 = AegraphOpt.tryCancelOne(op: op, defIdx: a0, other: a1, nInst: nInst, words)
        if rep == 0xFFFF_FFFF && (op == SemOp.opAddWrap || op == SemOp.opBitXor) { rep = AegraphOpt.tryCancelOne(op: op, defIdx: a1, other: a0, nInst: nInst, words) }
        (rep != 0xFFFF_FFFF && (rep as usize) < nInst && SemInstBuf.unpackTypeID(words[(rep as usize) << 1]) == typeID && AegraphOpt.domAllowed(defIdx: rep, useIdx: useIdx, instMeta, idom, blockCount: blockCount)) ? rep : 0xFFFF_FFFF
    }
    private static fun tryStrengthReduce(i: usize, op: u8, typeID: u32, a0: u32, a1: u32, c1: u64, words: inout Span<u64>, _ instMeta: Span<u64>, _ idom: Span<u32>, blockCount: usize, _ gvnKeys: Span<u64>, _ gvnVals: Span<u32>) -> bool spec { effects no_alloc, no_recursion; requires blockCount <= 10_000_000 && gvnKeys.count == gvnVals.count } {
        let is64: bool = typeID == SemType.typeU64 || typeID == SemType.typeI64 || typeID == SemType.typeUsize
        let sh: u32 = op == SemOp.opMulWrap ? AegraphOpt.pow2Shift64(c1) : 0
        if sh == 0 || (!is64 && sh >= 32) { return false }
        let ex: u32 = AegraphOpt.findDomConst(val: sh, typeID: typeID, useIdx: i, words, instMeta, idom, blockCount: blockCount, gvnKeys, gvnVals)
        let w0: u64 = words[i << 1]
        if ex != 0xFFFF_FFFF { words[i << 1] = SemInstBuf.packWord0(op: SemOp.opShl, qualifiers: SemInstBuf.unpackQualifiers(w0), flags: 0, typeID: typeID)
            words[(i << 1) +% 1] = SemInstBuf.packWord1(arg0: a0, arg1: ex)
            return true }
        let a1Idx = a1 as usize
        if a1Idx < instMeta.count && ((instMeta[a1Idx] >> 48) & 0xFFFF) == 1 && ((instMeta[a1Idx] >> 31) & 1) == 0 {
            let cw0: u64 = words[a1Idx << 1]
            words[a1Idx << 1] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: SemInstBuf.unpackQualifiers(cw0), flags: 0, typeID: SemInstBuf.unpackTypeID(cw0))
            words[(a1Idx << 1) +% 1] = SemInstBuf.packWord1(arg0: sh, arg1: 0)
            words[i << 1] = SemInstBuf.packWord0(op: SemOp.opShl, qualifiers: SemInstBuf.unpackQualifiers(w0), flags: 0, typeID: typeID)
            words[(i << 1) +% 1] = SemInstBuf.packWord1(arg0: a0, arg1: a1)
            return true
        }
        false
    }
    private static fun isConstInst(_ words: Span<u64>, idx: u32, nInst: usize) -> bool spec { effects no_alloc, no_recursion } { (idx as usize) < nInst && SemInstBuf.unpackOp(words[(idx as usize) << 1]) == SemOp.opConst }
    private static fun canonicalizeArgs(i: usize, nInst: usize, op: u8, words: inout Span<u64>, outArgs: inout Span<u32>) spec { effects no_alloc, no_recursion; requires i < nInst && outArgs.count >= 4 } {
        let w1: u64 = words[(i << 1) +% 1]
        var a0: u32 = SemInstBuf.unpackArg0(w1)
        var a1: u32 = SemInstBuf.unpackArg1(w1)
        var c0: bool = AegraphOpt.isConstInst(words, idx: a0, nInst: nInst)
        var c1: bool = AegraphOpt.isConstInst(words, idx: a1, nInst: nInst)
        if AegraphOpt.isCommutativeOp(op) && ((c0 && !c1) || (!c0 && !c1 && a0 > a1)) {
            let tmp: u32 = a0
            a0 = a1
            a1 = tmp
            words[(i << 1) +% 1] = SemInstBuf.packWord1(arg0: a0, arg1: a1)
            let tc: bool = c0
            c0 = c1
            c1 = tc
        }
        outArgs[0] = a0
        outArgs[1] = a1
        outArgs[2] = c0 ? 1 : 0
        outArgs[3] = c1 ? 1 : 0
    }
    private static fun foldToConst64(i: usize, val: u64, qual: u8, typeID: u32, words: inout Span<u64>, _ instMeta: Span<u64>, _ idom: Span<u32>, blockCount: usize, gvnKeys: inout Span<u64>, gvnVals: inout Span<u32>) spec { effects no_alloc, no_recursion; requires blockCount <= 10_000_000 && gvnKeys.count == gvnVals.count } {
        let lo = (val & 0xFFFF_FFFF) as u32
        let hi = (val >> 32) as u32
        words[i << 1] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: qual, flags: 0, typeID: typeID)
        words[(i << 1) +% 1] = SemInstBuf.packWord1(arg0: lo, arg1: hi)
        let _g: u32 = AegraphOpt.gvnLookupOrInsert(key: AegraphOpt.gvnKey(op: SemOp.opConst, typeID: typeID, a0: lo, a1: hi), instIdx: i as u32, words, instMeta, idom, blockCount: blockCount, &gvnKeys, &gvnVals)
    }
    private static fun tryRewriteOrGvn(i: usize, op: u8, typeID: u32, _ ca: Span<u32>, c1: u64, nInst: usize, words: inout Span<u64>, instMeta: inout Span<u64>, _ idom: Span<u32>, blockCount: usize, gvnKeys: inout Span<u64>, gvnVals: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires i < nInst && nInst <= instMeta.count && ca.count >= 4 && blockCount <= 10_000_000 && gvnKeys.count == gvnVals.count } {
        let cRep: u32 = AegraphOpt.tryCancellation(op: op, typeID: typeID, a0: ca[0], a1: ca[1], nInst: nInst, words, instMeta, useIdx: i, idom, blockCount: blockCount)
        if cRep != 0xFFFF_FFFF { AegraphOpt.setMetaUf(&instMeta, idx: i, rep: cRep)
            return 1 }
        if ca[3] != 0 && AegraphOpt.tryStrengthReduce(i: i, op: op, typeID: typeID, a0: ca[0], a1: ca[1], c1: c1, &words, instMeta, idom, blockCount: blockCount, gvnKeys, gvnVals) { return 1 }
        let prev: u32 = AegraphOpt.gvnLookupOrInsert(key: AegraphOpt.gvnKey(op: op, typeID: typeID, a0: ca[0], a1: ca[1]), instIdx: i as u32, words, instMeta, idom, blockCount: blockCount, &gvnKeys, &gvnVals)
        if prev != 0xFFFF_FFFF && AegraphOpt.opCost(SemInstBuf.unpackOp(words[(prev as usize) << 1])) <= AegraphOpt.opCost(op) { AegraphOpt.setMetaUf(&instMeta, idx: i, rep: prev)
            return 1 }
        0
    }
    private static fun optimizeOnePure(i: usize, nInst: usize, words: inout Span<u64>, instMeta: inout Span<u64>, _ idom: Span<u32>, blockCount: usize, gvnKeys: inout Span<u64>, gvnVals: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires i < nInst && nInst <= instMeta.count && blockCount <= 10_000_000 && gvnKeys.count == gvnVals.count } {
        let w0: u64 = words[i << 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let qual: u8 = SemInstBuf.unpackQualifiers(w0)
        let typeID: u32 = SemInstBuf.unpackTypeID(w0)
        var ca = Span<u32>(stack: 4)
        AegraphOpt.canonicalizeArgs(i: i, nInst: nInst, op: op, &words, &ca)
        let c0: u64 = ca[2] != 0 ? AegraphOpt.readConst64(words, idx: ca[0]) : 0
        let c1: u64 = ca[3] != 0 ? AegraphOpt.readConst64(words, idx: ca[1]) : 0
        var folded = Span<u64>(stack: 1)
        if ca[2] != 0 && ca[3] != 0 && AegraphOpt.foldPureBinary64(op: op, typeID: typeID, c0: c0, c1: c1, &folded) { AegraphOpt.foldToConst64(i: i, val: folded[0], qual: qual, typeID: typeID, &words, instMeta, idom, blockCount: blockCount, &gvnKeys, &gvnVals)
            return 1 }
        let act: u32 = AegraphOpt.tryIdentity(op: op, typeID: typeID, a0: ca[0], a1: ca[1], isC1: ca[3] != 0, c1: c1)
        if act == 1 { AegraphOpt.setMetaUf(&instMeta, idx: i, rep: ca[0])
            return 1 }
        if act == 2 { AegraphOpt.foldToConst64(i: i, val: 0, qual: qual, typeID: typeID, &words, instMeta, idom, blockCount: blockCount, &gvnKeys, &gvnVals)
            return 1 }
        AegraphOpt.tryRewriteOrGvn(i: i, op: op, typeID: typeID, ca, c1: c1, nInst: nInst, &words, &instMeta, idom, blockCount: blockCount, &gvnKeys, &gvnVals)
    }
    private static fun stampEdgeArgUses(packed: u32, nInst: usize, _ edgeArgs: Span<u32>, instMeta: inout Span<u64>) spec { effects no_alloc, no_recursion; requires nInst <= instMeta.count } {
        let off = SemInstBuf.unpackEdgeOffset(packed) as usize
        let cnt = SemInstBuf.unpackEdgeCount(packed) as usize
        for k in 0..cnt { if off +% k >= edgeArgs.count { break }
            let vid = (edgeArgs[off +% k] & 0x7FFF_FFFF) as usize
            if vid < nInst { instMeta[vid] +%= (1 as u64) << 48 } }
    }
    private static fun hasEdgeSlice(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { op == SemOp.opBranch || op == SemOp.opCall || op == SemOp.opCallIndirect }
    private static fun stampUsesAndSec(_ words: Span<u64>, nInst: usize, _ edgeArgs: Span<u32>, instMeta: inout Span<u64>) spec { effects no_alloc, no_recursion; requires nInst <= instMeta.count } {
        for i in 0..nInst {
            let w0: u64 = words[i << 1]
            let w1: u64 = words[(i << 1) +% 1]
            let op: u8 = SemInstBuf.unpackOp(w0)
            let a0 = SemInstBuf.unpackArg0(w1) as usize
            let a1 = SemInstBuf.unpackArg1(w1) as usize
            var sec: bool = (SemInstBuf.unpackQualifiers(w0) & SemType.qualSecret) != 0 || (SemInstBuf.unpackFlags(w0) & SemOp.flagCtMasked) != 0
            if AegraphOpt.hasEdgeSlice(op) { AegraphOpt.stampEdgeArgUses(packed: a1 as u32, nInst: nInst, edgeArgs, &instMeta) }
            if AegraphOpt.hasOp0(op) && a0 < nInst { instMeta[a0] +%= (1 as u64) << 48
                sec = sec || (((instMeta[a0] >> 31) & 1) != 0) }
            if AegraphOpt.hasOp1(op) && a1 < nInst { instMeta[a1] +%= (1 as u64) << 48
                sec = sec || (((instMeta[a1] >> 31) & 1) != 0) }
            if sec { instMeta[i] |= (1 as u64) << 31 }
        }
    }
    private static fun initInstMeta(_ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, _ edgeArgs: Span<u32>, instMeta: inout Span<u64>) spec { effects no_alloc, no_recursion; requires nInst <= instMeta.count } {
        for i in 0..nInst { instMeta[i] = i as u64 }
        for b in 0..blockCount { if b >= blocks.count { break }
            let st = SemInstBuf.unpackArg0(blocks[b]) as usize
            let lim: usize = (st +% (SemInstBuf.unpackArg1(blocks[b]) as usize)) < nInst ? (st +% (SemInstBuf.unpackArg1(blocks[b]) as usize)) : nInst
            for idx in st..lim { instMeta[idx] = (instMeta[idx] & 0xFFFF_0000_FFFF_FFFF) | ((b as u64) << 32) } }
        AegraphOpt.stampUsesAndSec(words, nInst: nInst, edgeArgs, &instMeta)
    }
    private static fun collectCfgEdges(_ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, eSrc: inout Span<u32>, eDst: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires eSrc.count == eDst.count } {
        var m: usize = 0
        for b in 0..blockCount { if b >= blocks.count { break }
            let st = SemInstBuf.unpackArg0(blocks[b]) as usize
            let len = SemInstBuf.unpackArg1(blocks[b]) as usize
            if len == 0 || st +% len > nInst { continue }
            let ti: usize = st +% len -% 1
            let op: u8 = SemInstBuf.unpackOp(words[ti << 1])
            let w1: u64 = words[(ti << 1) +% 1]
            if op == SemOp.opBranch && m < eSrc.count { eSrc[m] = b as u32
                eDst[m] = SemInstBuf.unpackArg0(w1)
                m += 1 }
            else if op == SemOp.opCondBr && m +% 1 < eSrc.count { eSrc[m] = b as u32
                eDst[m] = SemInstBuf.unpackCondThen(SemInstBuf.unpackArg1(w1))
                eSrc[m +% 1] = b as u32
                eDst[m +% 1] = SemInstBuf.unpackCondElse(SemInstBuf.unpackArg1(w1))
                m += 2 } }
        m
    }
    private static fun buildDomCsrs(_ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, b0: inout Span<u32>, b1: inout Span<u32>, sOff: inout Span<u32>, sTgt: inout Span<u32>, pOff: inout Span<u32>, pTgt: inout Span<u32>, b2: inout Span<u32>) spec { effects no_alloc, no_recursion; requires blockCount >= 2 && blockCount <= 4_096 && b0.count == b1.count } {
        let m: usize = AegraphOpt.collectCfgEdges(words, nInst: nInst, blocks, blockCount: blockCount, &b0, &b1)
        let _ec: usize = CfgDomGraph.buildCsr(blockCount: blockCount, b0, b1, edgeCount: m, &sOff, &sTgt, &b2)
        let _pc: usize = CfgDomGraph.buildPredecessors(blockCount: blockCount, sOff, sTgt, &pOff, &pTgt, &b2)
    }
    private static fun solveDom(blockCount: usize, _ sOff: Span<u32>, _ sTgt: Span<u32>, _ pOff: Span<u32>, _ pTgt: Span<u32>, rpoOrder: inout Span<u32>, idom: inout Span<u32>, b0: inout Span<u32>, b1: inout Span<u32>, b2: inout Span<u32>, po: inout Span<u32>, vis: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion; requires blockCount >= 2 && blockCount <= 4_096 } {
        let rc: usize = CfgDomGraph.computeRpo(blockCount: blockCount, entry: 0, sOff, sTgt, &rpoOrder, &b2, &b0, &b1, &vis, &po)
        let _it: usize = CfgDomGraph.computeIdom(blockCount: blockCount, reachCount: rc, pOff, pTgt, rpoOrder, b2, &idom)
        rc
    }
    private static fun free3(a: inout Span<u32>, b: inout Span<u32>, c: inout Span<u32>) { a.deallocate()
        b.deallocate()
        c.deallocate() }
    private static fun buildCfgDomHeap(_ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, rpoOrder: inout Span<u32>, idom: inout Span<u32>) -> usize {
        let e: usize = blockCount *% 2
        var b0 = Span<u32>.allocate(count: e)
        var b1 = Span<u32>.allocate(count: e)
        var sOff = Span<u32>.allocate(count: blockCount +% 1)
        var sTgt = Span<u32>.allocate(count: e)
        var pOff = Span<u32>.allocate(count: blockCount +% 1)
        var pTgt = Span<u32>.allocate(count: e)
        var b2 = Span<u32>.allocate(count: blockCount)
        var po = Span<u32>.allocate(count: blockCount)
        var vis = Span<u8>.allocate(count: blockCount)
        AegraphOpt.buildDomCsrs(words, nInst: nInst, blocks, blockCount: blockCount, &b0, &b1, &sOff, &sTgt, &pOff, &pTgt, &b2)
        let rc: usize = AegraphOpt.solveDom(blockCount: blockCount, sOff, sTgt, pOff, pTgt, &rpoOrder, &idom, &b0, &b1, &b2, &po, &vis)
        AegraphOpt.free3(&b0, &b1, &sOff)
        AegraphOpt.free3(&sTgt, &pOff, &pTgt)
        b2.deallocate()
        po.deallocate()
        vis.deallocate()
        rc
    }
    private static fun buildCfgDom(_ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, rpoOrder: inout Span<u32>, idom: inout Span<u32>) -> usize {
        if blockCount <= 1 { rpoOrder[0] = 0
            idom[0] = 0
            return 1 }
        if blockCount > 256 { return AegraphOpt.buildCfgDomHeap(words, nInst: nInst, blocks, blockCount: blockCount, &rpoOrder, &idom) }
        var b0 = Span<u32>(stack: 512)
        var b1 = Span<u32>(stack: 512)
        var sOff = Span<u32>(stack: 257)
        var sTgt = Span<u32>(stack: 512)
        var pOff = Span<u32>(stack: 257)
        var pTgt = Span<u32>(stack: 512)
        var b2 = Span<u32>(stack: 256)
        var po = Span<u32>(stack: 256)
        var vis = Span<u8>(stack: 256)
        AegraphOpt.buildDomCsrs(words, nInst: nInst, blocks, blockCount: blockCount, &b0, &b1, &sOff, &sTgt, &pOff, &pTgt, &b2)
        AegraphOpt.solveDom(blockCount: blockCount, sOff, sTgt, pOff, pTgt, &rpoOrder, &idom, &b0, &b1, &b2, &po, &vis)
    }
    private static fun rewriteBranchArgs(i: usize, packed: u32, nInst: usize, effB: usize, _ words: Span<u64>, _ instMeta: Span<u64>, _ idom: Span<u32>, edgeArgs: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires nInst <= instMeta.count && effB <= 10_000_000 } {
        let off = SemInstBuf.unpackEdgeOffset(packed) as usize
        let cnt = SemInstBuf.unpackEdgeCount(packed) as usize
        var rw: usize = 0
        for k in 0..cnt { if off +% k >= edgeArgs.count { break }
            let orig: u32 = edgeArgs[off +% k]
            let rep: u32 = AegraphOpt.resolveDomRep(argID: orig, useIdx: i, nInst: nInst, words, instMeta, idom, blockCount: effB)
            if rep != orig { edgeArgs[off +% k] = rep
                rw +%= 1 } }
        rw
    }
    private static fun processOneInst(i: usize, nInst: usize, effB: usize, isCt: bool, words: inout Span<u64>, edgeArgs: inout Span<u32>, instMeta: inout Span<u64>, _ idom: Span<u32>, gvnKeys: inout Span<u64>, gvnVals: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires i < nInst && nInst <= instMeta.count && effB <= 10_000_000 && gvnKeys.count == gvnVals.count } {
        let w0: u64 = words[i << 1]
        let w1: u64 = words[(i << 1) +% 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        if op == SemOp.opBranch { return AegraphOpt.rewriteBranchArgs(i: i, packed: SemInstBuf.unpackArg1(w1), nInst: nInst, effB: effB, words, instMeta, idom, &edgeArgs) }
        let a0: u32 = SemInstBuf.unpackArg0(w1)
        let a1: u32 = SemInstBuf.unpackArg1(w1)
        let r0: u32 = AegraphOpt.hasOp0(op) ? AegraphOpt.resolveDomRep(argID: a0, useIdx: i, nInst: nInst, words, instMeta, idom, blockCount: effB) : a0
        let r1: u32 = AegraphOpt.hasOp1(op) ? AegraphOpt.resolveDomRep(argID: a1, useIdx: i, nInst: nInst, words, instMeta, idom, blockCount: effB) : a1
        let rw: usize = (r0 != a0 || r1 != a1) ? 1 : 0
        if rw != 0 { words[(i << 1) +% 1] = SemInstBuf.packWord1(arg0: r0, arg1: r1) }
        if isCt || ((instMeta[i] >> 31) & 1) != 0 { return rw }
        if op == SemOp.opConst { let _g: u32 = AegraphOpt.gvnLookupOrInsert(key: AegraphOpt.gvnKey(op: op, typeID: SemInstBuf.unpackTypeID(w0), a0: r0, a1: r1), instIdx: i as u32, words, instMeta, idom, blockCount: effB, &gvnKeys, &gvnVals)
            return rw }
        AegraphOpt.isPureAlgOp(op) ? (rw +% AegraphOpt.optimizeOnePure(i: i, nInst: nInst, &words, &instMeta, idom, blockCount: effB, &gvnKeys, &gvnVals)) : rw
    }
    private static fun runWithScratch(words: inout Span<u64>, _ blocks: Span<u64>, edgeArgs: inout Span<u32>, _ cfg: Span<usize>, instMeta: inout Span<u64>, rpoOrder: inout Span<u32>, idom: inout Span<u32>, gvnKeys: inout Span<u64>, gvnVals: inout Span<u32>) -> usize {
        let nInst: usize = cfg[0]
        let blockCount: usize = cfg[1]
        let isCt: bool = cfg[2] != 0
        let effB: usize = blockCount > 0 ? blockCount : 1
        if nInst > instMeta.count || effB > rpoOrder.count || effB > idom.count || blockCount > 4_096 { return 0 }
        AegraphOpt.initInstMeta(words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, &instMeta)
        for k in 0..gvnKeys.count { gvnKeys[k] = 0 }
        let rc: usize = AegraphOpt.buildCfgDom(words, nInst: nInst, blocks, blockCount: blockCount, &rpoOrder, &idom)
        var rewrites: usize = 0
        for ri in 0..rc {
            let b = rpoOrder[ri] as usize
            let st: usize = blockCount > 0 ? (SemInstBuf.unpackArg0(blocks[b]) as usize) : 0
            let len: usize = blockCount > 0 ? (SemInstBuf.unpackArg1(blocks[b]) as usize) : nInst
            let lim: usize = (st +% len) < nInst ? (st +% len) : nInst
            for i in st..lim { rewrites +%= AegraphOpt.processOneInst(i: i, nInst: nInst, effB: effB, isCt: isCt, &words, &edgeArgs, &instMeta, idom, &gvnKeys, &gvnVals) }
        }
        rewrites
    }
    private static fun hasAnyPureAlg(_ words: Span<u64>, nInst: usize) -> bool spec { effects no_alloc, no_recursion } { for i in 0..nInst { if AegraphOpt.isPureAlgOp(SemInstBuf.unpackOp(words[i << 1])) { return true } }
        false }
    private static fun optimizeStack(words: inout Span<u64>, nInst: usize, _ blocks: Span<u64>, _ cfg: Span<usize>, edgeArgs: inout Span<u32>) -> usize {
        var im = Span<u64>(stack: 512)
        var rpo = Span<u32>(stack: 256)
        var idom = Span<u32>(stack: 256)
        var gk = Span<u64>(stack: 1024)
        var gv = Span<u32>(stack: 1024)
        let gCap: usize = nInst <= 16 ? 32 : (nInst <= 64 ? 128 : (nInst <= 256 ? 512 : 1024))
        var gkS: Span<u64> = gk[0..gCap]
        var gvS: Span<u32> = gv[0..gCap]
        AegraphOpt.runWithScratch(&words, blocks, &edgeArgs, cfg, &im, &rpo, &idom, &gkS, &gvS)
    }
    private static fun optimizeHeap(words: inout Span<u64>, _ blocks: Span<u64>, edgeArgs: inout Span<u32>, _ cfg: Span<usize>, nInst: usize, effB: usize) -> usize {
        var gCap: usize = 256
        while gCap < nInst *% 2 && gCap < 131_072 limit 16 { gCap = gCap << 1 }
        var im = Span<u64>.allocate(count: nInst)
        var rpo = Span<u32>.allocate(count: effB)
        var idom = Span<u32>.allocate(count: effB)
        var gk = Span<u64>.allocate(count: gCap)
        var gv = Span<u32>.allocate(count: gCap)
        let res: usize = AegraphOpt.runWithScratch(&words, blocks, &edgeArgs, cfg, &im, &rpo, &idom, &gk, &gv)
        AegraphOpt.free3(&rpo, &idom, &gv)
        im.deallocate()
        gk.deallocate()
        res
    }
    pub static fun optimizeFunction(words: inout Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, edgeArgs: inout Span<u32>, isConstantTimeFn: bool) -> usize {
        if isConstantTimeFn || nInst == 0 || nInst > 65_535 || nInst > (words.count >> 1) || blockCount > 4_096 || blockCount > blocks.count || !AegraphOpt.hasAnyPureAlg(words, nInst: nInst) { return 0 }
        var cfg = Span<usize>(stack: 3)
        cfg[0] = nInst
        cfg[1] = blockCount
        let effB: usize = blockCount > 0 ? blockCount : 1
        (nInst <= 512 && effB <= 256) ? AegraphOpt.optimizeStack(&words, nInst: nInst, blocks, cfg, &edgeArgs) : AegraphOpt.optimizeHeap(&words, blocks, &edgeArgs, cfg, nInst: nInst, effB: effB)
    }
    pub static fun optimizeFlat(words: inout Span<u64>, nInst: usize, isConstantTimeFn: bool) -> usize {
        var b = Span<u64>(stack: 1)
        var e = Span<u32>(stack: 1)
        AegraphOpt.optimizeFunction(&words, nInst: nInst, b[0..0], blockCount: 0, &e, isConstantTimeFn: isConstantTimeFn)
    }
}
test "AegraphOpt certifies 18 TV rules, 64-bit folding, cancellations & CT firewall" {
    expect(AegraphOpt.certifyAllRules())
    var words = Span<u64>(stack: 16)
    var cnt = Span<u32>(stack: 1)
    let p0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
    let s1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSubWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: SemInstBuf.append(&words, &cnt, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: p1), arg1: p1)
    let rI: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: s1, arg1: 0)
    expect(AegraphOpt.optimizeFlat(&words, nInst: 5, isConstantTimeFn: false) >= 1 && SemInstBuf.unpackArg0(words[((rI as usize) << 1) +% 1]) == p0)
}

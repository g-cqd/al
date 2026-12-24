/// Pure Proof-Carrying Optimization (PCO) Analysis & Decision Passes (`proven mod`).
///
/// Shared by both the zero-text `LLVMBuild*` C-API backend (`DriverCapi*`) and the textual
/// LLVM IR serializer (`LlvmRender` / `LlvmAstLower`) so `-O2`/`-O3` machine code and
/// `al emit-llvm` stay 1:1 identical:
/// - **W2 (`analyzeFnMemClass`):** O(N) memory-effect classification (`memory(none)`,
///   `memory(argmem: read)`, `nosync`, `willreturn`) ignoring local `alloca`s and cold traps.
/// - **W3 (`computeBoundsPlan`):** O(N) intra-block high-water constant bounds coalescing
///   (`buf[0], buf[14], buf[15], buf[16], buf[22]` -> single hoisted `22 < len` guard).
/// - **W8 (`findNarrowBarrett`):** exhaustively self-certified narrow-domain Barrett magic
///   `(m, s)` for proven `0 <= x <= maxX` (`[0, 80] / 9 -> (x * 57) >> 9`, 0 `udiv`).
proven mod compiler.emit.llvm_pco

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.parser.cursor
use compiler.sema.symbols

/// Pure stateless Proof-Carrying Optimization decision passes over flat stride-2 LLVM IR streams.
pub struct LlvmPco {
    private static fun setBit(bits: inout Span<u64>, reg: u32) {
        let idx = (reg >> 6) as usize
        if idx < bits.count {
            bits[idx] = bits[idx] | ((1 as u64) << ((reg & 63) as u64))
        }
    }

    private static fun hasBit(_ bits: Span<u64>, reg: u32) -> bool {
        let idx = (reg >> 6) as usize
        idx < bits.count && ((bits[idx] >> ((reg & 63) as u64)) & 1) != 0
    }

    private static fun isTrapOnlyCall(_ cpool: Span<u32>, cpOff: usize) -> bool {
        cpOff +% 2 < cpool.count && cpool[cpOff] == 0xFFFF_FFDF && cpool[cpOff +% 1] == 0xFFFF_FF95
    }

    private static fun isDisqualifyingMemOp(_ op: u32) -> bool {
        op == 44 || op == 27 || op == 35 || op == 45 || op == 69 || op == 46
    }

    private static fun classifyMemStep(w0: u64, _ cpool: Span<u32>, allocas: inout Span<u64>) -> u32 {
        let op = (w0 & 0xFF) as u32
        if op == 2 {
            LlvmPco.setBit(&allocas, reg: ((w0 >> 16) & 0xFFFF) as u32)
            return 1
        }
        if LlvmPco.isDisqualifyingMemOp(op) {
            return 0
        }
        if op == 34 {
            return LlvmPco.isTrapOnlyCall(cpool, cpOff: ((w0 >> 32) & 0xFFFF) as usize) ? 1 : 0
        }
        if op == 4 {
            return LlvmPco.hasBit(allocas, reg: ((w0 >> 48) & 0xFFFF) as u32) ? 1 : 0
        }
        if op == 3 && !LlvmPco.hasBit(allocas, reg: ((w0 >> 32) & 0xFFFF) as u32) {
            return 2
        }
        1
    }

    /// Classifies a function body's observable memory effects from its flat stride-2 IR stream:
    /// - `0`: arbitrary memory effects (calls, global err/str access, or non-alloca stores)
    /// - `1`: `memory(none)` (pure scalar / local-alloca only, optional cold `@UnsafeRawBuffer__trap`)
    /// - `2`: `memory(argmem: read)` (reads only from argument/Span pointers, zero external stores)
    pub static fun analyzeFnMemClass(
        _ ir: Span<u64>, _ cpool: Span<u32>, instOff: usize, instCnt: usize
    ) -> u32 {
        if instCnt == 0 || instOff +% (instCnt *% 2) > ir.count {
            return 0
        }
        var allocas = Span<u64>(stack: 16)
        var hasExtLoad = false
        for k in 0..instCnt {
            let st: u32 = LlvmPco.classifyMemStep(w0: ir[instOff +% (k *% 2)], cpool, &allocas)
            if st == 0 {
                return 0
            }
            if st == 2 {
                hasExtLoad = true
            }
        }
        hasExtLoad ? 2 : 1
    }

    private static fun isBinTrapOnlyCall(_ bin: Span<u64>, cpWordOff: usize, cpIdx: usize) -> bool {
        let w0Off: usize = cpWordOff +% (cpIdx / 2)
        let w1Off: usize = cpWordOff +% ((cpIdx +% 1) / 2)
        if w1Off >= bin.count {
            return false
        }
        let ot: u32 = ((cpIdx & 1) == 0) ? (bin[w0Off] & 0xFFFF_FFFF) as u32 : (bin[w0Off] >> 32) as u32
        let nt: u32 = (((cpIdx +% 1) & 1) == 0) ? (bin[w1Off] & 0xFFFF_FFFF) as u32 : (bin[w1Off] >> 32) as u32
        ot == 0xFFFF_FFDF && nt == 0xFFFF_FF95
    }

    private static fun classifyBinMemStep(w0: u64, _ bin: Span<u64>, cpWordOff: usize, allocas: inout Span<u64>) -> u32 {
        let op = (w0 & 0xFF) as u32
        if op == 2 {
            LlvmPco.setBit(&allocas, reg: ((w0 >> 16) & 0xFFFF) as u32)
            return 1
        }
        if LlvmPco.isDisqualifyingMemOp(op) {
            return 0
        }
        if op == 34 {
            return LlvmPco.isBinTrapOnlyCall(bin, cpWordOff: cpWordOff, cpIdx: ((w0 >> 32) & 0xFFFF) as usize) ? 1 : 0
        }
        if op == 4 {
            return LlvmPco.hasBit(allocas, reg: ((w0 >> 48) & 0xFFFF) as u32) ? 1 : 0
        }
        if op == 3 && !LlvmPco.hasBit(allocas, reg: ((w0 >> 32) & 0xFFFF) as u32) {
            return 2
        }
        1
    }

    /// Classifies observable memory effects directly from a packed binary-IR slice (`0=any, 1=none, 2=argmem:read`).
    pub static fun analyzeBinMemClass(_ bin: Span<u64>, instOff: usize, instCnt: usize) -> u32 {
        if instCnt == 0 || instOff +% (instCnt *% 2) > bin.count {
            return 0
        }
        let cpWordOff: usize = instOff +% (instCnt *% 2)
        var allocas = Span<u64>(stack: 16)
        var hasExtLoad = false
        for k in 0..instCnt {
            let st: u32 = LlvmPco.classifyBinMemStep(w0: bin[instOff +% (k *% 2)], bin, cpWordOff: cpWordOff, &allocas)
            if st == 0 {
                return 0
            }
            if st == 2 {
                hasExtLoad = true
            }
        }
        hasExtLoad ? 2 : 1
    }

    private static fun isCtrlBarrier(_ op: u32) -> bool {
        op == 30 || op == 28 || op == 29 || op == 31 || op == 32 || op == 39
    }

    private static fun isSegmentBarrier(_ op: u32) -> bool {
        LlvmPco.isCtrlBarrier(op) || op == 34 || op == 44 || op == 8 || op == 9 || op == 47 || op == 48
    }

    private static fun flushSegmentBuckets(
        _ buckets: Span<u32>, bCount: usize, plan: inout Span<u32>
    ) {
        for i in 0..bCount {
            let base: usize = i *% 4
            let cnt: u32 = buckets[base +% 3]
            if cnt >= 2 {
                let firstIdx = buckets[base +% 1] as usize
                let maxK: u32 = buckets[base +% 2]
                if firstIdx < plan.count {
                    plan[firstIdx] = 0x8000_0000 | (maxK & 0x7FFF_FFFF)
                }
            }
        }
    }

    private static fun recordCheckedGep(
        lenOrig: u32, instIdx: usize, constIdx: u32,
        buckets: inout Span<u32>, bCount: inout Span<u32>, plan: inout Span<u32>
    ) {
        let n = bCount[0] as usize
        for i in 0..n {
            let base: usize = i *% 4
            if buckets[base] == lenOrig {
                if constIdx > buckets[base +% 2] {
                    buckets[base +% 2] = constIdx
                }
                buckets[base +% 3] = buckets[base +% 3] +% 1
                if instIdx < plan.count {
                    plan[instIdx] = 1
                }
                return
            }
        }
        if n < 16 {
            let base: usize = n *% 4
            buckets[base] = lenOrig
            buckets[base +% 1] = instIdx as u32
            buckets[base +% 2] = constIdx
            buckets[base +% 3] = 1
            bCount[0] = (n +% 1) as u32
        }
    }

    private static fun isSpanTypeId(_ tyId: u32) -> bool {
        (tyId >= 7 && tyId <= 9) || (tyId >= 23 && tyId <= 27) || (tyId >= 41 && tyId <= 43)
    }

    private static fun bucketHitsSlot(_ buckets: Span<u32>, bCount: usize, slotKey: u32) -> bool {
        for bi in 0..bCount {
            if buckets[bi *% 4] == slotKey {
                return true
            }
        }
        false
    }

    private static fun constIndexOf(rhs: u32, _ constVals: Span<u32>) -> u32 {
        if (rhs & 0xC000) == 0xC000 {
            return (rhs & 0x3FFF) +% 1
        }
        (rhs as usize) < constVals.count ? constVals[rhs as usize] : 0
    }

    private static fun recordGepIfConst(
        k: usize, rhs: u32, w1: u64, _ constVals: Span<u32>, _ lenOrig: Span<u32>,
        buckets: inout Span<u32>, bCount: inout Span<u32>, plan: inout Span<u32>
    ) {
        let cEnc: u32 = LlvmPco.constIndexOf(rhs: rhs, constVals)
        if w1 == 0 || cEnc == 0 {
            return
        }
        let lenReg = w1 as u32
        let orig: u32 = ((lenReg as usize) < lenOrig.count && lenOrig[lenReg as usize] != 0) ? lenOrig[lenReg as usize] : (lenReg | 0x1000_0000)
        LlvmPco.recordCheckedGep(lenOrig: orig, instIdx: k, constIdx: cEnc -% 1, &buckets, &bCount, &plan)
    }

    private static fun recordConstOrSpan(
        op: u32, tyId: u32, dst: u32, lhs: u32, w1: u64,
        constVals: inout Span<u32>, spanOrig: inout Span<u32>, lenOrig: inout Span<u32>
    ) {
        if (dst as usize) >= constVals.count {
            return
        }
        if op == 1 && w1 < 0x7FFF_FFFE {
            constVals[dst as usize] = (w1 as u32) +% 1
        } else if op == 3 && LlvmPco.isSpanTypeId(tyId) {
            spanOrig[dst as usize] = lhs | 0x4000_0000
        } else if op == 25 && w1 == 1 {
            lenOrig[dst as usize] = ((lhs as usize) < spanOrig.count && spanOrig[lhs as usize] != 0) ? spanOrig[lhs as usize] : (lhs | 0x2000_0000)
        }
    }

    private static fun stepBoundsInst(
        k: usize, w0: u64, w1: u64,
        constVals: inout Span<u32>, spanOrig: inout Span<u32>, lenOrig: inout Span<u32>,
        buckets: inout Span<u32>, bCount: inout Span<u32>, plan: inout Span<u32>
    ) {
        let op = (w0 & 0xFF) as u32
        if LlvmPco.isSegmentBarrier(op) {
            LlvmPco.flushSegmentBuckets(buckets, bCount: bCount[0] as usize, &plan)
            bCount[0] = 0
            return
        }
        if op == 4 && LlvmPco.bucketHitsSlot(buckets, bCount: bCount[0] as usize, slotKey: (((w0 >> 48) & 0xFFFF) as u32) | 0x4000_0000) {
            LlvmPco.flushSegmentBuckets(buckets, bCount: bCount[0] as usize, &plan)
            bCount[0] = 0
            return
        }
        if op == 24 {
            LlvmPco.recordGepIfConst(k: k, rhs: ((w0 >> 48) & 0xFFFF) as u32, w1: w1, constVals, lenOrig, &buckets, &bCount, &plan)
            return
        }
        LlvmPco.recordConstOrSpan(op: op, tyId: ((w0 >> 8) & 0xFF) as u32, dst: ((w0 >> 16) & 0xFFFF) as u32, lhs: ((w0 >> 32) & 0xFFFF) as u32, w1: w1, &constVals, &spanOrig, &lenOrig)
    }

    /// Computes an intra-block high-water bounds coalescing plan over `ir[instOff .. instOff + instCnt*2]`.
    /// For each instruction `k`:
    /// - `plan[k] == 0`: emit normal bounds check (if `op == 24 && aux != 0`)
    /// - `plan[k] == 1`: elide redundant constant bounds check (already covered by high-water guard)
    /// - `(plan[k] & 0x8000_0000) != 0`: emit single hoisted check `(plan[k] & 0x7FFF_FFFF) < len`!
    pub static fun computeBoundsPlan(
        _ ir: Span<u64>, instOff: usize, instCnt: usize, plan: inout Span<u32>
    ) {
        let pLim: usize = instCnt < plan.count ? instCnt : plan.count
        for i in 0..pLim {
            plan[i] = 0
        }
        if instCnt == 0 || instOff +% (instCnt *% 2) > ir.count {
            return
        }
        var constVals = Span<u32>(stack: 1024)
        var spanOrig = Span<u32>(stack: 1024)
        var lenOrig = Span<u32>(stack: 1024)
        var buckets = Span<u32>(stack: 64)
        var bCount = Span<u32>(stack: 2)
        bCount[0] = 0
        for k in 0..instCnt {
            LlvmPco.stepBoundsInst(k: k, w0: ir[instOff +% (k *% 2)], w1: ir[instOff +% (k *% 2) +% 1], &constVals, &spanOrig, &lenOrig, &buckets, &bCount, &plan)
        }
        LlvmPco.flushSegmentBuckets(buckets, bCount: bCount[0] as usize, &plan)
    }

    private static fun verifyBarrettPair(maxX: u64, divisor: u64, mult: u64, shift: u64) -> bool {
        if mult == 0 || shift > 24 || mult *% maxX >= 0x1_0000_0000 {
            return false
        }
        for x in 0..=maxX {
            if ((x *% mult) >> shift) != (x / divisor) {
                return false
            }
        }
        true
    }

    /// Finds an exhaustively self-certified narrow-domain Barrett `(mult, shift)` pair for `0 <= x <= maxX`
    /// such that `((x * mult) >> shift) == x / divisor` for every integer in `[0, maxX]` (Study 29 PCO-7).
    pub static fun findNarrowBarrett(maxX: u64, divisor: u64, outPair: inout Span<u64>) -> bool {
        if maxX > 1024 || divisor < 3 || divisor > 255 || (divisor & (divisor -% 1)) == 0 || outPair.count < 2 {
            return false
        }
        for s in 1..21 {
            let pow2: u64 = (1 as u64) << (s as u64)
            let m: u64 = (pow2 +% divisor -% 1) / divisor
            if LlvmPco.verifyBarrettPair(maxX: maxX, divisor: divisor, mult: m, shift: s as u64) {
                outPair[0] = m
                outPair[1] = s as u64
                return true
            }
        }
        false
    }

    /// Returns `true` when `functionNode` qualifies for the zero-global register `throws(E)` ABI (`%al_throw`).
    pub static fun isRegThrowsFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, metadataOffset: usize, retId: u32
    ) -> bool {
        let throwsN: u32 = metadataOffset +% 4 < extra.count ? extra[metadataOffset +% 4] : 0
        if throwsN == 0 {
            return false
        }
        let isScalarRet: bool = retId == 0 || (retId >= 1 && retId <= 5) || retId == 14 || retId == 15 || retId == 28 || retId == 29
        if !isScalarRet {
            return false
        }
        SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symCount, throwsN) != SemaTy.typeUser()
    }

    /// Computes a 32-bit FNV-1a hash of identifier token `tokIdx` for spec upper-bound matching.
    pub static fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        if (tokIdx as usize) >= tokens.count {
            return 0
        }
        let tk: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(tk)
        let len: usize = tokenLength(tk)
        if off +% len > src.count {
            return 0
        }
        var h: u32 = 2_166_136_261
        for i in 0..len {
            h = (h ^ (src[off +% i] as u32)) *% 16_777_619
        }
        h == 0 ? 1 : h
    }
    private static fun parseSmallDivisor(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u64 {
        if (tokIdx as usize) >= tokens.count {
            return 0
        }
        let tk: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(tk)
        let len: usize = tokenLength(tk)
        if len == 0 || off +% len > src.count {
            return 0
        }
        var v: u64 = 0
        for i in 0..len {
            let b: u8 = src[off +% i]
            if b < 48 || b > 57 {
                return 0
            }
            v = v *% 10 +% ((b -% 48) as u64)
            if v > 255 {
                return 0
            }
        }
        v
    }

    private static fun isConstZeroInt(_ ast: Span<u32>, _ src: Span<u8>, _ tokens: Span<u64>, node: u32) -> bool {
        node != 0 && AstArena.nodeKind(ast, node) == AstKind.intLiteral() && AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, node) as usize], b"0")
    }

    private static fun isSameIdentPair(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, aN: u32, bN: u32) -> bool {
        if AstArena.nodeKind(ast, aN) != AstKind.ident() || AstArena.nodeKind(ast, bN) != AstKind.ident() {
            return false
        }
        let ha: u32 = LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, aN))
        ha != 0 && ha == LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, bN))
    }

    private static fun foldZeroId(op: u32, l: LlvmVal, r: LlvmVal, rZero: bool, lZero: bool) -> LlvmVal {
        if (op == 52 || op == 57 || op == 67 || op == 69) && (rZero || lZero) {
            return rZero ? l : r
        }
        ((op == 53 || op == 58) && rZero) ? l : LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun foldZeroOrSelfId(op: u32, l: LlvmVal, r: LlvmVal, rZero: bool, lZero: bool, sameId: bool, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let zv: LlvmVal = LlvmPco.foldZeroId(op: op, l: l, r: r, rZero: rZero, lZero: lZero)
        if zv.ty.id != 0 {
            return zv
        }
        if sameId && (op == 69 || op == 53 || op == 58) {
            return LlvmBuilder.iconst(&ir, &bst, l.ty, 0)
        }
        (sameId && (op == 65 || op == 67)) ? l : LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Pre-LLVM E-graph algebraic/bitwise identity folding (`x +% 0 -> x`, `x ^ 0 -> x`, `x ^ x -> 0`, `x & x -> x`, `x | 0 -> x`).
    /// Strictly disabled inside `effects constant_time` (`isCtFn`) to preserve CT-6 secret firewall.
    pub static fun tryFoldEgraphIdentity(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, node: u32, l: LlvmVal, r: LlvmVal,
        isCtFn: bool, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if isCtFn || l.ty.id == 0 || l.ty.id != r.ty.id || (l.ty.id > 5 && !LlvmTy.isSigned(l.ty)) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let aN: u32 = AstArena.nodeA(ast, node)
        let bN: u32 = AstArena.nodeB(ast, node)
        LlvmPco.foldZeroOrSelfId(
            op: op, l: l, r: r, rZero: LlvmPco.isConstZeroInt(ast, src, tokens, node: bN),
            lZero: LlvmPco.isConstZeroInt(ast, src, tokens, node: aN), sameId: LlvmPco.isSameIdentPair(src, tokens, ast, aN: aN, bN: bN),
            &ir, &bst
        )
    }

    /// Lowers unsigned `lhs / divisor` to `(lhs * m) >> s` when `lhs` has a proven `requires` upper bound in `bst[200..208]`.
    pub static fun tryEmitNarrowBarrett(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, l: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if (l.ty.id != 4 && l.ty.id != 5) || bst.count < 209 || bst[200] == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let lhsN: u32 = AstArena.nodeA(ast, node)
        let rhsN: u32 = AstArena.nodeB(ast, node)
        if AstArena.nodeKind(ast, lhsN) != AstKind.ident() || AstArena.nodeKind(ast, rhsN) != AstKind.intLiteral() {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let h: u32 = LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, lhsN))
        let d: u64 = LlvmPco.parseSmallDivisor(src, tokens, tokIdx: AstArena.nodeToken(ast, rhsN))
        let cnt = bst[200] as usize
        for i in 0..cnt {
            if bst[201 +% (i *% 2)] == h {
                var pair = Span<u64>(stack: 2)
                if LlvmPco.findNarrowBarrett(maxX: bst[202 +% (i *% 2)] as u64, divisor: d, &pair) {
                    let prod: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), l, LlvmBuilder.iconst(&ir, &bst, l.ty, pair[0]))
                    return LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), prod, LlvmBuilder.iconst(&ir, &bst, l.ty, pair[1]))
                }
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }
}

test "LlvmPco classifies memory effects, coalesces high-water bounds, and self-certifies Barrett magic" {
    // 1. Narrow Barrett [0, 80] / 9 -> (57, 9), and [0, 512] / 9 widens cleanly
    var pair = Span<u64>(stack: 2)
    expect(LlvmPco.findNarrowBarrett(maxX: 80, divisor: 9, &pair))
    expect(pair[0] == 57 && pair[1] == 9)
    expect(LlvmPco.findNarrowBarrett(maxX: 512, divisor: 9, &pair))
    expect(((512 *% pair[0]) >> pair[1]) == (512 / 9))
    expect(!LlvmPco.findNarrowBarrett(maxX: 80, divisor: 8, &pair))
    // 2. High-water bounds coalescing across 3 accesses on same Span alloca
    var ir = Span<u64>(stack: 32)
    // k=0: load span %r1 from slot %r0
    ir[0] = 3 | (7 << 8) | (1 << 16) | (0 << 32)
    // k=1: extractvalue len %r2 from %r1, idx 1
    ir[2] = 25 | (5 << 8) | (2 << 16) | (1 << 32)
    ir[3] = 1
    // k=2: iconst %r3 = 0
    ir[4] = 1 | (5 << 8) | (3 << 16)
    ir[5] = 0
    // k=3: checkedGep %r4 idx=%r3 len=%r2
    ir[6] = 24 | (2 << 8) | (4 << 16) | (1 << 32) | (3 << 48)
    ir[7] = 2
    // k=4: load span %r5 from slot %r0
    ir[8] = 3 | (7 << 8) | (5 << 16) | (0 << 32)
    // k=5: extractvalue len %r6 from %r5, idx 1
    ir[10] = 25 | (5 << 8) | (6 << 16) | (5 << 32)
    ir[11] = 1
    // k=6: iconst %r7 = 22
    ir[12] = 1 | (5 << 8) | (7 << 16)
    ir[13] = 22
    // k=7: checkedGep %r8 idx=%r7 len=%r6
    ir[14] = 24 | (2 << 8) | (8 << 16) | (5 << 32) | (7 << 48)
    ir[15] = 6
    var plan = Span<u32>(stack: 16)
    LlvmPco.computeBoundsPlan(ir, instOff: 0, instCnt: 8, &plan)
    expect(plan[3] == (0x8000_0000 | 22) && plan[7] == 1)
    // 3. Memory classification: local alloca store + cold trap-only call -> memory(none) (1); trapBit omits willreturn so traps stay observable!
    var ir2 = Span<u64>(stack: 8)
    var cp2 = Span<u32>(stack: 4)
    ir2[0] = 2 | (5 << 8) | (1 << 16)
    ir2[2] = 4 | (5 << 8) | (0 << 32) | (1 << 48)
    ir2[4] = 34 | (0 << 8) | (0 << 32)
    cp2[0] = 0xFFFF_FFDF
    cp2[1] = 0xFFFF_FF95
    expect(LlvmPco.analyzeFnMemClass(ir2, cp2, instOff: 0, instCnt: 3) == 1)
}

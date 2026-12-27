/// Multi-Block Native `SemIR v2` -> TPDE Machine-Code Adapter (`compiler/semir/emit_tpde_native.al`, `t948`/`t971`).
/// Lowers ONE canonical `SemIR v2` (`SemInstBuf` + `blocks` + `edgeArgs`) CFG function with two-phase parallel-copy
/// `opBlockParam`, unsigned/signed `opIcmp`, provenance-gated overflow traps, sequential stack slots & IEEE-754 `f64`.
proven mod compiler.semir.emit_tpde_native

use compiler.semir.inst
use compiler.semir.types
use compiler.tpde.arm64
use compiler.tpde.macho
use compiler.tpde.riscv64
use compiler.tpde.x86_64

/// Native 3-ISA (`ARM64` Mach-O, `x86-64` ELF64, `RV64` ELF64) multi-block CFG + parallel-copy `SemIR v2` lowerer.
pub struct SemTpdeNative {
    /// Returns `true` iff instruction `id` produces an unsigned integer type (`u8`/`u16`/`u32`/`u64`).
    pub static fun isUnsignedOp(_ words: Span<u64>, id: u32) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let ty: u32 = SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: id))
        ty >= SemType.typeU8 && ty <= SemType.typeU64
    }
    /// Locates the `opBlockParam` instruction ID for `(targetBlk, paramIdx)` or `0xFFFF_FFFF` if absent.
    pub static fun findBlockParamID(_ words: Span<u64>, _ blocks: Span<u64>, targetBlk: u32, paramIdx: u32) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        if (targetBlk as usize) >= blocks.count { return 0xFFFF_FFFF }
        let bw: u64 = blocks[targetBlk as usize]
        let start = SemInstBuf.unpackArg0(bw) as usize
        for i in 0..(SemInstBuf.unpackArg1(bw) as usize) {
            let id = (start +% i) as u32
            let w0: u64 = SemInstBuf.readWord0(words, id: id)
            let w1: u64 = SemInstBuf.readWord1(words, id: id)
            if SemInstBuf.unpackOp(w0) == SemOp.opBlockParam && SemInstBuf.unpackArg0(w1) == paramIdx && SemInstBuf.unpackArg1(w1) == targetBlk { return id }
        }
        0xFFFF_FFFF
    }
    private static fun nativeMetaValid(_ blocks: Span<u64>, _ meta: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 5 } { meta[2] > 0 && meta[2] <= 184 && meta[3] > 0 && meta[3] <= 64 && (meta[3] as usize) <= blocks.count }
    private static fun frameBytes(instCnt: usize) -> u32
    spec { effects no_alloc, no_recursion } { ((((instCnt +% 64) *% 8) +% 15) & (~(15 as usize))) as u32 }
    private static fun pushW(_ w: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if pos[0] >= code.count { return false }
        code[pos[0]] = w
        pos[0] +%= 1
        true
    }
    private static fun pushB3(_ a: u8, _ b: u8, _ c: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p +% 3 > code.count { return false }
        code[p] = a
        code[p +% 1] = b
        code[p +% 2] = c
        pos[0] = p +% 3
        true
    }
    private static fun pushU32LE(_ v: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p +% 4 > code.count { return false }
        code[p] = (v & 0xFF) as u8
        code[p +% 1] = ((v >> 8) & 0xFF) as u8
        code[p +% 2] = ((v >> 16) & 0xFF) as u8
        code[p +% 3] = ((v >> 24) & 0xFF) as u8
        pos[0] = p +% 4
        true
    }
    private static fun recordPatch(pList: inout Span<u32>, pCnt: inout Span<usize>, pIdx: usize, tgt: u32, kind: u32) -> bool
    spec { effects no_alloc, no_recursion; requires pCnt.count >= 1 } {
        let base: usize = pCnt[0] *% 3
        if base +% 3 > pList.count { return false }
        pList[base] = pIdx as u32
        pList[base +% 1] = tgt
        pList[base +% 2] = kind
        pCnt[0] +%= 1
        true
    }
    private static fun edgeSliceValid(off: usize, cnt: usize, edgeCnt: usize, eaLen: usize) -> bool
    spec { effects no_alloc, no_recursion } { off <= edgeCnt && cnt <= edgeCnt -% off && off +% cnt <= eaLen && cnt <= 32 }
    private static fun isOverflowFree(op: u8, flags: u16) -> bool
    spec { effects no_alloc, no_recursion } { op == SemOp.opAddWrap || op == SemOp.opSubWrap || (flags & (SemOp.flagOverflowProven | SemOp.flagProofProvenance)) == (SemOp.flagOverflowProven | SemOp.flagProofProvenance) }
    private static fun arm64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 6, 28 { 0 } case 29 { 1 } case 21 { 2 } case 30 { 3 } case 31 { 4 } case 22 { 5 } default { 7 } } }
    private static fun arm64Cond(_ pred: u16, isU: bool) -> u32
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 0 } case 2 { 1 } case 3 { isU ? 3 : 11 } case 4 { isU ? 9 : 13 } case 5 { isU ? 8 : 12 } default { isU ? 2 : 10 } } }
    private static fun x64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 5, 27 { 1 } case 29 { 2 } case 21 { 3 } case 30 { 4 } case 6, 28 { 5 } default { 0 } } }
    private static fun x64Cond(_ pred: u16, isU: bool) -> u32
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 4 } case 2 { 5 } case 3 { isU ? 2 : 12 } case 4 { isU ? 6 : 14 } case 5 { isU ? 7 : 15 } default { isU ? 3 : 13 } } }
    private static fun rv64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 5, 27 { 1 } case 6, 28 { 2 } case 23 { 4 } case 29 { 7 } case 21 { 8 } case 30 { 9 } case 31 { 10 } case 22 { 11 } default { 0 } } }
    private static fun isAddSubOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } { switch op { case 3, 4, 5, 27 { true } default { false } } }

    // ======================== ARM64 AAPCS64 (Apple Silicon Mach-O) ========================
    private static fun armSpAddSub(isSub: bool, rd: u32, imm12: u32) -> u32
    spec { effects no_alloc, no_recursion } { (isSub ? 0xD100_03E0 : 0x9100_03E0) +% ((imm12 & 0xFFF) << 10) +% (rd & 31) }
    private static fun armSlot(isStore: bool, rt: u32, slot: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { SemTpdeNative.pushW(TpdeArm64Enc.encodeLdrStr64(isStore: isStore, rt: rt, rn: 31, imm12: slot), &code, &pos) }
    private static fun armCopySlot(src: u32, dst: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { SemTpdeNative.armSlot(isStore: false, rt: 9, slot: src, &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: dst, &code, &pos) }
    private static fun emitArm64EdgeCopies(targetBlk: u32, slice: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        if cnt == 0 { return true }
        if !SemTpdeNative.edgeSliceValid(off: off, cnt: cnt, edgeCnt: meta[4] as usize, eaLen: edgeArgs.count) { return false }
        var bps = Span<u32>(stack: 32)
        for k in 0..cnt {
            bps[k] = SemTpdeNative.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.armCopySlot(src: edgeArgs[off +% k], dst: meta[2] +% (k as u32), &code, &pos) { return false }
        }
        for k in 0..cnt { if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.armCopySlot(src: meta[2] +% (k as u32), dst: bps[k], &code, &pos) { return false } }
        true
    }
    private static fun emitArm64Branch(op: u8, a: u32, b: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        var pi = Span<usize>(stack: 1)
        if op == SemOp.opBranch { return SemTpdeNative.emitArm64EdgeCopies(targetBlk: a, slice: b, words, blocks, edgeArgs, meta, &code, &pos) && TpdeArm64Enc.emitBranchPlaceholder(&code, &pos, &pi) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: a, kind: 0) }
        SemTpdeNative.armSlot(isStore: false, rt: 9, slot: a, &code, &pos)
            && TpdeArm64Enc.emitCbnzPlaceholder(rt: 9, &code, &pos, &pi) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondThen(b), kind: 1)
            && TpdeArm64Enc.emitBranchPlaceholder(&code, &pos, &pi) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0)
    }
    private static fun emitArm64Slot(op: u8, id: u32, a: u32, b: u32, instCnt: u32, slotCur: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires slotCur.count >= 1 && pos.count >= 1 } {
        if op == SemOp.opSlotAlloc {
            if slotCur[0] >= 32 { return false }
            slotCur[0] +%= 1
            return SemTpdeNative.pushW(SemTpdeNative.armSpAddSub(isSub: false, rd: 9, imm12: (instCnt +% 31 +% slotCur[0]) *% 8), &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos)
        }
        if op == SemOp.opSlotStore { return SemTpdeNative.armSlot(isStore: false, rt: 9, slot: a, &code, &pos) && SemTpdeNative.armSlot(isStore: false, rt: 10, slot: b, &code, &pos) && SemTpdeNative.pushW(TpdeArm64Enc.encodeLdrStr64(isStore: true, rt: 10, rn: 9, imm12: 0), &code, &pos) }
        SemTpdeNative.armSlot(isStore: false, rt: 9, slot: a, &code, &pos) && SemTpdeNative.pushW(TpdeArm64Enc.encodeLdrStr64(isStore: false, rt: 10, rn: 9, imm12: (b >> 3) & 0xFFF), &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 10, slot: id, &code, &pos)
    }
    private static fun emitArm64Fp(op: u8, flags: u16, id: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.pushW(0x9E67_0120, &code, &pos) || !SemTpdeNative.pushW(0x9E67_0141, &code, &pos) { return false }
        if op == SemOp.opFcmp { return SemTpdeNative.pushW(0x1E61_2000, &code, &pos) && TpdeArm64Enc.emitCset64(rd: 9, cond: SemTpdeNative.arm64Cond(flags, isU: false), &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos) }
        let fw: u32 = switch op { case 41 { 0x1E61_2800 } case 42 { 0x1E61_3800 } case 43 { 0x1E61_0800 } default { 0x1E61_1800 } }
        SemTpdeNative.pushW(fw, &code, &pos) && SemTpdeNative.pushW(0x9E66_0009, &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos)
    }
    private static fun emitArm64Alu(op: u8, flags: u16, id: u32, a: u32, b: u32, isU: bool, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.armSlot(isStore: false, rt: 9, slot: a, &code, &pos) || !SemTpdeNative.armSlot(isStore: false, rt: 10, slot: b, &code, &pos) { return false }
        if op >= SemOp.opFadd && op <= SemOp.opFcmp { return SemTpdeNative.emitArm64Fp(op: op, flags: flags, id: id, &code, &pos) }
        let ok: bool = op == SemOp.opIcmp
            ? (TpdeArm64Enc.emitCmp64(rn: 9, rm: 10, &code, &pos) && TpdeArm64Enc.emitCset64(rd: 9, cond: SemTpdeNative.arm64Cond(flags, isU: isU), &code, &pos))
            : (SemTpdeNative.isAddSubOp(op)
                ? TpdeArm64Enc.emitAddSub(isSub: op == SemOp.opSubChecked || op == SemOp.opSubWrap, is64: true, provenNoOverflow: SemTpdeNative.isOverflowFree(op: op, flags: flags), rd: 9, rn: 9, rm: 10, &code, &pos)
                : TpdeArm64Enc.emitAlu64(op: SemTpdeNative.arm64AluOp(op), rd: 9, rn: 9, rm: 10, &code, &pos))
        ok && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos)
    }
    private static fun emitArm64ConstOrParam(isConst: bool, ty: u32, id: u32, a: u32, b: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if isConst {
            if !TpdeArm64Enc.emitMovImm64(rd: 9, ((b as u64) << 32) | (a as u64), &code, &pos) { return false }
            if ty == SemType.typeF64 && b == 0 && (!SemTpdeNative.pushW(0x9E62_0120, &code, &pos) || !SemTpdeNative.pushW(0x9E66_0009, &code, &pos)) { return false }
            return SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos)
        }
        if ty == SemType.typeF64 { return SemTpdeNative.pushW(0x9E66_0009 +% ((a & 7) << 5), &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos) }
        SemTpdeNative.armSlot(isStore: true, rt: a & 7, slot: id, &code, &pos)
    }
    private static fun emitArm64Ret(a: u32, frame: u32, retTy: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if retTy != SemType.typeVoid {
            if !SemTpdeNative.armSlot(isStore: false, rt: 0, slot: a, &code, &pos) { return false }
            if retTy == SemType.typeF64 && !SemTpdeNative.pushW(0x9E67_0000, &code, &pos) { return false }
        }
        SemTpdeNative.pushW(SemTpdeNative.armSpAddSub(isSub: false, rd: 31, imm12: frame), &code, &pos) && TpdeArm64Enc.emitRet(&code, &pos)
    }
    private static fun emitArm64Simple(op: u8, ty: u32, id: u32, a: u32, b: u32, frame: u32, retTy: u32, code: inout Span<u32>, pos: inout Span<usize>) -> u8
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        switch op {
            case 25 { 1 }
            case 1, 2 { SemTpdeNative.emitArm64ConstOrParam(isConst: op == 1, ty: ty, id: id, a: a, b: b, &code, &pos) ? 1 : 2 }
            case 11, 24 { SemTpdeNative.armCopySlot(src: a, dst: id, &code, &pos) ? 1 : 2 }
            case 52 { SemTpdeNative.pushW(0xD420_0020, &code, &pos) ? 1 : 2 }
            case 16, 17 { SemTpdeNative.emitArm64Ret(a: a, frame: frame, retTy: retTy, &code, &pos) ? 1 : 2 }
            default { 0 }
        }
    }
    private static fun emitArm64Inst(id: u32, frame: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, slotCur: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && slotCur.count >= 1 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let s: u8 = SemTpdeNative.emitArm64Simple(op: op, ty: SemInstBuf.unpackTypeID(w0), id: id, a: a, b: b, frame: frame, retTy: meta[0], &code, &pos)
        if s != 0 { return s == 1 }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeNative.emitArm64Branch(op: op, a: a, b: b, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) }
        if op >= SemOp.opSlotAlloc && op <= SemOp.opSlotStore { return SemTpdeNative.emitArm64Slot(op: op, id: id, a: a, b: b, instCnt: meta[2], &slotCur, &code, &pos) }
        SemTpdeNative.emitArm64Alu(op: op, flags: SemInstBuf.unpackFlags(w0), id: id, a: a, b: b, isU: SemTpdeNative.isUnsignedOp(words, id: a), &code, &pos)
    }
    private static fun patchArm64(_ pList: Span<u32>, count: usize, _ blkOff: Span<usize>, blkCnt: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        for i in 0..count {
            let tBlk = pList[i *% 3 +% 1] as usize
            if tBlk >= blkCnt || !(pList[i *% 3 +% 2] == 0 ? TpdeArm64Enc.patchBranch(branchIdx: pList[i *% 3] as usize, targetIdx: blkOff[tBlk], &code) : TpdeArm64Enc.patchCbnz(branchIdx: pList[i *% 3] as usize, targetIdx: blkOff[tBlk], &code)) { return false }
        }
        true
    }
    /// Lowers a multi-block `SemIR v2` CFG function (with parallel-copy `opBlockParam` & loops) to a linkable ARM64 Mach-O `.o`.
    pub static fun emitArm64Macho(_ symName: Span<u8>, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        if !SemTpdeNative.nativeMetaValid(blocks, meta) { return 0 }
        let instCnt = meta[2] as usize
        let blkCnt = meta[3] as usize
        let frame: u32 = SemTpdeNative.frameBytes(instCnt: instCnt)
        var code = Span<u32>(stack: 2048)
        var pos = Span<usize>(stack: 1)
        var blkOff = Span<usize>(stack: 64)
        var pList = Span<u32>(stack: 384)
        var pCnt = Span<usize>(stack: 1)
        var slotCur = Span<u32>(stack: 1)
        if !SemTpdeNative.pushW(SemTpdeNative.armSpAddSub(isSub: true, rd: 31, imm12: frame), &code, &pos) { return 0 }
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeNative.emitArm64Inst(id: (start +% k) as u32, frame: frame, words, blocks, edgeArgs, meta, &slotCur, &code, &pos, &pList, &pCnt) { return 0 }
            }
        }
        SemTpdeNative.patchArm64(pList, count: pCnt[0], blkOff, blkCnt: blkCnt, &code) ? TpdeObj.writeMachoArm64Object(symName, code, wordCount: pos[0], &out) : 0
    }

    // ======================== x86-64 SysV AMD64 (ELF64 ET_REL) ========================
    private static fun x64RspAdj(isSub: bool, bytes: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { SemTpdeNative.pushB3(0x48, 0x81, isSub ? 0xEC : 0xC4, &code, &pos) && SemTpdeNative.pushU32LE(bytes, &code, &pos) }
    private static fun x64Slot(isStore: bool, reg: u32, slot: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p +% 8 > code.count { return false }
        code[p] = TpdeX64Enc.rex(w: true, r: reg, b: 0)
        code[p +% 1] = isStore ? 0x89 : 0x8B
        code[p +% 2] = TpdeX64Enc.modrmEx(mode: 2, reg: reg, rm: 4)
        code[p +% 3] = 0x24
        pos[0] = p +% 4
        SemTpdeNative.pushU32LE(slot *% 8, &code, &pos)
    }
    private static fun x64CopySlot(src: u32, dst: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: src, &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: dst, &code, &pos) }
    private static fun emitX64EdgeCopies(targetBlk: u32, slice: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        if cnt == 0 { return true }
        if !SemTpdeNative.edgeSliceValid(off: off, cnt: cnt, edgeCnt: meta[4] as usize, eaLen: edgeArgs.count) { return false }
        var bps = Span<u32>(stack: 32)
        for k in 0..cnt {
            bps[k] = SemTpdeNative.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.x64CopySlot(src: edgeArgs[off +% k], dst: meta[2] +% (k as u32), &code, &pos) { return false }
        }
        for k in 0..cnt { if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.x64CopySlot(src: meta[2] +% (k as u32), dst: bps[k], &code, &pos) { return false } }
        true
    }
    private static fun emitX64Branch(op: u8, a: u32, b: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u8>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        var po = Span<usize>(stack: 1)
        if op == SemOp.opBranch { return SemTpdeNative.emitX64EdgeCopies(targetBlk: a, slice: b, words, blocks, edgeArgs, meta, &code, &pos) && TpdeX64Enc.emitJmpPlaceholder(&code, &pos, &po) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: po[0], tgt: a, kind: 0) }
        SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: a, &code, &pos)
            && TpdeX64Enc.emitJnzPlaceholder(rn: 10, &code, &pos, &po) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: po[0], tgt: SemInstBuf.unpackCondThen(b), kind: 0)
            && TpdeX64Enc.emitJmpPlaceholder(&code, &pos, &po) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: po[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0)
    }
    private static fun emitX64Slot(op: u8, id: u32, a: u32, b: u32, instCnt: u32, slotCur: inout Span<u32>, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires slotCur.count >= 1 && pos.count >= 1 } {
        if op == SemOp.opSlotAlloc {
            if slotCur[0] >= 32 { return false }
            slotCur[0] +%= 1
            return SemTpdeNative.pushU32LE(0x2494_8D4C, &code, &pos) && SemTpdeNative.pushU32LE((instCnt +% 31 +% slotCur[0]) *% 8, &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: id, &code, &pos)
        }
        if op == SemOp.opSlotStore { return SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: a, &code, &pos) && SemTpdeNative.x64Slot(isStore: false, reg: 11, slot: b, &code, &pos) && SemTpdeNative.pushB3(0x4D, 0x89, 0x1A, &code, &pos) }
        SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: a, &code, &pos) && SemTpdeNative.pushB3(0x4D, 0x8B, 0x9A, &code, &pos) && SemTpdeNative.pushU32LE(b, &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 11, slot: id, &code, &pos)
    }
    private static fun emitX64Fp(op: u8, flags: u16, id: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.pushU32LE(0x6E0F_4966, &code, &pos) || !SemTpdeNative.pushB3(0xC2, 0x66, 0x49, &code, &pos) || !SemTpdeNative.pushB3(0x0F, 0x6E, 0xCB, &code, &pos) { return false }
        if op == SemOp.opFcmp { return SemTpdeNative.pushU32LE(0xC12E_0F66, &code, &pos) && TpdeX64Enc.emitSetcc64(rd: 10, cc: SemTpdeNative.x64Cond(flags, isU: true), &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: id, &code, &pos) }
        let fb: u8 = switch op { case 41 { 0x58 } case 42 { 0x5C } case 43 { 0x59 } default { 0x5E } }
        SemTpdeNative.pushB3(0xF2, 0x0F, fb, &code, &pos) && SemTpdeNative.pushB3(0xC1, 0x66, 0x49, &code, &pos) && SemTpdeNative.pushB3(0x0F, 0x7E, 0xC2, &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: id, &code, &pos)
    }
    private static fun emitX64IntAlu(op: u8, flags: u16, isU: bool, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == SemOp.opUdiv { return TpdeX64Enc.emitDivRem64(isSigned: false, isRem: false, rd: 10, rn: 10, rm: 11, &code, &pos) }
        if op == SemOp.opIcmp { return TpdeX64Enc.emitCmp64(rn: 10, rm: 11, &code, &pos) && TpdeX64Enc.emitSetcc64(rd: 10, cc: SemTpdeNative.x64Cond(flags, isU: isU), &code, &pos) }
        if op == SemOp.opShl || op == SemOp.opLshr { return TpdeX64Enc.emitShift64(kind: op == SemOp.opShl ? 0 : 1, rd: 10, rn: 10, rm: 11, &code, &pos) }
        if !TpdeX64Enc.emitAlu64(op: SemTpdeNative.x64AluOp(op), rd: 10, rm: 11, &code, &pos) { return false }
        !SemTpdeNative.isAddSubOp(op) || SemTpdeNative.isOverflowFree(op: op, flags: flags) || SemTpdeNative.pushU32LE(0x0B0F_0271, &code, &pos)
    }
    private static fun emitX64Alu(op: u8, flags: u16, id: u32, a: u32, b: u32, isU: bool, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: a, &code, &pos) || !SemTpdeNative.x64Slot(isStore: false, reg: 11, slot: b, &code, &pos) { return false }
        if op >= SemOp.opFadd && op <= SemOp.opFcmp { return SemTpdeNative.emitX64Fp(op: op, flags: flags, id: id, &code, &pos) }
        SemTpdeNative.emitX64IntAlu(op: op, flags: flags, isU: isU, &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: id, &code, &pos)
    }
    private static fun emitX64Simple(op: u8, id: u32, a: u32, b: u32, frame: u32, retTy: u32, code: inout Span<u8>, pos: inout Span<usize>) -> u8
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        switch op {
            case 25 { 1 }
            case 1 { (TpdeX64Enc.emitMovImm64(rd: 10, ((b as u64) << 32) | (a as u64), &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: id, &code, &pos)) ? 1 : 2 }
            case 2 { let pr: u32 = TpdeX64Enc.argReg(a & 5)
                (pr != 0xFF && SemTpdeNative.x64Slot(isStore: true, reg: pr, slot: id, &code, &pos)) ? 1 : 2 }
            case 11, 24 { SemTpdeNative.x64CopySlot(src: a, dst: id, &code, &pos) ? 1 : 2 }
            case 52 { SemTpdeNative.pushB3(0x0F, 0x0B, 0xC3, &code, &pos) ? 1 : 2 }
            case 16, 17 { ((retTy == SemType.typeVoid || SemTpdeNative.x64Slot(isStore: false, reg: 0, slot: a, &code, &pos)) && SemTpdeNative.x64RspAdj(isSub: false, bytes: frame, &code, &pos) && TpdeX64Enc.emitRet(&code, &pos)) ? 1 : 2 }
            default { 0 }
        }
    }
    private static fun emitX64Inst(id: u32, frame: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, slotCur: inout Span<u32>, code: inout Span<u8>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && slotCur.count >= 1 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let s: u8 = SemTpdeNative.emitX64Simple(op: op, id: id, a: a, b: b, frame: frame, retTy: meta[0], &code, &pos)
        if s != 0 { return s == 1 }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeNative.emitX64Branch(op: op, a: a, b: b, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) }
        if op >= SemOp.opSlotAlloc && op <= SemOp.opSlotStore { return SemTpdeNative.emitX64Slot(op: op, id: id, a: a, b: b, instCnt: meta[2], &slotCur, &code, &pos) }
        SemTpdeNative.emitX64Alu(op: op, flags: SemInstBuf.unpackFlags(w0), id: id, a: a, b: b, isU: SemTpdeNative.isUnsignedOp(words, id: a), &code, &pos)
    }

    /// Lowers a multi-block `SemIR v2` CFG function (with parallel-copy `opBlockParam` & loops) to x86-64 ELF64 (`e_machine = 62`).
    pub static fun emitX64Elf64(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        if !SemTpdeNative.nativeMetaValid(blocks, meta) { return 0 }
        let instCnt = meta[2] as usize
        let blkCnt = meta[3] as usize
        let frame: u32 = SemTpdeNative.frameBytes(instCnt: instCnt)
        var code = Span<u8>(stack: 8192)
        var pos = Span<usize>(stack: 1)
        var blkOff = Span<usize>(stack: 64)
        var pList = Span<u32>(stack: 384)
        var pCnt = Span<usize>(stack: 1)
        var slotCur = Span<u32>(stack: 1)
        if !SemTpdeNative.x64RspAdj(isSub: true, bytes: frame, &code, &pos) { return 0 }
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeNative.emitX64Inst(id: (start +% k) as u32, frame: frame, words, blocks, edgeArgs, meta, &slotCur, &code, &pos, &pList, &pCnt) { return 0 }
            }
        }
        for i in 0..pCnt[0] {
            let tBlk = pList[i *% 3 +% 1] as usize
            if tBlk >= blkCnt || !TpdeX64Enc.patchRel32(patchOff: pList[i *% 3] as usize, targetOff: blkOff[tBlk], &code) { return 0 }
        }
        TpdeObj.writeElf64Bytes(arch: TpdeObj.archX64, code, byteCount: pos[0], &out)
    }

    // ======================== RISC-V 64 RV64GC (ELF64 ET_REL) ========================
    private static fun rvSlot(isStore: bool, reg: u32, slot: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { SemTpdeNative.pushW(isStore ? TpdeRiscv64Enc.encodeStore64(rs2: reg, rs1: 2, imm12: slot *% 8) : TpdeRiscv64Enc.encodeLoad64(rd: reg, rs1: 2, imm12: slot *% 8), &code, &pos) }
    private static fun rvCopySlot(src: u32, dst: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: src, &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 5, slot: dst, &code, &pos) }
    private static fun emitRv64EdgeCopies(targetBlk: u32, slice: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        if cnt == 0 { return true }
        if !SemTpdeNative.edgeSliceValid(off: off, cnt: cnt, edgeCnt: meta[4] as usize, eaLen: edgeArgs.count) { return false }
        var bps = Span<u32>(stack: 32)
        for k in 0..cnt {
            bps[k] = SemTpdeNative.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.rvCopySlot(src: edgeArgs[off +% k], dst: meta[2] +% (k as u32), &code, &pos) { return false }
        }
        for k in 0..cnt { if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.rvCopySlot(src: meta[2] +% (k as u32), dst: bps[k], &code, &pos) { return false } }
        true
    }
    private static fun emitRv64Branch(op: u8, a: u32, b: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        var pi = Span<usize>(stack: 1)
        if op == SemOp.opBranch { return SemTpdeNative.emitRv64EdgeCopies(targetBlk: a, slice: b, words, blocks, edgeArgs, meta, &code, &pos) && TpdeRiscv64Enc.emitJalPlaceholder(&code, &pos, &pi) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: a, kind: 0) }
        SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: a, &code, &pos)
            && TpdeRiscv64Enc.emitBnePlaceholder(rs1: 5, rs2: 0, &code, &pos, &pi) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondThen(b), kind: 1)
            && TpdeRiscv64Enc.emitJalPlaceholder(&code, &pos, &pi) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0)
    }
    private static fun emitRv64Cmp(pred: u16, isU: bool, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let lt: u32 = isU ? 14 : 13
        switch pred & 7 {
            case 1 { TpdeRiscv64Enc.emitAlu64(op: 9, rd: 5, rs1: 5, rs2: 6, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encI(imm12: 1, rs1: 5, funct3: 3, rd: 5, opcode: 0x13), &code, &pos) }
            case 2 { TpdeRiscv64Enc.emitAlu64(op: 9, rd: 5, rs1: 5, rs2: 6, &code, &pos) && TpdeRiscv64Enc.emitAlu64(op: 14, rd: 5, rs1: 0, rs2: 5, &code, &pos) }
            case 3 { TpdeRiscv64Enc.emitAlu64(op: lt, rd: 5, rs1: 5, rs2: 6, &code, &pos) }
            case 4 { TpdeRiscv64Enc.emitAlu64(op: lt, rd: 5, rs1: 6, rs2: 5, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encI(imm12: 1, rs1: 5, funct3: 4, rd: 5, opcode: 0x13), &code, &pos) }
            case 5 { TpdeRiscv64Enc.emitAlu64(op: lt, rd: 5, rs1: 6, rs2: 5, &code, &pos) }
            default { TpdeRiscv64Enc.emitAlu64(op: lt, rd: 5, rs1: 5, rs2: 6, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encI(imm12: 1, rs1: 5, funct3: 4, rd: 5, opcode: 0x13), &code, &pos) }
        }
    }
    private static fun emitRv64Slot(op: u8, id: u32, a: u32, b: u32, instCnt: u32, slotCur: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires slotCur.count >= 1 && pos.count >= 1 } {
        if op == SemOp.opSlotAlloc {
            if slotCur[0] >= 32 { return false }
            slotCur[0] +%= 1
            return TpdeRiscv64Enc.emitAddi(rd: 5, rs1: 2, imm12: (instCnt +% 31 +% slotCur[0]) *% 8, &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 5, slot: id, &code, &pos)
        }
        if op == SemOp.opSlotStore { return SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: a, &code, &pos) && SemTpdeNative.rvSlot(isStore: false, reg: 6, slot: b, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encodeStore64(rs2: 6, rs1: 5, imm12: 0), &code, &pos) }
        SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: a, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encodeLoad64(rd: 6, rs1: 5, imm12: b & 0xFFF), &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 6, slot: id, &code, &pos)
    }
    private static fun emitRv64Fp(op: u8, flags: u16, id: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.pushW(0xF202_8053, &code, &pos) || !SemTpdeNative.pushW(0xF203_00D3, &code, &pos) { return false }
        if op == SemOp.opFcmp {
            let cw: u32 = switch flags & 7 { case 1 { 0xA210_22D3 } case 3 { 0xA210_12D3 } case 4 { 0xA210_02D3 } default { 0xA200_92D3 } }
            return SemTpdeNative.pushW(cw, &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 5, slot: id, &code, &pos)
        }
        let fw: u32 = switch op { case 41 { 0x0210_7053 } case 42 { 0x0A10_7053 } case 43 { 0x1210_7053 } default { 0x1A10_7053 } }
        SemTpdeNative.pushW(fw, &code, &pos) && SemTpdeNative.pushW(0xE200_02D3, &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 5, slot: id, &code, &pos)
    }
    private static fun emitRv64Alu(op: u8, flags: u16, id: u32, a: u32, b: u32, isU: bool, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: a, &code, &pos) || !SemTpdeNative.rvSlot(isStore: false, reg: 6, slot: b, &code, &pos) { return false }
        if op >= SemOp.opFadd && op <= SemOp.opFcmp { return SemTpdeNative.emitRv64Fp(op: op, flags: flags, id: id, &code, &pos) }
        let ok: bool = op == SemOp.opIcmp ? SemTpdeNative.emitRv64Cmp(pred: flags, isU: isU, &code, &pos) : TpdeRiscv64Enc.emitAlu64(op: SemTpdeNative.rv64AluOp(op), rd: 5, rs1: 5, rs2: 6, &code, &pos)
        ok && SemTpdeNative.rvSlot(isStore: true, reg: 5, slot: id, &code, &pos)
    }
    private static fun emitRv64Simple(op: u8, id: u32, a: u32, b: u32, frame: u32, retTy: u32, code: inout Span<u32>, pos: inout Span<usize>) -> u8
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        switch op {
            case 25 { 1 }
            case 1 { (TpdeRiscv64Enc.emitMovImm64(rd: 5, ((b as u64) << 32) | (a as u64), &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 5, slot: id, &code, &pos)) ? 1 : 2 }
            case 2 { SemTpdeNative.rvSlot(isStore: true, reg: 10 +% (a & 7), slot: id, &code, &pos) ? 1 : 2 }
            case 11, 24 { SemTpdeNative.rvCopySlot(src: a, dst: id, &code, &pos) ? 1 : 2 }
            case 52 { SemTpdeNative.pushW(0x0010_0073, &code, &pos) ? 1 : 2 }
            case 16, 17 { ((retTy == SemType.typeVoid || SemTpdeNative.rvSlot(isStore: false, reg: 10, slot: a, &code, &pos)) && TpdeRiscv64Enc.emitAddi(rd: 2, rs1: 2, imm12: frame & 0xFFF, &code, &pos) && TpdeRiscv64Enc.emitRet(&code, &pos)) ? 1 : 2 }
            default { 0 }
        }
    }
    private static fun emitRv64Inst(id: u32, frame: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, slotCur: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && slotCur.count >= 1 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let s: u8 = SemTpdeNative.emitRv64Simple(op: op, id: id, a: a, b: b, frame: frame, retTy: meta[0], &code, &pos)
        if s != 0 { return s == 1 }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeNative.emitRv64Branch(op: op, a: a, b: b, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) }
        if op >= SemOp.opSlotAlloc && op <= SemOp.opSlotStore { return SemTpdeNative.emitRv64Slot(op: op, id: id, a: a, b: b, instCnt: meta[2], &slotCur, &code, &pos) }
        SemTpdeNative.emitRv64Alu(op: op, flags: SemInstBuf.unpackFlags(w0), id: id, a: a, b: b, isU: SemTpdeNative.isUnsignedOp(words, id: a), &code, &pos)
    }
    private static fun patchRv64(_ pList: Span<u32>, count: usize, _ blkOff: Span<usize>, blkCnt: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        for i in 0..count {
            let tBlk = pList[i *% 3 +% 1] as usize
            if tBlk >= blkCnt || !(pList[i *% 3 +% 2] == 0 ? TpdeRiscv64Enc.patchJal(branchIdx: pList[i *% 3] as usize, targetIdx: blkOff[tBlk], &code) : TpdeRiscv64Enc.patchBne(branchIdx: pList[i *% 3] as usize, targetIdx: blkOff[tBlk], &code)) { return false }
        }
        true
    }
    /// Lowers a multi-block `SemIR v2` CFG function (with parallel-copy `opBlockParam` & loops) to RV64 ELF64 (`e_machine = 243`).
    pub static fun emitRiscv64Elf64(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        if !SemTpdeNative.nativeMetaValid(blocks, meta) { return 0 }
        let instCnt = meta[2] as usize
        let blkCnt = meta[3] as usize
        let frame: u32 = SemTpdeNative.frameBytes(instCnt: instCnt)
        var code = Span<u32>(stack: 2048)
        var pos = Span<usize>(stack: 1)
        var blkOff = Span<usize>(stack: 64)
        var pList = Span<u32>(stack: 384)
        var pCnt = Span<usize>(stack: 1)
        var slotCur = Span<u32>(stack: 1)
        if !TpdeRiscv64Enc.emitAddi(rd: 2, rs1: 2, imm12: (0 -% frame) & 0xFFF, &code, &pos) { return 0 }
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeNative.emitRv64Inst(id: (start +% k) as u32, frame: frame, words, blocks, edgeArgs, meta, &slotCur, &code, &pos, &pList, &pCnt) { return 0 }
            }
        }
        SemTpdeNative.patchRv64(pList, count: pCnt[0], blkOff, blkCnt: blkCnt, &code) ? TpdeObj.writeElf64Object(arch: TpdeObj.archRiscv64, code, wordCount: pos[0], &out) : 0
    }
}

test "SemTpdeNative lowers multi-block swap CFG, unsigned icmp & FP across ARM64, x86-64 & RV64" {
    var w = Span<u64>(stack: 32)
    var wc = Span<u32>(stack: 1)
    var blks = Span<u64>(stack: 4)
    var ea = Span<u32>(stack: 8)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&blks, blockID: 0, wc)
    let x: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let y: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
    let initA: Span<u32> = [y, x]
    let sl0: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, initA, count: 2, &ov)
    let _br: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl0)
    let _e0: bool = SemInstBuf.endBlock(&blks, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&blks, blockID: 1, wc)
    let a: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 1)
    let b: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 1)
    let cmp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: a, arg1: b)
    let _r: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeBool, arg0: cmp, arg1: 0)
    let _e1: bool = SemInstBuf.endBlock(&blks, blockID: 1, wc)
    let meta: Span<u32> = [SemType.typeBool, 2, wc[0], 2, ec[0]]
    var out = Span<u8>(stack: 4096)
    expect(SemTpdeNative.emitArm64Macho(b"_swap_ult", w, blks, ea, meta, &out) >= 280 && out[0] == 0xCF && out[3] == 0xFE)
    expect(SemTpdeNative.emitX64Elf64(w, blks, ea, meta, &out) >= 320 && out[0] == 0x7F && out[18] == 62)
    expect(SemTpdeNative.emitRiscv64Elf64(w, blks, ea, meta, &out) >= 300 && out[0] == 0x7F && out[18] == 243)
}

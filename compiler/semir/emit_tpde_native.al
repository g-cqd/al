/// Multi-Block Native `SemIR v2` -> TPDE Machine-Code Adapter (`compiler/semir/emit_tpde_native.al`, `t948`).
/// Lowers ONE canonical `SemIR v2` (`SemInstBuf` + `blocks` + `edgeArgs`) CFG function with two-phase parallel-copy
/// `opBlockParam` lowering and exact PC-relative branch patching to ARM64 Mach-O, x86-64 ELF64, and RISC-V 64 ELF64.
proven mod compiler.semir.emit_tpde_native

use compiler.semir.inst
use compiler.semir.types
use compiler.tpde.arm64
use compiler.tpde.macho
use compiler.tpde.riscv64
use compiler.tpde.x86_64

/// Native 3-ISA (`ARM64` Mach-O, `x86-64` ELF64, `RV64` ELF64) multi-block CFG + parallel-copy `SemIR v2` lowerer.
pub struct SemTpdeNative {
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
    spec { effects no_alloc, no_recursion; requires meta.count >= 5 } {
        meta[2] > 0 && meta[2] <= 200 && meta[3] > 0 && meta[3] <= 64 && (meta[3] as usize) <= blocks.count
    }
    private static fun frameBytes(instCnt: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        ((((instCnt +% 48) *% 8) +% 15) & (~(15 as usize))) as u32
    }
    private static fun pushW(_ w: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p >= code.count { return false }
        code[p] = w
        pos[0] = p +% 1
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
    private static fun arm64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 6, 28, 43 { 0 } case 29 { 1 } case 21 { 2 } case 30 { 3 } case 31 { 4 } case 22 { 5 } default { 7 } } }
    private static fun arm64Cond(_ pred: u16) -> u32
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 0 } case 2 { 1 } case 3 { 11 } case 4 { 13 } case 5 { 12 } default { 10 } } }
    private static fun x64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 5, 27, 42 { 1 } case 29 { 2 } case 21 { 3 } case 30 { 4 } case 6, 28, 43 { 5 } default { 0 } } }
    private static fun x64Cond(_ pred: u16) -> u32
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 4 } case 2 { 5 } case 3 { 12 } case 4 { 14 } case 5 { 15 } default { 13 } } }
    private static fun rv64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 5, 27, 42 { 1 } case 6, 28, 43 { 2 } case 23 { 4 } case 29 { 7 } case 21 { 8 } case 30 { 9 } case 31 { 10 } case 22 { 11 } default { 0 } } }
    private static fun isAddSubOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } { switch op { case 3, 4, 5, 27, 41, 42 { true } default { false } } }
    private static fun isSubOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } { switch op { case 5, 27, 42 { true } default { false } } }

    // ======================== ARM64 AAPCS64 (Apple Silicon Mach-O) ========================
    private static fun armSpAddSub(isSub: bool, rd: u32, imm12: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (isSub ? 0xD100_03E0 : 0x9100_03E0) +% ((imm12 & 0xFFF) << 10) +% (rd & 31)
    }
    private static fun armSlot(isStore: bool, rt: u32, slot: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        SemTpdeNative.pushW(TpdeArm64Enc.encodeLdrStr64(isStore: isStore, rt: rt, rn: 31, imm12: slot), &code, &pos)
    }
    private static fun edgeSliceValid(off: usize, cnt: usize, edgeCnt: usize, eaLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        off <= edgeCnt && cnt <= edgeCnt -% off && off +% cnt <= eaLen && cnt <= 32
    }
    private static fun armCopySlot(src: u32, dst: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        SemTpdeNative.armSlot(isStore: false, rt: 9, slot: src, &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: dst, &code, &pos)
    }
    private static fun emitArm64EdgeCopies(targetBlk: u32, slice: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        let tmpBase: u32 = meta[2]
        if cnt == 0 { return true }
        if !SemTpdeNative.edgeSliceValid(off: off, cnt: cnt, edgeCnt: meta[4] as usize, eaLen: edgeArgs.count) { return false }
        var bps = Span<u32>(stack: 32)
        for k in 0..cnt {
            bps[k] = SemTpdeNative.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.armCopySlot(src: edgeArgs[off +% k], dst: tmpBase +% (k as u32), &code, &pos) { return false }
        }
        for k in 0..cnt {
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.armCopySlot(src: tmpBase +% (k as u32), dst: bps[k], &code, &pos) { return false }
        }
        true
    }
    private static fun emitArm64Branch(op: u8, a: u32, b: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        var pi = Span<usize>(stack: 1)
        if op == SemOp.opBranch {
            return SemTpdeNative.emitArm64EdgeCopies(targetBlk: a, slice: b, words, blocks, edgeArgs, meta, &code, &pos)
                && TpdeArm64Enc.emitBranchPlaceholder(&code, &pos, &pi)
                && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: a, kind: 0)
        }
        SemTpdeNative.armSlot(isStore: false, rt: 9, slot: a, &code, &pos)
            && TpdeArm64Enc.emitCbnzPlaceholder(rt: 9, &code, &pos, &pi)
            && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondThen(b), kind: 1)
            && TpdeArm64Enc.emitBranchPlaceholder(&code, &pos, &pi)
            && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0)
    }
    private static fun emitArm64Slot(op: u8, id: u32, a: u32, b: u32, instCnt: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == SemOp.opSlotAlloc { return SemTpdeNative.pushW(SemTpdeNative.armSpAddSub(isSub: false, rd: 9, imm12: (instCnt +% 32 +% (id & 15)) *% 8), &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos) }
        if op == SemOp.opSlotStore { return SemTpdeNative.armSlot(isStore: false, rt: 9, slot: a, &code, &pos) && SemTpdeNative.armSlot(isStore: false, rt: 10, slot: b, &code, &pos) && SemTpdeNative.pushW(TpdeArm64Enc.encodeLdrStr64(isStore: true, rt: 10, rn: 9, imm12: 0), &code, &pos) }
        SemTpdeNative.armSlot(isStore: false, rt: 9, slot: a, &code, &pos) && SemTpdeNative.pushW(TpdeArm64Enc.encodeLdrStr64(isStore: false, rt: 10, rn: 9, imm12: (b >> 3) & 0xFFF), &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 10, slot: id, &code, &pos)
    }
    private static fun emitArm64Alu(op: u8, flags: u16, id: u32, a: u32, b: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.armSlot(isStore: false, rt: 9, slot: a, &code, &pos) || !SemTpdeNative.armSlot(isStore: false, rt: 10, slot: b, &code, &pos) { return false }
        let ok: bool = (op == SemOp.opIcmp || op == SemOp.opFcmp)
            ? (TpdeArm64Enc.emitCmp64(rn: 9, rm: 10, &code, &pos) && TpdeArm64Enc.emitCset64(rd: 9, cond: SemTpdeNative.arm64Cond(flags), &code, &pos))
            : (SemTpdeNative.isAddSubOp(op)
                ? TpdeArm64Enc.emitAddSub(isSub: SemTpdeNative.isSubOp(op), is64: true, provenNoOverflow: true, rd: 9, rn: 9, rm: 10, &code, &pos)
                : TpdeArm64Enc.emitAlu64(op: SemTpdeNative.arm64AluOp(op), rd: 9, rn: 9, rm: 10, &code, &pos))
        ok && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos)
    }
    private static fun emitArm64Simple(op: u8, id: u32, a: u32, b: u32, frame: u32, retTy: u32, code: inout Span<u32>, pos: inout Span<usize>) -> u8
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        switch op {
            case 25 { 1 }
            case 1 { (TpdeArm64Enc.emitMovImm64(rd: 9, ((b as u64) << 32) | (a as u64), &code, &pos) && SemTpdeNative.armSlot(isStore: true, rt: 9, slot: id, &code, &pos)) ? 1 : 2 }
            case 2 { SemTpdeNative.armSlot(isStore: true, rt: a & 7, slot: id, &code, &pos) ? 1 : 2 }
            case 11, 24 { SemTpdeNative.armCopySlot(src: a, dst: id, &code, &pos) ? 1 : 2 }
            case 52 { SemTpdeNative.pushW(0xD420_0020, &code, &pos) ? 1 : 2 }
            case 16, 17 { ((retTy == SemType.typeVoid || SemTpdeNative.armSlot(isStore: false, rt: 0, slot: a, &code, &pos)) && SemTpdeNative.pushW(SemTpdeNative.armSpAddSub(isSub: false, rd: 31, imm12: frame), &code, &pos) && TpdeArm64Enc.emitRet(&code, &pos)) ? 1 : 2 }
            default { 0 }
        }
    }
    private static fun emitArm64Inst(id: u32, frame: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let s: u8 = SemTpdeNative.emitArm64Simple(op: op, id: id, a: a, b: b, frame: frame, retTy: meta[0], &code, &pos)
        if s != 0 { return s == 1 }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeNative.emitArm64Branch(op: op, a: a, b: b, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) }
        if op >= SemOp.opSlotAlloc && op <= SemOp.opSlotStore { return SemTpdeNative.emitArm64Slot(op: op, id: id, a: a, b: b, instCnt: meta[2], &code, &pos) }
        SemTpdeNative.emitArm64Alu(op: op, flags: SemInstBuf.unpackFlags(w0), id: id, a: a, b: b, &code, &pos)
    }
    private static fun patchArm64(_ pList: Span<u32>, count: usize, _ blkOff: Span<usize>, blkCnt: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        for i in 0..count {
            let tBlk = pList[i *% 3 +% 1] as usize
            if tBlk >= blkCnt { return false }
            let ok: bool = pList[i *% 3 +% 2] == 0 ? TpdeArm64Enc.patchBranch(branchIdx: pList[i *% 3] as usize, targetIdx: blkOff[tBlk], &code) : TpdeArm64Enc.patchCbnz(branchIdx: pList[i *% 3] as usize, targetIdx: blkOff[tBlk], &code)
            if !ok { return false }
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
        if !SemTpdeNative.pushW(SemTpdeNative.armSpAddSub(isSub: true, rd: 31, imm12: frame), &code, &pos) { return 0 }
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeNative.emitArm64Inst(id: (start +% k) as u32, frame: frame, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) { return 0 }
            }
        }
        if !SemTpdeNative.patchArm64(pList, count: pCnt[0], blkOff, blkCnt: blkCnt, &code) { return 0 }
        TpdeObj.writeMachoArm64Object(symName, code, wordCount: pos[0], &out)
    }

    // ======================== x86-64 SysV AMD64 (ELF64 ET_REL) ========================
    private static fun x64RspAdj(isSub: bool, bytes: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        SemTpdeNative.pushB3(0x48, 0x81, isSub ? 0xEC : 0xC4, &code, &pos) && SemTpdeNative.pushU32LE(bytes, &code, &pos)
    }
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
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: src, &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: dst, &code, &pos)
    }
    private static fun emitX64EdgeCopies(targetBlk: u32, slice: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        let tmpBase: u32 = meta[2]
        if cnt == 0 { return true }
        if !SemTpdeNative.edgeSliceValid(off: off, cnt: cnt, edgeCnt: meta[4] as usize, eaLen: edgeArgs.count) { return false }
        var bps = Span<u32>(stack: 32)
        for k in 0..cnt {
            bps[k] = SemTpdeNative.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.x64CopySlot(src: edgeArgs[off +% k], dst: tmpBase +% (k as u32), &code, &pos) { return false }
        }
        for k in 0..cnt {
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.x64CopySlot(src: tmpBase +% (k as u32), dst: bps[k], &code, &pos) { return false }
        }
        true
    }
    private static fun emitX64Branch(op: u8, a: u32, b: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u8>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        var po = Span<usize>(stack: 1)
        if op == SemOp.opBranch {
            return SemTpdeNative.emitX64EdgeCopies(targetBlk: a, slice: b, words, blocks, edgeArgs, meta, &code, &pos)
                && TpdeX64Enc.emitJmpPlaceholder(&code, &pos, &po) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: po[0], tgt: a, kind: 0)
        }
        SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: a, &code, &pos)
            && TpdeX64Enc.emitJnzPlaceholder(rn: 10, &code, &pos, &po)
            && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: po[0], tgt: SemInstBuf.unpackCondThen(b), kind: 0)
            && TpdeX64Enc.emitJmpPlaceholder(&code, &pos, &po)
            && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: po[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0)
    }
    private static fun emitX64Slot(op: u8, id: u32, a: u32, b: u32, instCnt: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == SemOp.opSlotAlloc { return SemTpdeNative.pushU32LE(0x2494_8D4C, &code, &pos) && SemTpdeNative.pushU32LE((instCnt +% 32 +% (id & 15)) *% 8, &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: id, &code, &pos) }
        if op == SemOp.opSlotStore { return SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: a, &code, &pos) && SemTpdeNative.x64Slot(isStore: false, reg: 11, slot: b, &code, &pos) && SemTpdeNative.pushB3(0x4D, 0x89, 0x1A, &code, &pos) }
        SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: a, &code, &pos) && SemTpdeNative.pushB3(0x4D, 0x8B, 0x9A, &code, &pos) && SemTpdeNative.pushU32LE(b, &code, &pos) && SemTpdeNative.x64Slot(isStore: true, reg: 11, slot: id, &code, &pos)
    }
    private static fun emitX64Alu(op: u8, flags: u16, id: u32, a: u32, b: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.x64Slot(isStore: false, reg: 10, slot: a, &code, &pos) || !SemTpdeNative.x64Slot(isStore: false, reg: 11, slot: b, &code, &pos) { return false }
        let ok: bool = (op == SemOp.opIcmp || op == SemOp.opFcmp)
            ? (TpdeX64Enc.emitCmp64(rn: 10, rm: 11, &code, &pos) && TpdeX64Enc.emitSetcc64(rd: 10, cc: SemTpdeNative.x64Cond(flags), &code, &pos))
            : ((op == SemOp.opShl || op == SemOp.opLshr)
                ? TpdeX64Enc.emitShift64(kind: op == SemOp.opShl ? 0 : 1, rd: 10, rn: 10, rm: 11, &code, &pos)
                : TpdeX64Enc.emitAlu64(op: SemTpdeNative.x64AluOp(op), rd: 10, rm: 11, &code, &pos))
        ok && SemTpdeNative.x64Slot(isStore: true, reg: 10, slot: id, &code, &pos)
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
    private static fun emitX64Inst(id: u32, frame: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u8>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let s: u8 = SemTpdeNative.emitX64Simple(op: op, id: id, a: a, b: b, frame: frame, retTy: meta[0], &code, &pos)
        if s != 0 { return s == 1 }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeNative.emitX64Branch(op: op, a: a, b: b, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) }
        if op >= SemOp.opSlotAlloc && op <= SemOp.opSlotStore { return SemTpdeNative.emitX64Slot(op: op, id: id, a: a, b: b, instCnt: meta[2], &code, &pos) }
        SemTpdeNative.emitX64Alu(op: op, flags: SemInstBuf.unpackFlags(w0), id: id, a: a, b: b, &code, &pos)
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
        if !SemTpdeNative.x64RspAdj(isSub: true, bytes: frame, &code, &pos) { return 0 }
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeNative.emitX64Inst(id: (start +% k) as u32, frame: frame, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) { return 0 }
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
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let w: u32 = isStore ? TpdeRiscv64Enc.encodeStore64(rs2: reg, rs1: 2, imm12: slot *% 8) : TpdeRiscv64Enc.encodeLoad64(rd: reg, rs1: 2, imm12: slot *% 8)
        SemTpdeNative.pushW(w, &code, &pos)
    }
    private static fun rvCopySlot(src: u32, dst: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: src, &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 5, slot: dst, &code, &pos)
    }
    private static fun emitRv64EdgeCopies(targetBlk: u32, slice: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        let tmpBase: u32 = meta[2]
        if cnt == 0 { return true }
        if !SemTpdeNative.edgeSliceValid(off: off, cnt: cnt, edgeCnt: meta[4] as usize, eaLen: edgeArgs.count) { return false }
        var bps = Span<u32>(stack: 32)
        for k in 0..cnt {
            bps[k] = SemTpdeNative.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.rvCopySlot(src: edgeArgs[off +% k], dst: tmpBase +% (k as u32), &code, &pos) { return false }
        }
        for k in 0..cnt {
            if bps[k] != 0xFFFF_FFFF && !SemTpdeNative.rvCopySlot(src: tmpBase +% (k as u32), dst: bps[k], &code, &pos) { return false }
        }
        true
    }
    private static fun emitRv64Branch(op: u8, a: u32, b: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        var pi = Span<usize>(stack: 1)
        if op == SemOp.opBranch {
            return SemTpdeNative.emitRv64EdgeCopies(targetBlk: a, slice: b, words, blocks, edgeArgs, meta, &code, &pos)
                && TpdeRiscv64Enc.emitJalPlaceholder(&code, &pos, &pi) && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: a, kind: 0)
        }
        SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: a, &code, &pos)
            && TpdeRiscv64Enc.emitBnePlaceholder(rs1: 5, rs2: 0, &code, &pos, &pi)
            && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondThen(b), kind: 1)
            && TpdeRiscv64Enc.emitJalPlaceholder(&code, &pos, &pi)
            && SemTpdeNative.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0)
    }
    private static fun emitRv64Cmp(pred: u16, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        switch pred & 7 {
            case 1 { TpdeRiscv64Enc.emitAlu64(op: 9, rd: 5, rs1: 5, rs2: 6, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encI(imm12: 1, rs1: 5, funct3: 3, rd: 5, opcode: 0x13), &code, &pos) }
            case 2 { TpdeRiscv64Enc.emitAlu64(op: 9, rd: 5, rs1: 5, rs2: 6, &code, &pos) && TpdeRiscv64Enc.emitAlu64(op: 14, rd: 5, rs1: 0, rs2: 5, &code, &pos) }
            case 3 { TpdeRiscv64Enc.emitAlu64(op: 13, rd: 5, rs1: 5, rs2: 6, &code, &pos) }
            case 4 { TpdeRiscv64Enc.emitAlu64(op: 13, rd: 5, rs1: 6, rs2: 5, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encI(imm12: 1, rs1: 5, funct3: 4, rd: 5, opcode: 0x13), &code, &pos) }
            case 5 { TpdeRiscv64Enc.emitAlu64(op: 13, rd: 5, rs1: 6, rs2: 5, &code, &pos) }
            default { TpdeRiscv64Enc.emitAlu64(op: 13, rd: 5, rs1: 5, rs2: 6, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encI(imm12: 1, rs1: 5, funct3: 4, rd: 5, opcode: 0x13), &code, &pos) }
        }
    }
    private static fun emitRv64Slot(op: u8, id: u32, a: u32, b: u32, instCnt: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == SemOp.opSlotAlloc { return TpdeRiscv64Enc.emitAddi(rd: 5, rs1: 2, imm12: (instCnt +% 32 +% (id & 15)) *% 8, &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 5, slot: id, &code, &pos) }
        if op == SemOp.opSlotStore { return SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: a, &code, &pos) && SemTpdeNative.rvSlot(isStore: false, reg: 6, slot: b, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encodeStore64(rs2: 6, rs1: 5, imm12: 0), &code, &pos) }
        SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: a, &code, &pos) && SemTpdeNative.pushW(TpdeRiscv64Enc.encodeLoad64(rd: 6, rs1: 5, imm12: b & 0xFFF), &code, &pos) && SemTpdeNative.rvSlot(isStore: true, reg: 6, slot: id, &code, &pos)
    }
    private static fun emitRv64Alu(op: u8, flags: u16, id: u32, a: u32, b: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !SemTpdeNative.rvSlot(isStore: false, reg: 5, slot: a, &code, &pos) || !SemTpdeNative.rvSlot(isStore: false, reg: 6, slot: b, &code, &pos) { return false }
        let ok: bool = (op == SemOp.opIcmp || op == SemOp.opFcmp) ? SemTpdeNative.emitRv64Cmp(pred: flags, &code, &pos) : TpdeRiscv64Enc.emitAlu64(op: SemTpdeNative.rv64AluOp(op), rd: 5, rs1: 5, rs2: 6, &code, &pos)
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
    private static fun emitRv64Inst(id: u32, frame: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let s: u8 = SemTpdeNative.emitRv64Simple(op: op, id: id, a: a, b: b, frame: frame, retTy: meta[0], &code, &pos)
        if s != 0 { return s == 1 }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeNative.emitRv64Branch(op: op, a: a, b: b, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) }
        if op >= SemOp.opSlotAlloc && op <= SemOp.opSlotStore { return SemTpdeNative.emitRv64Slot(op: op, id: id, a: a, b: b, instCnt: meta[2], &code, &pos) }
        SemTpdeNative.emitRv64Alu(op: op, flags: SemInstBuf.unpackFlags(w0), id: id, a: a, b: b, &code, &pos)
    }
    private static fun patchRv64(_ pList: Span<u32>, count: usize, _ blkOff: Span<usize>, blkCnt: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        for i in 0..count {
            let tBlk = pList[i *% 3 +% 1] as usize
            if tBlk >= blkCnt { return false }
            let ok: bool = pList[i *% 3 +% 2] == 0 ? TpdeRiscv64Enc.patchJal(branchIdx: pList[i *% 3] as usize, targetIdx: blkOff[tBlk], &code) : TpdeRiscv64Enc.patchBne(branchIdx: pList[i *% 3] as usize, targetIdx: blkOff[tBlk], &code)
            if !ok { return false }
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
        if !TpdeRiscv64Enc.emitAddi(rd: 2, rs1: 2, imm12: (0 -% frame) & 0xFFF, &code, &pos) { return 0 }
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeNative.emitRv64Inst(id: (start +% k) as u32, frame: frame, words, blocks, edgeArgs, meta, &code, &pos, &pList, &pCnt) { return 0 }
            }
        }
        if !SemTpdeNative.patchRv64(pList, count: pCnt[0], blkOff, blkCnt: blkCnt, &code) { return 0 }
        TpdeObj.writeElf64Object(arch: TpdeObj.archRiscv64, code, wordCount: pos[0], &out)
    }
}

test "SemTpdeNative lowers multi-block parallel-copy swap CFG across ARM64, x86-64 & RV64" {
    var w = Span<u64>(stack: 32)
    var wc = Span<u32>(stack: 1)
    var blks = Span<u64>(stack: 4)
    var ea = Span<u32>(stack: 8)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&blks, blockID: 0, wc)
    let x: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let y: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let initA: Span<u32> = [y, x]
    let sl0: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, initA, count: 2, &ov)
    let _br: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl0)
    let _e0: bool = SemInstBuf.endBlock(&blks, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&blks, blockID: 1, wc)
    let a: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 1)
    let b: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 1)
    let diff: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSubWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: a, arg1: b)
    let _r: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: diff, arg1: 0)
    let _e1: bool = SemInstBuf.endBlock(&blks, blockID: 1, wc)
    let meta: Span<u32> = [SemType.typeI64, 2, wc[0], 2, ec[0]]
    var out = Span<u8>(stack: 4096)
    expect(SemTpdeNative.emitArm64Macho(b"_swap_sub", w, blks, ea, meta, &out) >= 280 && out[0] == 0xCF && out[3] == 0xFE)
    expect(SemTpdeNative.emitX64Elf64(w, blks, ea, meta, &out) >= 320 && out[0] == 0x7F && out[18] == 62)
    expect(SemTpdeNative.emitRiscv64Elf64(w, blks, ea, meta, &out) >= 300 && out[0] == 0x7F && out[18] == 243)
}

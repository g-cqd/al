/// Thin `SemIR v2` -> Multi-Target TPDE Machine-Code & WebAssembly 1.0 Adapter (`compiler/semir/emit_tpde.al`, `t937`).
/// Lowers ONE canonical `SemIR v2` (`SemInstBuf` + `blocks` + `edgeArgs`) function to ARM64 Mach-O (`0xFEED_FACF`),
/// x86-64 ELF64 (`e_machine=62`), RISC-V 64 ELF64 (`e_machine=243`), and executable WebAssembly 1.0 `.wasm` (`proven mod`).
proven mod compiler.semir.emit_tpde

use compiler.semir.inst
use compiler.semir.types
use compiler.tpde.arm64
use compiler.tpde.macho
use compiler.tpde.riscv64
use compiler.tpde.wasm32_ext
use compiler.tpde.x86_64

/// Thin multi-target `SemIR v2` -> TPDE emitter (ARM64 Mach-O, x86-64 ELF64, RISC-V 64 ELF64 & WebAssembly 1.0).
pub struct SemTpdeEmit {
    private static fun findBlockParamID(_ words: Span<u64>, _ blocks: Span<u64>, targetBlk: u32, paramIdx: u32) -> u32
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
    private static fun collectF64ParamMask(_ words: Span<u64>, instCount: usize) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        var mask: u32 = 0
        for i in 0..instCount {
            let w0: u64 = SemInstBuf.readWord0(words, id: i as u32)
            if SemInstBuf.unpackOp(w0) == SemOp.opParam && SemInstBuf.unpackTypeID(w0) == SemType.typeF64 {
                let pIdx: u32 = SemInstBuf.unpackArg0(SemInstBuf.readWord1(words, id: i as u32))
                if pIdx < 16 { mask |= ((1 as u32) << pIdx) }
            }
        }
        mask
    }
    private static fun wasmIcmpOp(_ pred: u16) -> u8
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 0x51 } case 2 { 0x52 } case 3 { 0x53 } case 4 { 0x57 } case 5 { 0x55 } default { 0x59 } } }
    private static fun wasmFcmpOp(_ pred: u16) -> u8
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 0x61 } case 2 { 0x62 } case 3 { 0x63 } case 4 { 0x65 } case 5 { 0x64 } default { 0x66 } } }
    private static fun wasmIntBinOp(_ op: u8) -> u8
    spec { effects no_alloc, no_recursion } { switch op { case 3, 4 { 0x7C } case 5, 27 { 0x7D } case 6, 28 { 0x7E } case 21 { 0x84 } case 22 { 0x88 } case 23 { 0x80 } case 29 { 0x83 } case 30 { 0x85 } case 31 { 0x86 } default { 0 } } }
    private static fun arm64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 6, 28, 43 { 0 } case 29 { 1 } case 21 { 2 } case 30 { 3 } case 31 { 4 } case 22 { 5 } default { 7 } } }
    private static fun arm64Cond(_ pred: u16) -> u32
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 0 } case 2 { 1 } case 3 { 11 } case 4 { 13 } case 5 { 12 } default { 10 } } }
    private static fun x64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 5, 27, 42 { 1 } case 29 { 2 } case 21 { 3 } case 30 { 4 } case 6, 28, 43 { 5 } default { 0 } } }
    private static fun x64Cond(_ pred: u16) -> u32
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 4 } case 2 { 5 } case 3 { 12 } case 4 { 14 } case 5 { 15 } default { 13 } } }
    private static fun rv64AluOp(_ op: u8) -> u32
    spec { effects no_alloc, no_recursion } { switch op { case 5, 27, 42 { 1 } case 6, 28, 43 { 2 } case 23 { 4 } case 29 { 7 } case 21 { 8 } case 30 { 9 } case 31 { 10 } case 22 { 11 } case 9, 45 { 13 } default { 0 } } }
    private static fun isAddSubOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } { switch op { case 3, 4, 5, 27, 41, 42 { true } default { false } } }
    private static fun isSubOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } { switch op { case 5, 27, 42 { true } default { false } } }
    private static fun isNoopOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } { switch op { case 38, 46, 47, 48 { true } default { false } } }
    private static fun isRetOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } { switch op { case 12, 13, 39 { true } default { false } } }
    private static fun nativeMetaValid(_ blocks: Span<u64>, _ meta: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 5 } {
        meta[2] > 0 && meta[2] <= 256 && meta[3] > 0 && meta[3] <= 64 && (meta[3] as usize) <= blocks.count
    }
    private static fun emitWasmEdgeCopies(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, targetBlk: u32, slice: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 2 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        let edgeCnt = meta[4] as usize
        let pCnt: u32 = meta[1]
        if off > edgeCnt || cnt > edgeCnt -% off || off +% cnt > edgeArgs.count || cnt == 0 || cnt > 32 { return }
        var bps = Span<u32>(stack: 32)
        for k in 0..cnt {
            bps[k] = SemTpdeEmit.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
            if bps[k] != 0xFFFF_FFFF { TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% edgeArgs[off +% k]) as u64, &out, &pos) }
        }
        var rev: usize = cnt
        while rev > 0 limit 32 {
            rev -%= 1
            if bps[rev] != 0xFFFF_FFFF { TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% bps[rev]) as u64, &out, &pos) }
        }
    }
    private static fun emitWasmFpOrSlot(op: u8, id: u32, a: u32, b: u32, flags: u16, pCnt: u32, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if (op >= SemOp.opFadd && op <= SemOp.opFdiv) || op == SemOp.opFcmp {
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% a) as u64, &out, &pos)
            TpdeWasm32Ext.putB(0xBF, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% b) as u64, &out, &pos)
            TpdeWasm32Ext.put2(0xBF, op == SemOp.opFcmp ? SemTpdeEmit.wasmFcmpOp(flags) : (0xA0 +% (op -% SemOp.opFadd)), &out, &pos)
            TpdeWasm32Ext.putB(op == SemOp.opFcmp ? 0xAC : 0xBD, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% id) as u64, &out, &pos)
            return true
        }
        if op == SemOp.opSlotAlloc {
            TpdeWasm32Ext.putOpUleb(0x23, 0, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x41, a >= 8 && a <= 4096 ? (a as i64) : 16, &out, &pos)
            TpdeWasm32Ext.putAll(0x6B, 0x24, 0, 0x23, &out, &pos)
            TpdeWasm32Ext.put2(0, 0xAC, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% id) as u64, &out, &pos)
            return true
        }
        if op == SemOp.opSlotStore {
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% a) as u64, &out, &pos)
            TpdeWasm32Ext.putB(0xA7, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% b) as u64, &out, &pos)
            TpdeWasm32Ext.put2(0x37, 0, &out, &pos)
            TpdeWasm32Ext.putB(0, &out, &pos)
            return true
        }
        if op == SemOp.opSlotLoad {
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% a) as u64, &out, &pos)
            TpdeWasm32Ext.put2(0xA7, 0x29, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0, b as u64, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% id) as u64, &out, &pos)
            return true
        }
        false
    }
    private static fun emitWasmTerm(op: u8, a: u32, b: u32, brDepth: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 7 && pos.count >= 2 } {
        let pCnt: u32 = meta[1]
        let blkLocal = meta[5] as u64
        if op == SemOp.opTrap { TpdeWasm32Ext.putB(0x00, &out, &pos)
            return true }
        if op == SemOp.opRet || op == SemOp.opThrow {
            if meta[0] != SemType.typeVoid {
                TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% a) as u64, &out, &pos)
                if meta[0] == SemType.typeF64 { TpdeWasm32Ext.putB(0xBF, &out, &pos) }
            }
            TpdeWasm32Ext.putB(0x0F, &out, &pos)
            return true
        }
        if op == SemOp.opBranch {
            SemTpdeEmit.emitWasmEdgeCopies(words, blocks, edgeArgs, meta, targetBlk: a, slice: b, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x41, a as i64, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x21, blkLocal, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x0C, brDepth as u64, &out, &pos)
            return true
        }
        if op == SemOp.opCondBr {
            TpdeWasm32Ext.putOpSleb(0x41, SemInstBuf.unpackCondThen(b) as i64, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x41, SemInstBuf.unpackCondElse(b) as i64, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% a) as u64, &out, &pos)
            TpdeWasm32Ext.put2(0xA7, 0x1B, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x21, blkLocal, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x0C, brDepth as u64, &out, &pos)
            return true
        }
        false
    }
    private static fun emitWasmSimple(op: u8, ty: u32, id: u32, a: u32, b: u32, _ meta: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 7 && pos.count >= 2 } {
        let pCnt: u32 = meta[1]
        if op == SemOp.opConst {
            if ty == SemType.typeF64 && b != 0 { TpdeWasm32Ext.putOpSleb(0x42, (((b as u64) << 32) | (a as u64)) as i64, &out, &pos) }
            else if ty == SemType.typeF64 { TpdeWasm32Ext.putOpSleb(0x42, a as i64, &out, &pos)
                TpdeWasm32Ext.put2(0xBA, 0xBD, &out, &pos) }
            else { TpdeWasm32Ext.putOpSleb(0x42, a as i64, &out, &pos) }
            TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% id) as u64, &out, &pos)
            return true
        }
        if op == SemOp.opParam {
            TpdeWasm32Ext.putOpUleb(0x20, a as u64, &out, &pos)
            if a < 16 && ((meta[6] >> a) & 1) != 0 { TpdeWasm32Ext.putB(0xBD, &out, &pos) }
            TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% id) as u64, &out, &pos)
            return true
        }
        if op == SemOp.opMove || op == SemOp.opZext {
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% a) as u64, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% id) as u64, &out, &pos)
            return true
        }
        false
    }
    private static fun emitWasmInst(id: u32, brDepth: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 7 && pos.count >= 2 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        if op == SemOp.opBlockParam { return }
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        if SemTpdeEmit.emitWasmTerm(op: op, a: a, b: b, brDepth: brDepth, words, blocks, edgeArgs, meta, &out, &pos)
            || SemTpdeEmit.emitWasmFpOrSlot(op: op, id: id, a: a, b: b, flags: SemInstBuf.unpackFlags(w0), pCnt: meta[1], &out, &pos)
            || SemTpdeEmit.emitWasmSimple(op: op, ty: SemInstBuf.unpackTypeID(w0), id: id, a: a, b: b, meta, &out, &pos) { return }
        let pCnt: u32 = meta[1]
        if op == SemOp.opIcmp {
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% a) as u64, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% b) as u64, &out, &pos)
            TpdeWasm32Ext.put2(SemTpdeEmit.wasmIcmpOp(SemInstBuf.unpackFlags(w0)), 0xAC, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% id) as u64, &out, &pos)
            return
        }
        let wb: u8 = SemTpdeEmit.wasmIntBinOp(op)
        if wb == 0 { pos[1] = 1
            return }
        TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% a) as u64, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x20, (pCnt +% b) as u64, &out, &pos)
        TpdeWasm32Ext.putB(wb, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x21, (pCnt +% id) as u64, &out, &pos)
    }
    private static fun wasmMetaValid(_ exportName: Span<u8>, _ blocks: Span<u64>, _ meta: Span<u32>, outCap: usize) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 5 } {
        exportName.count > 0 && exportName.count <= 64 && meta[2] > 0 && meta[2] <= 512 && meta[1] <= 16 && meta[3] > 0 && meta[3] <= 64 && (meta[3] as usize) <= blocks.count && outCap >= 64
    }
    private static fun emitWasmBody(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ mExt: Span<u32>, body: inout Span<u8>, bPos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && mExt.count >= 7 && bPos.count >= 2 } {
        let instCnt = mExt[2] as usize
        let blkCnt = mExt[3] as usize
        TpdeWasm32Ext.putOpUleb(2, instCnt as u64, &body, &bPos)
        TpdeWasm32Ext.putB(0x7E, &body, &bPos)
        TpdeWasm32Ext.putAll(1, 0x7F, 0x03, 0x40, &body, &bPos)
        for _ in 0..blkCnt { TpdeWasm32Ext.put2(0x02, 0x40, &body, &bPos) }
        TpdeWasm32Ext.putOpUleb(0x20, mExt[5] as u64, &body, &bPos)
        TpdeWasm32Ext.putOpUleb(0x0E, blkCnt as u64, &body, &bPos)
        for b in 0..blkCnt { TpdeWasm32Ext.putUleb(b as u64, &body, &bPos) }
        TpdeWasm32Ext.putUleb((blkCnt -% 1) as u64, &body, &bPos)
        for b in 0..blkCnt {
            TpdeWasm32Ext.putB(0x0B, &body, &bPos)
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt { SemTpdeEmit.emitWasmInst(id: (start +% k) as u32, brDepth: (blkCnt -% 1 -% b) as u32, words, blocks, edgeArgs, mExt, &body, &bPos) }
            }
        }
        TpdeWasm32Ext.putAll(0x0B, 0x00, 0x0B, 0, &body, &bPos)
        bPos[0] -%= 1
    }

    /// Lowers ONE `SemIR v2` block-parameter SSA function (`meta = [retTypeID, paramCount, instCount, blockCount, edgeCount]`)
    /// directly into a standalone, executable WebAssembly 1.0 `.wasm` module exporting `exportName` + `memory`.
    pub static fun emitWasm32(_ exportName: Span<u8>, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        if !SemTpdeEmit.wasmMetaValid(exportName, blocks, meta, outCap: out.count) { return 0 }
        let f64Mask: u32 = SemTpdeEmit.collectF64ParamMask(words, instCount: meta[2] as usize)
        var fnMeta = Span<u32>(stack: 8)
        fnMeta[2] = meta[1]
        fnMeta[3] = meta[0] == SemType.typeVoid ? 0 : (meta[0] == SemType.typeF64 ? 3 : 1)
        fnMeta[5] = exportName.count as u32
        fnMeta[6] = f64Mask
        var pos = Span<usize>(stack: 2)
        var sec = Span<u8>(stack: 256)
        var sPos = Span<usize>(stack: 2)
        TpdeWasm32Ext.putAll(0x00, 0x61, 0x73, 0x6D, &out, &pos)
        TpdeWasm32Ext.putAll(0x01, 0x00, 0x00, 0x00, &out, &pos)
        TpdeWasm32Ext.putB(1, &sec, &sPos)
        TpdeWasm32Ext.emitFnTypeEntries(fnMeta, fnCount: 1, &sec, &sPos)
        TpdeWasm32Ext.emitSection(id: 1, sec, &sPos, &out, &pos)
        TpdeWasm32Ext.emitPostImportHeaders(impCnt: 0, fnMeta, fnCount: 1, exportName, hasTable: false, &sec, &sPos, &out, &pos)
        var mExt = Span<u32>(stack: 7)
        for i in 0..5 { mExt[i] = meta[i] }
        mExt[5] = meta[1] +% meta[2]
        mExt[6] = f64Mask
        var body = Span<u8>(stack: 8192)
        var bPos = Span<usize>(stack: 2)
        SemTpdeEmit.emitWasmBody(words, blocks, edgeArgs, mExt, &body, &bPos)
        if bPos[1] != 0 { return 0 }
        var codeSec = Span<u8>(stack: 8256)
        var cPos = Span<usize>(stack: 2)
        TpdeWasm32Ext.putB(1, &codeSec, &cPos)
        TpdeWasm32Ext.putUleb(bPos[0] as u64, &codeSec, &cPos)
        TpdeWasm32Ext.putBytes(body, lo: 0, len: bPos[0], &codeSec, &cPos)
        TpdeWasm32Ext.emitSection(id: 10, codeSec, &cPos, &out, &pos)
        pos[1] == 0 ? pos[0] : 0
    }

    private static fun assignRegs(instCount: usize, regBase: u32, regCount: u32, regs: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires regCount > 0 } {
        for i in 0..(instCount < regs.count ? instCount : regs.count) { regs[i] = regBase +% ((i as u32) % regCount) }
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
    private static fun emitArm64EdgeCopies(a: u32, b: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ regs: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && pos.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(b) as usize
        let cnt = SemInstBuf.unpackEdgeCount(b) as usize
        if off +% cnt > edgeArgs.count || cnt > 8 { return }
        for k in 0..cnt {
            let bp: u32 = SemTpdeEmit.findBlockParamID(words, blocks, targetBlk: a, paramIdx: k as u32)
            if bp != 0xFFFF_FFFF { let _m: bool = TpdeArm64Enc.emitMovReg(rd: regs[bp as usize], rn: regs[edgeArgs[off +% k] as usize], &code, &pos) }
        }
    }
    private static fun emitArm64Branch(op: u8, a: u32, b: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ regs: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && pos.count >= 1 && pCnt.count >= 1 } {
        if op == SemOp.opBranch { SemTpdeEmit.emitArm64EdgeCopies(a: a, b: b, words, blocks, edgeArgs, regs, &code, &pos) }
        var pi = Span<usize>(stack: 1)
        let ok: bool = op == SemOp.opBranch ? TpdeArm64Enc.emitBranchPlaceholder(&code, &pos, &pi) : TpdeArm64Enc.emitCbnzPlaceholder(rt: regs[a as usize], &code, &pos, &pi)
        if !ok || !SemTpdeEmit.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: op == SemOp.opBranch ? a : SemInstBuf.unpackCondThen(b), kind: op == SemOp.opBranch ? 0 : 1) { return false }
        op != SemOp.opCondBr || (TpdeArm64Enc.emitBranchPlaceholder(&code, &pos, &pi) && SemTpdeEmit.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0))
    }
    private static fun emitArm64Alu(op: u8, flags: u16, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == SemOp.opIcmp || op == SemOp.opFcmp { return TpdeArm64Enc.emitCmp64(rn: rn, rm: rm, &code, &pos) && TpdeArm64Enc.emitCset64(rd: rd, cond: SemTpdeEmit.arm64Cond(flags), &code, &pos) }
        if SemTpdeEmit.isAddSubOp(op) { return TpdeArm64Enc.emitAddSub(isSub: SemTpdeEmit.isSubOp(op), is64: true, setFlags: false, rd: rd, rn: rn, rm: rm, &code, &pos) }
        TpdeArm64Enc.emitAlu64(op: SemTpdeEmit.arm64AluOp(op), rd: rd, rn: rn, rm: rm, &code, &pos)
    }
    private static fun emitArm64Inst(id: u32, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ regs: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let rd: u32 = regs[id as usize]
        if SemTpdeEmit.isNoopOp(op) { return true }
        if op == SemOp.opConst { return TpdeArm64Enc.emitMovImm64(rd: rd, a as u64, &code, &pos) }
        if op == SemOp.opParam { return TpdeArm64Enc.emitMovReg(rd: rd, rn: a & 7, &code, &pos) }
        if op == SemOp.opMove || op == SemOp.opZext { return TpdeArm64Enc.emitMovReg(rd: rd, rn: regs[a as usize], &code, &pos) }
        if SemTpdeEmit.isRetOp(op) { return TpdeArm64Enc.emitMovReg(rd: 0, rn: op == SemOp.opTrap ? 31 : regs[a as usize], &code, &pos) && TpdeArm64Enc.emitRet(&code, &pos) }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeEmit.emitArm64Branch(op: op, a: a, b: b, words, blocks, edgeArgs, regs, &code, &pos, &pList, &pCnt) }
        SemTpdeEmit.emitArm64Alu(op: op, flags: SemInstBuf.unpackFlags(w0), rd: rd, rn: regs[a as usize], rm: regs[b as usize], &code, &pos)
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

    /// Lowers a `SemIR v2` block-parameter SSA function to ARM64 machine code and wraps it as a Mach-O `.o` (`0xFEED_FACF`).
    pub static fun emitArm64Macho(_ symName: Span<u8>, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        if !SemTpdeEmit.nativeMetaValid(blocks, meta) { return 0 }
        let instCnt = meta[2] as usize
        let blkCnt = meta[3] as usize
        var regs = Span<u32>(stack: 256)
        SemTpdeEmit.assignRegs(instCount: instCnt, regBase: 9, regCount: 7, &regs)
        var code = Span<u32>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        var blkOff = Span<usize>(stack: 64)
        var pList = Span<u32>(stack: 384)
        var pCnt = Span<usize>(stack: 1)
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeEmit.emitArm64Inst(id: (start +% k) as u32, words, blocks, edgeArgs, regs, &code, &pos, &pList, &pCnt) { return 0 }
            }
        }
        if !SemTpdeEmit.patchArm64(pList, count: pCnt[0], blkOff, blkCnt: blkCnt, &code) { return 0 }
        TpdeObj.writeMachoArm64Object(symName, code, wordCount: pos[0], &out)
    }

    private static fun emitX64Branch(op: u8, a: u32, b: u32, _ regs: Span<u32>, code: inout Span<u8>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && pCnt.count >= 1 } {
        var po = Span<usize>(stack: 1)
        let ok: bool = op == SemOp.opBranch ? TpdeX64Enc.emitJmpPlaceholder(&code, &pos, &po) : TpdeX64Enc.emitJnzPlaceholder(rn: regs[a as usize], &code, &pos, &po)
        if !ok || !SemTpdeEmit.recordPatch(&pList, &pCnt, pIdx: po[0], tgt: op == SemOp.opBranch ? a : SemInstBuf.unpackCondThen(b), kind: 0) { return false }
        op != SemOp.opCondBr || (TpdeX64Enc.emitJmpPlaceholder(&code, &pos, &po) && SemTpdeEmit.recordPatch(&pList, &pCnt, pIdx: po[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0))
    }
    private static fun emitX64Alu(op: u8, flags: u16, rd: u32, rn: u32, rm: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == SemOp.opIcmp || op == SemOp.opFcmp { return TpdeX64Enc.emitCmp64(rn: rn, rm: rm, &code, &pos) && TpdeX64Enc.emitSetcc64(rd: rd, cc: SemTpdeEmit.x64Cond(flags), &code, &pos) }
        if op == SemOp.opShl || op == SemOp.opLshr { return TpdeX64Enc.emitShift64(kind: op == SemOp.opShl ? 0 : 1, rd: rd, rn: rn, rm: rm, &code, &pos) }
        TpdeX64Enc.emitMovReg(rd: rd, rn: rn, &code, &pos) && TpdeX64Enc.emitAlu64(op: SemTpdeEmit.x64AluOp(op), rd: rd, rm: rm, &code, &pos)
    }
    private static fun emitX64Inst(id: u32, _ words: Span<u64>, _ regs: Span<u32>, code: inout Span<u8>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let rd: u32 = regs[id as usize]
        if SemTpdeEmit.isNoopOp(op) { return true }
        if op == SemOp.opConst { return TpdeX64Enc.emitMovImm64(rd: rd, a as u64, &code, &pos) }
        if op == SemOp.opParam { let pr: u32 = TpdeX64Enc.argReg(a & 5)
            return pr != 0xFF && TpdeX64Enc.emitMovReg(rd: rd, rn: pr, &code, &pos) }
        if op == SemOp.opMove || op == SemOp.opZext { return TpdeX64Enc.emitMovReg(rd: rd, rn: regs[a as usize], &code, &pos) }
        if SemTpdeEmit.isRetOp(op) { return TpdeX64Enc.emitMovReg(rd: 0, rn: op == SemOp.opTrap ? 0 : regs[a as usize], &code, &pos) && TpdeX64Enc.emitRet(&code, &pos) }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeEmit.emitX64Branch(op: op, a: a, b: b, regs, &code, &pos, &pList, &pCnt) }
        SemTpdeEmit.emitX64Alu(op: op, flags: SemInstBuf.unpackFlags(w0), rd: rd, rn: regs[a as usize], rm: regs[b as usize], &code, &pos)
    }

    /// Lowers a `SemIR v2` function to x86-64 machine code and wraps it as a valid ELF64 `ET_REL` object (`e_machine = 62`).
    pub static fun emitX64Elf64(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        let _ea: usize = edgeArgs.count
        if !SemTpdeEmit.nativeMetaValid(blocks, meta) { return 0 }
        let instCnt = meta[2] as usize
        let blkCnt = meta[3] as usize
        var regs = Span<u32>(stack: 256)
        SemTpdeEmit.assignRegs(instCount: instCnt, regBase: 8, regCount: 4, &regs)
        var code = Span<u8>(stack: 4096)
        var pos = Span<usize>(stack: 1)
        var blkOff = Span<usize>(stack: 64)
        var pList = Span<u32>(stack: 384)
        var pCnt = Span<usize>(stack: 1)
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeEmit.emitX64Inst(id: (start +% k) as u32, words, regs, &code, &pos, &pList, &pCnt) { return 0 }
            }
        }
        for i in 0..pCnt[0] {
            let tBlk = pList[i *% 3 +% 1] as usize
            if tBlk >= blkCnt || !TpdeX64Enc.patchRel32(patchOff: pList[i *% 3] as usize, targetOff: blkOff[tBlk], &code) { return 0 }
        }
        TpdeObj.writeElf64Bytes(arch: TpdeObj.archX64, code, byteCount: pos[0], &out)
    }

    private static fun emitRv64Branch(op: u8, a: u32, b: u32, _ regs: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && pCnt.count >= 1 } {
        var pi = Span<usize>(stack: 1)
        let ok: bool = op == SemOp.opBranch ? TpdeRiscv64Enc.emitJalPlaceholder(&code, &pos, &pi) : TpdeRiscv64Enc.emitBnePlaceholder(rs1: regs[a as usize], rs2: 0, &code, &pos, &pi)
        if !ok || !SemTpdeEmit.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: op == SemOp.opBranch ? a : SemInstBuf.unpackCondThen(b), kind: op == SemOp.opBranch ? 0 : 1) { return false }
        op != SemOp.opCondBr || (TpdeRiscv64Enc.emitJalPlaceholder(&code, &pos, &pi) && SemTpdeEmit.recordPatch(&pList, &pCnt, pIdx: pi[0], tgt: SemInstBuf.unpackCondElse(b), kind: 0))
    }
    private static fun emitRv64Inst(id: u32, _ words: Span<u64>, _ regs: Span<u32>, code: inout Span<u32>, pos: inout Span<usize>, pList: inout Span<u32>, pCnt: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && pos.count >= 1 && pCnt.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let rd: u32 = regs[id as usize]
        if SemTpdeEmit.isNoopOp(op) { return true }
        if op == SemOp.opConst { return TpdeRiscv64Enc.emitMovImm64(rd: rd, a as u64, &code, &pos) }
        if op == SemOp.opParam { return TpdeRiscv64Enc.emitMovReg(rd: rd, rs1: 10 +% (a & 7), &code, &pos) }
        if op == SemOp.opMove || op == SemOp.opZext { return TpdeRiscv64Enc.emitMovReg(rd: rd, rs1: regs[a as usize], &code, &pos) }
        if SemTpdeEmit.isRetOp(op) { return TpdeRiscv64Enc.emitMovReg(rd: 10, rs1: op == SemOp.opTrap ? 0 : regs[a as usize], &code, &pos) && TpdeRiscv64Enc.emitRet(&code, &pos) }
        if op == SemOp.opBranch || op == SemOp.opCondBr { return SemTpdeEmit.emitRv64Branch(op: op, a: a, b: b, regs, &code, &pos, &pList, &pCnt) }
        TpdeRiscv64Enc.emitAlu64(op: SemTpdeEmit.rv64AluOp(op), rd: rd, rs1: regs[a as usize], rs2: regs[b as usize], &code, &pos)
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

    /// Lowers a `SemIR v2` function to RV64GC machine code and wraps it as a valid ELF64 `ET_REL` object (`e_machine = 243`).
    pub static fun emitRiscv64Elf64(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        let _ea: usize = edgeArgs.count
        if !SemTpdeEmit.nativeMetaValid(blocks, meta) { return 0 }
        let instCnt = meta[2] as usize
        let blkCnt = meta[3] as usize
        var regs = Span<u32>(stack: 256)
        SemTpdeEmit.assignRegs(instCount: instCnt, regBase: 28, regCount: 4, &regs)
        var code = Span<u32>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        var blkOff = Span<usize>(stack: 64)
        var pList = Span<u32>(stack: 384)
        var pCnt = Span<usize>(stack: 1)
        for b in 0..blkCnt {
            blkOff[b] = pos[0]
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            for k in 0..(SemInstBuf.unpackArg1(blocks[b]) as usize) {
                if start +% k < instCnt && !SemTpdeEmit.emitRv64Inst(id: (start +% k) as u32, words, regs, &code, &pos, &pList, &pCnt) { return 0 }
            }
        }
        if !SemTpdeEmit.patchRv64(pList, count: pCnt[0], blkOff, blkCnt: blkCnt, &code) { return 0 }
        TpdeObj.writeElf64Object(arch: TpdeObj.archRiscv64, code, wordCount: pos[0], &out)
    }
}

test "SemTpdeEmit lowers SemIR v2 to ARM64 Mach-O, x86-64/RV64 ELF64 & Wasm" {
    var w = Span<u64>(stack: 16)
    var wc = Span<u32>(stack: 1)
    var blks = Span<u64>(stack: 4)
    var ea = Span<u32>(stack: 4)
    let _b0: bool = SemInstBuf.beginBlock(&blks, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let sum: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: p0, arg1: p1)
    let _r: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sum, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&blks, blockID: 0, wc)
    let meta: Span<u32> = [SemType.typeI64, 2, wc[0], 1, 0]
    var out = Span<u8>(stack: 2048)
    expect(SemTpdeEmit.emitArm64Macho(b"_add2", w, blks, ea, meta, &out) >= 240 && out[0] == 0xCF && out[3] == 0xFE)
    expect(SemTpdeEmit.emitX64Elf64(w, blks, ea, meta, &out) >= 256 && out[0] == 0x7F && out[18] == 62)
    expect(SemTpdeEmit.emitRiscv64Elf64(w, blks, ea, meta, &out) >= 256 && out[0] == 0x7F && out[18] == 243)
    expect(SemTpdeEmit.emitWasm32(b"add2", w, blks, ea, meta, &out) > 50 && out[0] == 0x00 && out[1] == 0x61 && out[3] == 0x6D)
}

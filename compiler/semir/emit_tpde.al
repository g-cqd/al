/// Thin `SemIR v2` -> Multi-Target TPDE Machine-Code & WebAssembly 1.0 Adapter (`compiler/semir/emit_tpde.al`, `t937`/`t948`).
/// Lowers ONE canonical `SemIR v2` (`SemInstBuf` + `blocks` + `edgeArgs`) CFG function with parallel-copy `opBlockParam`
/// lowering to ARM64 Mach-O (`0xFEED_FACF`), x86-64 ELF64 (`e_machine=62`), RISC-V 64 ELF64 (`e_machine=243`),
/// and standalone executable WebAssembly 1.0 `.wasm` (`proven mod`, `no_alloc`, `no_recursion`).
proven mod compiler.semir.emit_tpde

use compiler.semir.emit_tpde_native
use compiler.semir.inst
use compiler.semir.types
use compiler.tpde.wasm32_ext

/// Thin multi-target `SemIR v2` -> TPDE emitter (ARM64 Mach-O, x86-64 ELF64, RISC-V 64 ELF64 & WebAssembly 1.0).
pub struct SemTpdeEmit {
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
    private static fun wasmIcmpOp(_ pred: u16, isU: bool) -> u8
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 0x51 } case 2 { 0x52 } case 3 { isU ? 0x54 : 0x53 } case 4 { isU ? 0x58 : 0x57 } case 5 { isU ? 0x56 : 0x55 } default { isU ? 0x5A : 0x59 } } }
    private static fun wasmFcmpOp(_ pred: u16) -> u8
    spec { effects no_alloc, no_recursion } { switch pred & 7 { case 1 { 0x61 } case 2 { 0x62 } case 3 { 0x63 } case 4 { 0x65 } case 5 { 0x64 } default { 0x66 } } }
    private static fun wasmIntBinOp(_ op: u8) -> u8
    spec { effects no_alloc, no_recursion } { switch op { case 3, 4 { 0x7C } case 5, 27 { 0x7D } case 6, 28 { 0x7E } case 21 { 0x84 } case 22 { 0x88 } case 23 { 0x80 } case 29 { 0x83 } case 30 { 0x85 } case 31 { 0x86 } default { 0 } } }
    private static fun emitWasmEdgeCopies(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, targetBlk: u32, slice: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 && pos.count >= 2 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        let edgeCnt = meta[4] as usize
        let pCnt: u32 = meta[1]
        if off > edgeCnt || cnt > edgeCnt -% off || off +% cnt > edgeArgs.count || cnt == 0 || cnt > 32 { return }
        var bps = Span<u32>(stack: 32)
        for k in 0..cnt {
            bps[k] = SemTpdeNative.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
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
            TpdeWasm32Ext.put2(SemTpdeEmit.wasmIcmpOp(SemInstBuf.unpackFlags(w0), isU: SemTpdeNative.isUnsignedOp(words, id: a)), 0xAC, &out, &pos)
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

    /// Lowers a multi-block `SemIR v2` CFG function (with parallel-copy `opBlockParam` & loops) to a linkable ARM64 Mach-O `.o`.
    pub static fun emitArm64Macho(_ symName: Span<u8>, _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        SemTpdeNative.emitArm64Macho(symName, words, blocks, edgeArgs, meta, &out)
    }

    /// Lowers a multi-block `SemIR v2` CFG function (with parallel-copy `opBlockParam` & loops) to x86-64 ELF64 (`e_machine = 62`).
    pub static fun emitX64Elf64(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        SemTpdeNative.emitX64Elf64(words, blocks, edgeArgs, meta, &out)
    }

    /// Lowers a multi-block `SemIR v2` CFG function (with parallel-copy `opBlockParam` & loops) to RV64 ELF64 (`e_machine = 243`).
    pub static fun emitRiscv64Elf64(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ meta: Span<u32>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && meta.count >= 5 } {
        SemTpdeNative.emitRiscv64Elf64(words, blocks, edgeArgs, meta, &out)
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

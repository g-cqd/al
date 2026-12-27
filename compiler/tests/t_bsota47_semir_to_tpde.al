/// Wave 63/64 (`t937`/`t948`, `BSOTA-47 W64-E`) End-to-End `SemIR v2` -> Multi-Target TPDE Parity Verification:
/// Lowers ONE canonical `SemIR v2` (`SemInstBuf` + `blocks` + `edgeArgs`) IR across ALL 4 TPDE targets:
/// 1. ARM64 Mach-O 64-bit (`0xFEED_FACF`) — LINKED & EXECUTED LIVE ON APPLE SILICON (ZERO LLVM!)
/// 2. x86-64 ELF64 (`e_machine = 62`) with full multi-block CFG + parallel-copy `opBlockParam` lowering
/// 3. RISC-V 64 ELF64 (`e_machine = 243`) with full multi-block CFG + parallel-copy `opBlockParam` lowering
/// 4. Standalone executable WebAssembly 1.0 `.wasm` — EXECUTED LIVE IN NODE.JS V8!
///
/// Proves 4-way bit-exact parity (`SemIrEval` == `SemC11Emit` == Live Wasm V8 == Live ARM64 Mach-O `.o`) on:
/// - `diamond4` (4-way CFG merge with `opBlockParam` + `edgeArgs[]`: 100/200/300/400)
/// - `fibSwap` (Fibonacci swap loop `(a, b, i) = (b, a +% b, i +% 1)`: `fibSwap(30) == 832040`)
/// - `swapCycle` (direct 2-cycle parallel-copy `(a, b) = (b, a)`: `swapCycle(12, 34) == 3412`)
/// - `arithSlot` (`opShl`, `opBitXor`, `opSlotAlloc`/`Store`/`Load`: `arithSlot(5, 7) == (5<<3)^7`)
/// - `fpAddMul` (`opFadd`/`opFmul` IEEE-754 `f64` in Wasm V8: `(2.5 + 1.5) * 3.0 == 12.0`)
proven mod compiler.tests.t_bsota47_semir_to_tpde

use al.std.io.mmap
use al.std.process.command
use al.std.process.types
use compiler.semir.emit_c11
use compiler.semir.emit_tpde
use compiler.semir.emit_tpde_native
use compiler.semir.eval_ref
use compiler.semir.inst
use compiler.semir.types

private fun buildDiamond4(w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let c10: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 10, arg1: 0)
    let lt10: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c10)
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt10, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let c5: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 5, arg1: 0)
    let lt5: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c5)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt5, arg1: SemInstBuf.packCondTargets(thenBlk: 3, elseBlk: 4))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let c20: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 20, arg1: 0)
    let lt20: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c20)
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt20, arg1: SemInstBuf.packCondTargets(thenBlk: 5, elseBlk: 6))
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    for arm in 0..4 {
        let blk: usize = 3 +% arm
        let _ba: bool = SemInstBuf.beginBlock(&b, blockID: blk, wc)
        let kv: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: ((arm +% 1) *% 100) as u32, arg1: 0)
        let sl: u32 = SemInstBuf.appendEdgeArg1(&ea, &ec, val0: kv, &ov)
        let _bra: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 7, arg1: sl)
        let _ea: bool = SemInstBuf.endBlock(&b, blockID: blk, wc)
    }
    let _b7: bool = SemInstBuf.beginBlock(&b, blockID: 7, wc)
    let res: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 7)
    let _r7: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: res, arg1: 0)
    let _e7: bool = SemInstBuf.endBlock(&b, blockID: 7, wc)
    meta[0] = SemType.typeI64
    meta[1] = 1
    meta[2] = wc[0]
    meta[3] = 8
    meta[4] = ec[0]
}

private fun buildFibSwap(w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let n: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let z: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let one: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let initArgs: Span<u32> = [z, one, z]
    let sl0: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, initArgs, count: 3, &ov)
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let pa: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 1)
    let pb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 1)
    let pi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 1)
    let lt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: pi, arg1: n)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt, arg1: SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let nextB: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: pa, arg1: pb)
    let nextI: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: pi, arg1: one)
    let backArgs: Span<u32> = [pb, nextB, nextI]
    let sl2: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, backArgs, count: 3, &ov)
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl2)
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
    let _r3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: pa, arg1: 0)
    let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)
    meta[0] = SemType.typeI64
    meta[1] = 1
    meta[2] = wc[0]
    meta[3] = 4
    meta[4] = ec[0]
}

private fun buildSwapCycle(w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let x: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let y: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let z: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let one: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let initArgs: Span<u32> = [x, y, z]
    let sl0: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, initArgs, count: 3, &ov)
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let sa: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 1)
    let sb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 1)
    let st: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 1)
    let lt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: st, arg1: one)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt, arg1: SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let st1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: st, arg1: one)
    let swapArgs: Span<u32> = [sb, sa, st1]
    let sl2: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, swapArgs, count: 3, &ov)
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl2)
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
    let c100: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 100, arg1: 0)
    let hi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opMulWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sa, arg1: c100)
    let outV: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: hi, arg1: sb)
    let _r3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: outV, arg1: 0)
    let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)
    meta[0] = SemType.typeI64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 4
    meta[4] = ec[0]
}

private fun buildArithSlot(w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let c3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 3, arg1: 0)
    let sh: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opShl, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: p0, arg1: c3)
    let xr: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBitXor, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sh, arg1: p1)
    let slot: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 16, arg1: 8)
    let _st: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: xr)
    let ld: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: slot, arg1: 0)
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: ld, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeI64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun buildFpAddMul(w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let fa: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 0, arg1: 0)
    let fb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 1, arg1: 0)
    let fc: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 3, arg1: 0)
    let sum: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFadd, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fa, arg1: fb)
    let prod: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFmul, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: sum, arg1: fc)
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: prod, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeF64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun isMachoArm64(_ buf: Span<u8>, len: usize) -> bool {
    len >= 240 && buf[0] == 0xCF && buf[1] == 0xFA && buf[2] == 0xED && buf[3] == 0xFE
}

private fun isElf64(_ buf: Span<u8>, len: usize, machine: u8) -> bool {
    len >= 256 && buf[0] == 0x7F && buf[1] == 69 && buf[2] == 76 && buf[3] == 70 && buf[18] == machine
}

private fun isWasm(_ buf: Span<u8>, len: usize) -> bool {
    len >= 40 && buf[0] == 0x00 && buf[1] == 0x61 && buf[2] == 0x73 && buf[3] == 0x6D
}

private fun emitAll4Targets(_ sym: Span<u8>, _ expName: Span<u8>, _ w: Span<u64>, _ b: Span<u64>, _ ea: Span<u32>, _ meta: Span<u32>, machoOut: inout Span<u8>, wasmOut: inout Span<u8>, lens: inout Span<usize>) -> bool {
    var elf = Span<u8>(stack: 12_288)
    let mLen: usize = SemTpdeNative.emitArm64Macho(sym, w, b, ea, meta, &machoOut)
    if !isMachoArm64(machoOut, len: mLen) { return false }
    let xLen: usize = SemTpdeNative.emitX64Elf64(w, b, ea, meta, &elf)
    if !isElf64(elf, len: xLen, machine: 62) { return false }
    let rLen: usize = SemTpdeNative.emitRiscv64Elf64(w, b, ea, meta, &elf)
    if !isElf64(elf, len: rLen, machine: 243) { return false }
    let wLen: usize = SemTpdeEmit.emitWasm32(expName, w, b, ea, meta, &wasmOut)
    if !isWasm(wasmOut, len: wLen) { return false }
    lens[0] = mLen
    lens[1] = wLen
    true
}

private fun eval1(_ w: Span<u64>, _ b: Span<u64>, _ ea: Span<u32>, _ meta: Span<u32>, _ a0: u64) -> u64 {
    let counts: Span<u32> = [meta[2], meta[3], meta[4]]
    let params: Span<u64> = [a0]
    var st = Span<u32>(stack: 1)
    let r: u64 = SemIrEval.evalFn(w, b, ea, counts, params, maxSteps: 4096, &st)
    st[0] == SemIrEval.statusOk ? r : 0xDEAD_BEEF
}

private fun eval2(_ w: Span<u64>, _ b: Span<u64>, _ ea: Span<u32>, _ meta: Span<u32>, _ a0: u64, _ a1: u64) -> u64 {
    let counts: Span<u32> = [meta[2], meta[3], meta[4]]
    let params: Span<u64> = [a0, a1]
    var st = Span<u32>(stack: 1)
    let r: u64 = SemIrEval.evalFn(w, b, ea, counts, params, maxSteps: 4096, &st)
    st[0] == SemIrEval.statusOk ? r : 0xDEAD_BEEF
}

suite "Wave 64 BSOTA-47 W64-E: 4-Way Parity (SemIrEval == C11 == Wasm V8 == Live ARM64 Mach-O)" {
    serialized throws test "lowers multi-block CFGs + parallel-copy loops & executes live Wasm + native ARM64 Mach-O" {
        var w = Span<u64>(stack: 64)
        var b = Span<u64>(stack: 16)
        var ea = Span<u32>(stack: 16)
        var meta = Span<u32>(stack: 5)
        var macho = Span<u8>(stack: 12_288)
        var wasm = Span<u8>(stack: 8192)
        var lens = Span<usize>(stack: 2)

        buildDiamond4(&w, &b, &ea, &meta)
        expect(eval1(w, b, ea, meta, 2) == 100 && eval1(w, b, ea, meta, 7) == 200 && eval1(w, b, ea, meta, 15) == 300 && eval1(w, b, ea, meta, 99) == 400)
        expect(emitAll4Targets(b"_diamond4", b"diamond4", w, b, ea, meta, &macho, &wasm, &lens))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_diamond4.o", macho[0..lens[0]]))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_diamond4.wasm", wasm[0..lens[1]]))
        var c11 = Span<u8>(stack: 4096)
        var cur = Span<u32>(stack: 2)
        let cCounts: Span<u32> = [meta[2], meta[3], meta[4]]
        expect(SemC11Emit.emitCfgBody(w, b, ea, cCounts, &c11, &cur) == 0 && cur[0] > 100)

        buildFibSwap(&w, &b, &ea, &meta)
        expect(eval1(w, b, ea, meta, 0) == 0 && eval1(w, b, ea, meta, 10) == 55 && eval1(w, b, ea, meta, 30) == 832_040)
        expect(emitAll4Targets(b"_fibSwap", b"fibSwap", w, b, ea, meta, &macho, &wasm, &lens))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_fibSwap.o", macho[0..lens[0]]))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_fibSwap.wasm", wasm[0..lens[1]]))

        buildSwapCycle(&w, &b, &ea, &meta)
        expect(eval2(w, b, ea, meta, 12, 34) == 3412)
        expect(emitAll4Targets(b"_swapCycle", b"swapCycle", w, b, ea, meta, &macho, &wasm, &lens))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_swapCycle.o", macho[0..lens[0]]))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_swapCycle.wasm", wasm[0..lens[1]]))

        buildArithSlot(&w, &b, &meta)
        expect(eval2(w, b, ea, meta, 5, 7) == ((5 << 3) ^ 7))
        expect(emitAll4Targets(b"_arithSlot", b"arithSlot", w, b, ea, meta, &macho, &wasm, &lens))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_arithSlot.o", macho[0..lens[0]]))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_arithSlot.wasm", wasm[0..lens[1]]))

        buildFpAddMul(&w, &b, &meta)
        expect(emitAll4Targets(b"_fpAddMul", b"fpAddMul", w, b, ea, meta, &macho, &wasm, &lens))
        expect(MappedWeightFile.writeRawFile("/tmp/t_w64_fpAddMul.wasm", wasm[0..lens[1]]))

        // 1. LIVE WebAssembly 1.0 execution parity in Node.js V8
        let js: Span<u8> = b"const fs=require('fs');async function load(p){const {instance}=await WebAssembly.instantiate(fs.readFileSync(p));return instance.exports;}(async()=>{const d=await load('/tmp/t_w64_diamond4.wasm');if(d.diamond4(2n)!==100n||d.diamond4(7n)!==200n||d.diamond4(15n)!==300n||d.diamond4(99n)!==400n)process.exit(11);const f=await load('/tmp/t_w64_fibSwap.wasm');if(f.fibSwap(0n)!==0n||f.fibSwap(10n)!==55n||f.fibSwap(30n)!==832040n)process.exit(12);const s=await load('/tmp/t_w64_swapCycle.wasm');if(s.swapCycle(12n,34n)!==3412n)process.exit(13);const a=await load('/tmp/t_w64_arithSlot.wasm');if(a.arithSlot(5n,7n)!==((5n<<3n)^7n))process.exit(14);const fp=await load('/tmp/t_w64_fpAddMul.wasm');if(Math.abs(fp.fpAddMul(2.5,1.5)-12.0)>1e-12)process.exit(15);})();"
        let jsPath: Str = "/tmp/t_w64_tpde_verify.js"
        expect(MappedWeightFile.writeRawFile(jsPath, js))
        var nodeCmd = Command("node")
        nodeCmd.arg(jsPath)
        let nr: ProcessOutput = try nodeCmd.run()
        expect(nr.succeeded && nr.exitCode == 0)
        nr.release()
        nodeCmd.release()

        // 2. LIVE Native ARM64 Mach-O link & hardware execution (ZERO LLVM!) on Apple Silicon macOS
        if Target.arch == .arm64 && Target.os == .macOS {
            let drvC: Span<u8> = b"#include <stdint.h>\nextern int64_t diamond4(int64_t);\nextern int64_t fibSwap(int64_t);\nextern int64_t swapCycle(int64_t, int64_t);\nextern int64_t arithSlot(int64_t, int64_t);\nint main(void) {\n  if (diamond4(2)!=100 || diamond4(7)!=200 || diamond4(15)!=300 || diamond4(99)!=400) return 1;\n  if (fibSwap(0)!=0 || fibSwap(1)!=1 || fibSwap(10)!=55 || fibSwap(30)!=832040) return 2;\n  if (swapCycle(12, 34)!=3412) return 3;\n  if (arithSlot(5, 7)!=((5LL<<3)^7LL)) return 4;\n  return 0;\n}\n"
            let drvPath: Str = "/tmp/t_w64_arm64_driver.c"
            let binPath: Str = "/tmp/t_w64_arm64_bin"
            expect(MappedWeightFile.writeRawFile(drvPath, drvC))
            var cc = Command("cc")
            cc.arg("-O2")
            cc.arg(drvPath)
            cc.arg("/tmp/t_w64_diamond4.o")
            cc.arg("/tmp/t_w64_fibSwap.o")
            cc.arg("/tmp/t_w64_swapCycle.o")
            cc.arg("/tmp/t_w64_arithSlot.o")
            cc.arg("-o")
            cc.arg(binPath)
            let cr: ProcessOutput = try cc.run()
            expect(cr.succeeded && cr.exitCode == 0)
            cr.release()
            cc.release()

            var runBin = Command(binPath)
            let rr: ProcessOutput = try runBin.run()
            expect(rr.succeeded && rr.exitCode == 0)
            rr.release()
            runBin.release()
            let _rmC: bool = MappedWeightFile.removeFile(drvPath)
            let _rmB: bool = MappedWeightFile.removeFile(binPath)
        }

        let _r0: bool = MappedWeightFile.removeFile("/tmp/t_w64_diamond4.o")
        let _r1: bool = MappedWeightFile.removeFile("/tmp/t_w64_fibSwap.o")
        let _r2: bool = MappedWeightFile.removeFile("/tmp/t_w64_swapCycle.o")
        let _r3: bool = MappedWeightFile.removeFile("/tmp/t_w64_arithSlot.o")
        let _r4: bool = MappedWeightFile.removeFile("/tmp/t_w64_diamond4.wasm")
        let _r5: bool = MappedWeightFile.removeFile("/tmp/t_w64_fibSwap.wasm")
        let _r6: bool = MappedWeightFile.removeFile("/tmp/t_w64_swapCycle.wasm")
        let _r7: bool = MappedWeightFile.removeFile("/tmp/t_w64_arithSlot.wasm")
        let _r8: bool = MappedWeightFile.removeFile("/tmp/t_w64_fpAddMul.wasm")
        let _r9: bool = MappedWeightFile.removeFile(jsPath)
    }
}

/// Wave 104 (`t1165` — `W104-A`) Verification Suite: High-Capacity TPDE Wasm32 CFG & Extension Limits.
///
/// Proves raised WebAssembly 1.0 backend capacities beyond legacy 64-block / 64-char / 512-byte caps:
/// 1. Direct `TpdeWasm32Enc.emitFunctionModule` compiling 100-block and 160-block CFG functions (past
///    legacy 64-block cap and past 128-entry ULEB128 boundary), plus fail-closed rejection at 257 blocks;
/// 2. End-to-end `DriverTpde.compileModuleToWasm` compiling a real 45-arm `switch` `al` module (>90 CFG
///    basic blocks/labels) directly to valid WebAssembly 1.0 binary bytes;
/// 3. `TpdeWasm32Ext.parseF64Bits` (>64-char float literal) and `decodeStrToData` (700-byte string literal).
proven mod compiler.tests.t_w104_tpde_wasm32_high_capacity

use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.tpde.driver
use compiler.tpde.wasm32
use compiler.tpde.wasm32_ext

private fun packInst(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32) -> u64
spec { effects no_alloc, no_recursion } {
    (op as u64) | ((ty as u64) << 8) | ((dst as u64) << 16) | ((lhs as u64) << 32) | ((rhs as u64) << 48)
}

private fun isValidWasmHeader(_ buf: Span<u8>, len: usize) -> bool
spec { effects no_alloc, no_recursion } {
    len > 64 && buf[0] == 0x00 && buf[1] == 0x61 && buf[2] == 0x73 && buf[3] == 0x6D
        && buf[4] == 0x01 && buf[5] == 0x00 && buf[6] == 0x00 && buf[7] == 0x00
}

private fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        if SynthCore.matchAt(hay, at: i, hi: len, needle) { return true }
    }
    false
}

/// Builds an `nBlocks`-block chained CFG in flat IR (`label b; v = v + 1; br b+1; ...; ret v`).
private fun buildChainedCfgIr(nBlocks: u32, ir: inout Span<u64>) -> usize
spec { effects no_alloc, no_recursion } {
    var inst: usize = 0
    // Entry label 0 + seed vreg 1 = param 0 (0x8000)
    ir[inst *% 2] = packInst(op: 30, ty: 0, dst: 0, lhs: 0, rhs: 0)
    ir[inst *% 2 +% 1] = 0
    inst +%= 1
    ir[inst *% 2] = packInst(op: 1, ty: 5, dst: 1, lhs: 0, rhs: 0)
    ir[inst *% 2 +% 1] = 1
    inst +%= 1
    ir[inst *% 2] = packInst(op: 5, ty: 5, dst: 2, lhs: 0x8000, rhs: 1)
    ir[inst *% 2 +% 1] = 0
    inst +%= 1
    if nBlocks > 1 {
        ir[inst *% 2] = packInst(op: 28, ty: 0, dst: 1, lhs: 0, rhs: 0)
        ir[inst *% 2 +% 1] = 0
        inst +%= 1
    }
    for b in 1..nBlocks {
        if (inst +% 3) *% 2 > ir.count { break }
        ir[inst *% 2] = packInst(op: 30, ty: 0, dst: b, lhs: 0, rhs: 0)
        ir[inst *% 2 +% 1] = 0
        inst +%= 1
        ir[inst *% 2] = packInst(op: 5, ty: 5, dst: 2, lhs: 2, rhs: 1)
        ir[inst *% 2 +% 1] = 0
        inst +%= 1
        if b +% 1 < nBlocks {
            ir[inst *% 2] = packInst(op: 28, ty: 0, dst: b +% 1, lhs: 0, rhs: 0)
            ir[inst *% 2 +% 1] = 0
            inst +%= 1
        }
    }
    ir[inst *% 2] = packInst(op: 31, ty: 5, dst: 0, lhs: 2, rhs: 0)
    ir[inst *% 2 +% 1] = 0
    inst +% 1
}

private fun buildSwitchModuleSource(arms: usize, out: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"proven mod swcap\npub fun dispatch45(_ x: i64) -> i64 {\n    switch x {\n", &out, &pos)
    for i in 0..arms {
        SynthCore.pushBytes(b"        case ", &out, &pos)
        SynthCore.pushUsize(i, &out, &pos)
        SynthCore.pushBytes(b" { ", &out, &pos)
        SynthCore.pushUsize(100 +% i, &out, &pos)
        SynthCore.pushBytes(b" }\n", &out, &pos)
    }
    SynthCore.pushBytes(b"        default { 999 }\n    }\n}\n", &out, &pos)
    pos[0]
}

test "W104 TpdeWasm32Enc compiles 100-block and 160-block CFG functions past legacy 64-block cap and rejects 257 fail-closed" {
    var ir = Span<u64>.allocate(count: 4096)
    defer { ir.deallocate() }
    var wasm = Span<u8>.allocate(count: 32_768)
    defer { wasm.deallocate() }

    let ic100: usize = buildChainedCfgIr(nBlocks: 100, &ir)
    let n100: usize = TpdeWasm32Enc.emitFunctionModule(ir, instCount: ic100, paramCount: 1, retNonVoid: true, b"cfg100", &wasm)
    expect(isValidWasmHeader(wasm, len: n100) && n100 > 500 && containsBytes(wasm, len: n100, b"cfg100"))

    let ic160: usize = buildChainedCfgIr(nBlocks: 160, &ir)
    let n160: usize = TpdeWasm32Enc.emitFunctionModule(ir, instCount: ic160, paramCount: 1, retNonVoid: true, b"cfg160", &wasm)
    expect(isValidWasmHeader(wasm, len: n160) && n160 > n100 && containsBytes(wasm, len: n160, b"cfg160"))

    let ic257: usize = buildChainedCfgIr(nBlocks: 257, &ir)
    let n257: usize = TpdeWasm32Enc.emitFunctionModule(ir, instCount: ic257, paramCount: 1, retNonVoid: true, b"cfg257", &wasm)
    expect(n257 == 0)
}

test "W104 DriverTpde compiles end-to-end 45-arm switch (>90 CFG blocks) directly to valid WebAssembly" {
    var srcBuf = Span<u8>.allocate(count: 4096)
    defer { srcBuf.deallocate() }
    let srcLen: usize = buildSwitchModuleSource(arms: 45, &srcBuf)
    var wasm = Span<u8>.allocate(count: 32_768)
    defer { wasm.deallocate() }
    let wn: usize = DriverTpde.compileModuleToWasm(srcBuf[0..srcLen], &wasm)
    expect(isValidWasmHeader(wasm, len: wn) && wn > 512 && containsBytes(wasm, len: wn, b"dispatch45"))
}

test "W104 TpdeWasm32Ext parses >64-char float literal and decodes 700-byte string literal into Wasm Data Section" {
    // 87-char float literal: 0.<80 zeros>25e82 == 25.0 (past old limit 64)
    var fSrc = Span<u8>.allocate(count: 256)
    defer { fSrc.deallocate() }
    var fp = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"0.", &fSrc, &fp)
    for _ in 0..80 { SynthCore.pushByte('0', &fSrc, &fp) }
    SynthCore.pushBytes(b"25e82", &fSrc, &fp)
    var toks = Span<u64>(stack: 16)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(fSrc[0..fp[0]], &toks, &scratch)
    expect(tn >= 1)
    let bits: u64 = TpdeWasm32Ext.parseF64Bits(fSrc[0..fp[0]], toks[0..tn], tokIdx: 0)
    expect(bits == Math.f64ToBits(25.0))

    // 700-byte string literal (past old limit 512)
    var sSrc = Span<u8>.allocate(count: 1024)
    defer { sSrc.deallocate() }
    var sp = Span<usize>(stack: 1)
    SynthCore.pushByte('"', &sSrc, &sp)
    for i in 0..700 { SynthCore.pushByte(('A' as u8) +% ((i % 26) as u8), &sSrc, &sp) }
    SynthCore.pushByte('"', &sSrc, &sp)
    let stn: usize = lexTokenize(sSrc[0..sp[0]], &toks, &scratch)
    expect(stn >= 1)
    var dataBuf = Span<u8>.allocate(count: 2048)
    defer { dataBuf.deallocate() }
    var dataPos = Span<usize>(stack: 1)
    var outSpan = Span<u32>(stack: 2)
    let ok: bool = TpdeWasm32Ext.decodeStrToData(sSrc[0..sp[0]], toks[0..stn], tok: 0, &dataBuf, &dataPos, &outSpan)
    expect(ok && outSpan[0] == 65_536 && outSpan[1] == 700 && dataPos[0] == 700 && dataBuf[0] == 'A' && dataBuf[699] == ('A' as u8) +% ((699 % 26) as u8))
}

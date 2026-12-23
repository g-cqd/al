/// Pure-`al` WebAssembly MVP + SIMD128 binary emitter (`std/compiler/wasm_emit.al`).
///
/// Emits canonical `.wasm` binary modules directly into caller-owned `Span<u8>` buffers with
/// exact signed vs unsigned comparison and shift opcodes (`i64.lt_s`/`lt_u`, `i64.shr_s`/`shr_u`,
/// `i32.shr_s`/`shr_u`, SIMD128 `0xFD` prefix) and fail-closed unknown-opcode rejection (closing `HIGH-07`).
///
/// ```al
/// var buf = Span<u8>(stack: 8)
/// var pos: Span<usize> = [0]
/// WasmEmitter.emitSimd128(subOp: WasmOp.simdI32x4Add(), &buf, &pos) && buf[0] == 0xFD
/// ```
proven mod al.std.compiler.wasm_emit

/// Canonical WebAssembly value types & MVP/SIMD128 opcode constants.
pub struct WasmOp: Sendable {
    /// WebAssembly `i32` value type tag (`0x7F`).
    pub static fun valI32() -> u8 { 0x7F }
    /// WebAssembly `i64` value type tag (`0x7E`).
    pub static fun valI64() -> u8 { 0x7E }
    /// WebAssembly `f32` value type tag (`0x7D`).
    pub static fun valF32() -> u8 { 0x7D }
    /// WebAssembly `f64` value type tag (`0x7C`).
    pub static fun valF64() -> u8 { 0x7C }
    /// WebAssembly 128-bit SIMD `v128` value type tag (`0x7B`).
    pub static fun valV128() -> u8 { 0x7B }

    /// Block / function terminator opcode `end` (`0x0B`).
    pub static fun endOp() -> u8 { 0x0B }
    /// Local variable read opcode `local.get` (`0x20`).
    pub static fun localGet() -> u8 { 0x20 }
    /// 32-bit integer constant opcode `i32.const` (`0x41`).
    pub static fun i32Const() -> u8 { 0x41 }
    /// 64-bit integer constant opcode `i64.const` (`0x42`).
    pub static fun i64Const() -> u8 { 0x42 }
    /// 32-bit integer addition opcode `i32.add` (`0x6A`).
    pub static fun i32Add() -> u8 { 0x6A }
    /// 32-bit integer subtraction opcode `i32.sub` (`0x6B`).
    pub static fun i32Sub() -> u8 { 0x6B }
    /// 32-bit integer multiplication opcode `i32.mul` (`0x6C`).
    pub static fun i32Mul() -> u8 { 0x6C }
    /// 32-bit arithmetic right-shift opcode `i32.shr_s` (`0x75`).
    pub static fun i32ShrS() -> u8 { 0x75 }
    /// 32-bit logical right-shift opcode `i32.shr_u` (`0x76`).
    pub static fun i32ShrU() -> u8 { 0x76 }
    /// 64-bit equality comparison opcode `i64.eq` (`0x51`).
    pub static fun i64Eq() -> u8 { 0x51 }
    /// 64-bit signed less-than opcode `i64.lt_s` (`0x53`).
    pub static fun i64LtS() -> u8 { 0x53 }
    /// 64-bit unsigned less-than opcode `i64.lt_u` (`0x54`).
    pub static fun i64LtU() -> u8 { 0x54 }
    /// 64-bit signed greater-than opcode `i64.gt_s` (`0x55`).
    pub static fun i64GtS() -> u8 { 0x55 }
    /// 64-bit unsigned greater-than opcode `i64.gt_u` (`0x56`).
    pub static fun i64GtU() -> u8 { 0x56 }
    /// 64-bit integer addition opcode `i64.add` (`0x7C`).
    pub static fun i64Add() -> u8 { 0x7C }
    /// 64-bit integer subtraction opcode `i64.sub` (`0x7D`).
    pub static fun i64Sub() -> u8 { 0x7D }
    /// 64-bit integer multiplication opcode `i64.mul` (`0x7E`).
    pub static fun i64Mul() -> u8 { 0x7E }
    /// 64-bit signed division opcode `i64.div_s` (`0x7F`).
    pub static fun i64DivS() -> u8 { 0x7F }
    /// 64-bit unsigned division opcode `i64.div_u` (`0x80`).
    pub static fun i64DivU() -> u8 { 0x80 }
    /// 64-bit shift-left opcode `i64.shl` (`0x86`).
    pub static fun i64Shl() -> u8 { 0x86 }
    /// 64-bit arithmetic right-shift opcode `i64.shr_s` (`0x87`).
    pub static fun i64ShrS() -> u8 { 0x87 }
    /// 64-bit logical right-shift opcode `i64.shr_u` (`0x88`).
    pub static fun i64ShrU() -> u8 { 0x88 }
    /// SIMD128 instruction prefix byte (`0xFD`).
    pub static fun simdPrefix() -> u8 { 0xFD }
    /// SIMD128 `i32x4.add` sub-opcode (`0xAE`).
    pub static fun simdI32x4Add() -> u32 { 0xAE }
    /// SIMD128 `v128.xor` sub-opcode (`0x51`).
    pub static fun simdV128Xor() -> u32 { 0x51 }
}

/// Pure-`al` zero-allocation WebAssembly binary encoder.
pub struct WasmEmitter: Sendable {
    /// Appends one byte `b` to `out[pos[0]]`.
    pub static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if p >= out.count {
            return false
        }
        out[p] = b
        pos[0] = p +% 1
        true
    }

    /// Appends unsigned LEB128 encoding of `val` into `out[pos[0]..]`.
    pub static fun emitUleb128(_ val: u64, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        var v: u64 = val
        for _step in 0..10 {
            let low = (v & 0x7F) as u8
            v = v >> 7
            let b: u8 = v != 0 ? (low | 0x80) : low
            if !WasmEmitter.pushByte(b, &out, &pos) {
                return false
            }
            if v == 0 {
                return true
            }
        }
        false
    }

    /// Appends signed LEB128 encoding of `val` into `out[pos[0]..]`.
    pub static fun emitSleb128(_ val: i64, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        var v: i64 = val
        for _step in 0..10 {
            let low = (v & 0x7F) as u8
            let signBit: u8 = low & 0x40
            v = v >> 7
            let done: bool = (v == 0 && signBit == 0) || (v == -1 && signBit != 0)
            let b: u8 = done ? low : (low | 0x80)
            if !WasmEmitter.pushByte(b, &out, &pos) {
                return false
            }
            if done {
                return true
            }
        }
        false
    }

    /// Emits the 8-byte WebAssembly binary magic + version 1 header (`\0asm\x01\0\0\0`).
    pub static fun emitHeader(out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let magic: Span<u8> = [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]
        WasmEmitter.pushBytes(magic, len: 8, &out, &pos)
    }

    private static fun signedAwareByte(opKind: u32, isSigned: bool, is64Bit: bool) -> u8 {
        if opKind == 3 {
            return is64Bit
            ? (isSigned ? WasmOp.i64ShrS() : WasmOp.i64ShrU())
            : (isSigned ? WasmOp.i32ShrS() : WasmOp.i32ShrU())
        }
        if !is64Bit {
            return 0
        }
        switch opKind {
            case 1 { isSigned ? WasmOp.i64LtS() : WasmOp.i64LtU() }
            case 2 { isSigned ? WasmOp.i64GtS() : WasmOp.i64GtU() }
            case 4 { isSigned ? WasmOp.i64DivS() : WasmOp.i64DivU() }
            default { 0 }
        }
    }

    /// Emits a typed comparison/shift instruction with explicit `isSigned` & `is64Bit` selection (closes `HIGH-07`).
    /// `opKind`: `1` = `<`, `2` = `>`, `3` = `>>`, `4` = `/`. Returns `false` for invalid `opKind` (never emits silent `0`!).
    pub static fun emitSignedAwareOp(
        opKind: u32,
        isSigned: bool,
        is64Bit: bool,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        let op: u8 = WasmEmitter.signedAwareByte(opKind: opKind, isSigned: isSigned, is64Bit: is64Bit)
        op != 0 && WasmEmitter.pushByte(op, &out, &pos)
    }

    /// Emits a WebAssembly SIMD128 instruction (`0xFD` prefix + uleb128 sub-opcode).
    pub static fun emitSimd128(subOp: u32, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        WasmEmitter.pushByte(WasmOp.simdPrefix(), &out, &pos)
            && WasmEmitter.emitUleb128(subOp as u64, &out, &pos)
    }

    private static fun pushBytes(_ src: Span<u8>, len: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if len > src.count || p +% len > out.count {
            return false
        }
        for i in 0..len {
            out[p +% i] = src[i]
        }
        pos[0] = p +% len
        true
    }

    private static fun emitTypeAndFuncSec(out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        // Type section (id=1: `(i64, i64) -> i64`) + Function section (id=3: 1 func of type 0)
        let hdr: Span<u8> = [1, 7, 1, 0x60, 2, 0x7E, 0x7E, 1, 0x7E, 3, 2, 1, 0]
        WasmEmitter.emitHeader(&out, &pos) && WasmEmitter.pushBytes(hdr, len: hdr.count, &out, &pos)
    }

    private static fun emitExportSec(_ exportName: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let expSecLen = (4 +% exportName.count) as u64
        if !WasmEmitter.pushByte(7, &out, &pos) || !WasmEmitter.emitUleb128(expSecLen, &out, &pos) {
            return false
        }
        if !WasmEmitter.pushByte(1, &out, &pos) || !WasmEmitter.emitUleb128(exportName.count as u64, &out, &pos) {
            return false
        }
        WasmEmitter.pushBytes(exportName, len: exportName.count, &out, &pos)
            && WasmEmitter.pushByte(0x00, &out, &pos)
            && WasmEmitter.pushByte(0x00, &out, &pos)
    }

    private static fun emitCodeSec(_ body: Span<u8>, bodyLen: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let fnSize = (bodyLen +% 2) as u64
        let codeSecLen: u64 = fnSize +% 2
        if !WasmEmitter.pushByte(10, &out, &pos) || !WasmEmitter.emitUleb128(codeSecLen, &out, &pos) {
            return false
        }
        if !WasmEmitter.pushByte(1, &out, &pos) || !WasmEmitter.emitUleb128(fnSize, &out, &pos) {
            return false
        }
        WasmEmitter.pushByte(0, &out, &pos)
            && WasmEmitter.pushBytes(body, len: bodyLen, &out, &pos)
            && WasmEmitter.pushByte(WasmOp.endOp(), &out, &pos)
    }

    /// Emits a complete minimal valid 1-function WebAssembly module exporting `exportName` with
    /// signature `(i64, i64) -> i64` and pre-encoded body bytes `body[0..bodyLen)`.
    pub static fun emitSingleI64BinModule(
        _ exportName: Span<u8>,
        _ body: Span<u8>,
        bodyLen: usize,
        out: inout Span<u8>,
        outLen: inout Span<usize>
    ) -> bool {
        if bodyLen > body.count || outLen.count < 1 {
            return false
        }
        var pos: Span<usize> = [0]
        if !WasmEmitter.emitTypeAndFuncSec(&out, &pos)
            || !WasmEmitter.emitExportSec(exportName, &out, &pos)
            || !WasmEmitter.emitCodeSec(body, bodyLen: bodyLen, &out, &pos)
        {
            return false
        }
        outLen[0] = pos[0]
        true
    }
}

suite "std.compiler.wasm_emit — Pure-al WebAssembly MVP + SIMD128 Binary Emitter (HIGH-07)" {
    test "emits valid .wasm binary module with signed i64.shr_s vs unsigned i64.shr_u and SIMD128" {
        var body = Span<u8>(stack: 32)
        var bPos: Span<usize> = [0]
        let okB: bool = WasmEmitter.pushByte(WasmOp.localGet(), &body, &bPos)
            && WasmEmitter.emitUleb128(0, &body, &bPos)
            && WasmEmitter.pushByte(WasmOp.localGet(), &body, &bPos)
            && WasmEmitter.emitUleb128(1, &body, &bPos)
            && WasmEmitter.emitSignedAwareOp(opKind: 3, isSigned: true, is64Bit: true, &body, &bPos)
        var wasm = Span<u8>(stack: 128)
        var wLen: Span<usize> = [0]
        let okM: bool = okB && WasmEmitter.emitSingleI64BinModule("sar".utf8, body, bodyLen: bPos[0], &wasm, &wLen)
        var simdBuf = Span<u8>(stack: 8)
        var sPos: Span<usize> = [0]
        let okS: bool = WasmEmitter.emitSimd128(subOp: WasmOp.simdI32x4Add(), &simdBuf, &sPos)
        let badReject: bool = !WasmEmitter.emitSignedAwareOp(opKind: 99, isSigned: true, is64Bit: true, &simdBuf, &sPos)
        // Verify `\0asm\x01\0\0\0` magic, `i64.shr_s` (0x87) emitted, SIMD128 prefix `0xFD`, and bad op rejected.
        expect(okM)
        expect(okS)
        expect(badReject)
        expect(wLen[0] > 30)
        expect(wasm[0] == 0x00)
        expect(wasm[1] == 0x61)
        expect(wasm[2] == 0x73)
        expect(wasm[3] == 0x6D)
        expect(body[4] == WasmOp.i64ShrS())
        expect(simdBuf[0] == 0xFD)
    }
}

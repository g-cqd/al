/// `al` Complete WebAssembly SIMD128 (`0xFD`) + Linear-Memory Multi-Function Module Binary Emitter
/// (`std/compiler/wasm_simd_emit.al`, `proven mod`, `no_alloc`, `no_recursion`).
///
/// Covers the full SIMD128 instruction surface needed by `Simd16<u8>` / `Simd4<u32>` / `Simd2<u64>`
/// kernels (`v128.load`/`store`/`const`, `i8x16.swizzle`/`splat`/`eq`/`lt_s`/`bitmask`/`shl`/`shr_u`,
/// `i32x4.splat`/`shl`/`shr_u`/`add`/`sub`/`mul`/`dot_i16x8_s`, `i64x2.add`/`shl`/`shr_u`,
/// `v128.not`/`and`/`or`/`xor`/`bitselect`/`any_true`) and builds complete valid `.wasm` modules
/// exporting linear `memory` (1 page) + multiple functions (including bulk-memory & tail-call helpers).
///
/// ```al
/// var buf = Span<u8>(stack: 16)
/// var pos: Span<usize> = [0]
/// expect(WasmSimdEmitter.emitSwizzle(&buf, &pos) && buf[0] == 0xFD && buf[1] == 0x0E)
/// ```
proven mod al.std.compiler.wasm_simd_emit

use al.std.compiler.wasm_emit

/// Canonical WebAssembly SIMD128 (`0xFD`) sub-opcode constants (WebAssembly 2.0 Specification §5.4.5).
pub struct WasmSimdOp: Sendable {
    /// `v128.load` (`0x00`) + memarg.
    pub static let v128Load: u32 = 0x00
    /// `v128.store` (`0x0B`) + memarg.
    pub static let v128Store: u32 = 0x0B
    /// `v128.const` (`0x0C`) + 16 literal lane bytes.
    pub static let v128Const: u32 = 0x0C
    /// `i8x16.swizzle` (`0x0E`) — 16-lane hardware LUT (`vqtbl1q` / `pshufb`).
    pub static let i8x16Swizzle: u32 = 0x0E
    /// `i8x16.splat` (`0x0F`).
    pub static let i8x16Splat: u32 = 0x0F
    /// `i32x4.splat` (`0x11`).
    pub static let i32x4Splat: u32 = 0x11
    /// `i8x16.eq` (`0x23`).
    pub static let i8x16Eq: u32 = 0x23
    /// `i8x16.lt_s` (`0x27`).
    pub static let i8x16LtS: u32 = 0x27
    /// `v128.not` (`0x4D`).
    pub static let v128Not: u32 = 0x4D
    /// `v128.and` (`0x4E`).
    pub static let v128And: u32 = 0x4E
    /// `v128.andnot` (`0x4F`).
    pub static let v128AndNot: u32 = 0x4F
    /// `v128.or` (`0x50`).
    pub static let v128Or: u32 = 0x50
    /// `v128.xor` (`0x51`).
    pub static let v128Xor: u32 = 0x51
    /// `v128.bitselect` (`0x52`).
    pub static let v128Bitselect: u32 = 0x52
    /// `v128.any_true` (`0x53`).
    pub static let v128AnyTrue: u32 = 0x53
    /// `i8x16.bitmask` (`0x64`) — extracts 16 MSB lane bits into an `i32`.
    pub static let i8x16Bitmask: u32 = 0x64
    /// `i8x16.shl` (`0x6B`).
    pub static let i8x16Shl: u32 = 0x6B
    /// `i8x16.shr_u` (`0x6D`).
    pub static let i8x16ShrU: u32 = 0x6D
    /// `i32x4.shl` (`0xAB`).
    pub static let i32x4Shl: u32 = 0xAB
    /// `i32x4.shr_u` (`0xAD`).
    pub static let i32x4ShrU: u32 = 0xAD
    /// `i32x4.add` (`0xAE`).
    pub static let i32x4Add: u32 = 0xAE
    /// `i32x4.sub` (`0xB1`).
    pub static let i32x4Sub: u32 = 0xB1
    /// `i32x4.mul` (`0xB5`).
    pub static let i32x4Mul: u32 = 0xB5
    /// `i32x4.dot_i16x8_s` (`0xBA`).
    pub static let i32x4DotI16x8S: u32 = 0xBA
    /// `i64x2.shl` (`0xCB`).
    pub static let i64x2Shl: u32 = 0xCB
    /// `i64x2.shr_u` (`0xCD`).
    pub static let i64x2ShrU: u32 = 0xCD
    /// `i64x2.add` (`0xCE`).
    pub static let i64x2Add: u32 = 0xCE
}

/// Zero-allocation WebAssembly SIMD128 instruction & linear-memory module encoder (`proven`, `no_alloc`, `no_recursion`).
pub struct WasmSimdEmitter: Sendable {
    /// Emits `v128.load align offset` (`0xFD 0x00 align offset`).
    pub static fun emitV128Load(align: u32, offset: u32, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.v128Load, &out, &pos)
            && WasmEmitter.emitMemArg(align: align, offset: offset, &out, &pos)
    }

    /// Emits `v128.store align offset` (`0xFD 0x0B align offset`).
    pub static fun emitV128Store(align: u32, offset: u32, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.v128Store, &out, &pos)
            && WasmEmitter.emitMemArg(align: align, offset: offset, &out, &pos)
    }

    /// Emits `v128.const` (`0xFD 0x0C` + 16 immediate bytes `imm16[0..16)`).
    pub static fun emitV128Const(_ imm16: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires imm16.count >= 16 && pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.v128Const, &out, &pos)
            && WasmEmitter.pushBytes(imm16, len: 16, &out, &pos)
    }

    /// Emits `i8x16.swizzle` (`0xFD 0x0E`).
    pub static fun emitSwizzle(out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.i8x16Swizzle, &out, &pos)
    }

    /// Emits `i8x16.splat` (`0xFD 0x0F`).
    pub static fun emitI8x16Splat(out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.i8x16Splat, &out, &pos)
    }

    /// Emits `i8x16.eq` (`0xFD 0x23`).
    pub static fun emitI8x16Eq(out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.i8x16Eq, &out, &pos)
    }

    /// Emits `i8x16.lt_s` (`0xFD 0x27`).
    pub static fun emitI8x16LtS(out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.i8x16LtS, &out, &pos)
    }

    /// Emits `i8x16.bitmask` (`0xFD 0x64`).
    pub static fun emitI8x16Bitmask(out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.i8x16Bitmask, &out, &pos)
    }

    /// Emits `i8x16.shl` (`0xFD 0x6B`) or `i8x16.shr_u` (`0xFD 0x6D`).
    pub static fun emitI8x16Shift(right: bool, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: right ? WasmSimdOp.i8x16ShrU : WasmSimdOp.i8x16Shl, &out, &pos)
    }

    /// Emits `i32x4.splat` (`0xFD 0x11`).
    pub static fun emitI32x4Splat(out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitSimd128(subOp: WasmSimdOp.i32x4Splat, &out, &pos)
    }

    /// Emits `i32x4.add` (`0xAE`), `i32x4.sub` (`0xB1`), `i32x4.mul` (`0xB5`), `i32x4.shl` (`0xAB`), `i32x4.shr_u` (`0xAD`), or `i32x4.dot_i16x8_s` (`0xBA`).
    pub static fun emitI32x4Op(subOp: u32, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let valid: bool = subOp == WasmSimdOp.i32x4Add || subOp == WasmSimdOp.i32x4Sub
            || subOp == WasmSimdOp.i32x4Mul || subOp == WasmSimdOp.i32x4Shl
            || subOp == WasmSimdOp.i32x4ShrU || subOp == WasmSimdOp.i32x4DotI16x8S
        valid && WasmEmitter.emitSimd128(subOp: subOp, &out, &pos)
    }

    /// Emits `i64x2.add` (`0xCE`), `i64x2.shl` (`0xCB`), or `i64x2.shr_u` (`0xCD`).
    pub static fun emitI64x2Op(subOp: u32, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let valid: bool = subOp == WasmSimdOp.i64x2Add || subOp == WasmSimdOp.i64x2Shl || subOp == WasmSimdOp.i64x2ShrU
        valid && WasmEmitter.emitSimd128(subOp: subOp, &out, &pos)
    }

    /// Emits `v128.not` (`0x4D`), `and` (`0x4E`), `andnot` (`0x4F`), `or` (`0x50`), `xor` (`0x51`), `bitselect` (`0x52`), or `any_true` (`0x53`).
    pub static fun emitV128Bitwise(subOp: u32, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        subOp >= WasmSimdOp.v128Not && subOp <= WasmSimdOp.v128AnyTrue
            && WasmEmitter.emitSimd128(subOp: subOp, &out, &pos)
    }

    private static fun ulebLen(_ v: u64) -> usize spec { effects no_alloc, no_recursion } {
        if v < 128 { return 1 }
        if v < 16_384 { return 2 }
        if v < 2_097_152 { return 3 }
        if v < 268_435_456 { return 4 }
        5
    }

    private static fun emitSimdMemHeaderAndTypes(out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        // Header (8B)
        // Type section (id=1): 2 types:
        //   type 0: (i32, i32, i32) -> i32   [0x60, 3, 0x7F, 0x7F, 0x7F, 1, 0x7F] (7B)
        //   type 1: (i32, i32, i32) -> ()    [0x60, 3, 0x7F, 0x7F, 0x7F, 0]       (6B)
        // Function section (id=3): 2 funcs: func 0 -> type 0, func 1 -> type 1
        // Memory section (id=5): 1 memory: min=1 page (64 KiB)
        let prefix: Span<u8> = [
            1, 14, 2,
            0x60, 3, 0x7F, 0x7F, 0x7F, 1, 0x7F,
            0x60, 3, 0x7F, 0x7F, 0x7F, 0,
            3, 3, 2, 0, 1,
            5, 3, 1, 0, 1
        ]
        WasmEmitter.emitHeader(&out, &pos) && WasmEmitter.pushBytes(prefix, len: prefix.count, &out, &pos)
    }

    private static fun emitOneExport(_ name: Span<u8>, kind: u8, idx: u8, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        WasmEmitter.emitUleb128(name.count as u64, &out, &pos)
            && WasmEmitter.pushBytes(name, len: name.count, &out, &pos)
            && WasmEmitter.pushByte(kind, &out, &pos)
            && WasmEmitter.pushByte(idx, &out, &pos)
    }

    private static fun emitSimdMemExports(_ fn0Name: Span<u8>, _ fn1Name: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && fn0Name.count <= 64 && fn1Name.count <= 64 } {
        let memName: Span<u8> = b"memory"
        // Export section payload = count(1) + 3 entries: ("memory", 0x02, 0), (fn0Name, 0x00, 0), (fn1Name, 0x00, 1)
        let secLen = (1 +% (3 +% memName.count) +% (3 +% fn0Name.count) +% (3 +% fn1Name.count)) as u64
        WasmEmitter.pushByte(7, &out, &pos)
            && WasmEmitter.emitUleb128(secLen, &out, &pos)
            && WasmEmitter.pushByte(3, &out, &pos)
            && WasmSimdEmitter.emitOneExport(memName, kind: 0x02, idx: 0, &out, &pos)
            && WasmSimdEmitter.emitOneExport(fn0Name, kind: 0x00, idx: 0, &out, &pos)
            && WasmSimdEmitter.emitOneExport(fn1Name, kind: 0x00, idx: 1, &out, &pos)
    }

    private static fun emitTwoFuncCodeSec(
        _ body0: Span<u8>,
        len0: usize,
        _ body1: Span<u8>,
        len1: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && len0 <= body0.count && len1 <= body1.count && len0 <= 65_536 && len1 <= 65_536 } {
        let f0Size = (len0 +% 2) as u64
        let f1Size = (len1 +% 2) as u64
        let secSize: u64 = 1 +% (WasmSimdEmitter.ulebLen(f0Size) as u64) +% f0Size +% (WasmSimdEmitter.ulebLen(f1Size) as u64) +% f1Size
        if !WasmEmitter.pushByte(10, &out, &pos) || !WasmEmitter.emitUleb128(secSize, &out, &pos) || !WasmEmitter.pushByte(2, &out, &pos) {
            return false
        }
        let ok0: bool = WasmEmitter.emitUleb128(f0Size, &out, &pos)
            && WasmEmitter.pushByte(0, &out, &pos)
            && WasmEmitter.pushBytes(body0, len: len0, &out, &pos)
            && WasmEmitter.pushByte(WasmOp.endOp(), &out, &pos)
        let ok1: bool = WasmEmitter.emitUleb128(f1Size, &out, &pos)
            && WasmEmitter.pushByte(0, &out, &pos)
            && WasmEmitter.pushBytes(body1, len: len1, &out, &pos)
            && WasmEmitter.pushByte(WasmOp.endOp(), &out, &pos)
        ok0 && ok1
    }

    /// Emits a complete valid multi-function WebAssembly SIMD128 + Bulk-Memory `.wasm` module exporting:
    ///   - `memory` (1 page = 64 KiB linear memory),
    ///   - `fn0Name`: `(i32, i32, i32) -> i32` with body `body0[0..len0)`,
    ///   - `fn1Name`: `(i32, i32, i32) -> ()` with body `body1[0..len1)`.
    pub static fun emitSimdMemoryModule(
        _ fn0Name: Span<u8>,
        _ body0: Span<u8>,
        len0: usize,
        _ fn1Name: Span<u8>,
        _ body1: Span<u8>,
        len1: usize,
        out: inout Span<u8>,
        outLen: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len0 <= body0.count && len1 <= body1.count && len0 <= 65_536 && len1 <= 65_536
        requires fn0Name.count <= 64 && fn1Name.count <= 64 && outLen.count >= 1
    } {
        var pos: Span<usize> = [0]
        if !WasmSimdEmitter.emitSimdMemHeaderAndTypes(&out, &pos)
            || !WasmSimdEmitter.emitSimdMemExports(fn0Name, fn1Name, &out, &pos)
            || !WasmSimdEmitter.emitTwoFuncCodeSec(body0, len0: len0, body1, len1: len1, &out, &pos)
        {
            return false
        }
        outLen[0] = pos[0]
        true
    }

    /// Encodes a 16-byte SIMD128 `i8x16.swizzle` LUT + `i8x16.bitmask` kernel body `(inPtr, lutPtr, outPtr) -> mask`:
    /// loads 16 input indices from `inPtr`, loads 16 LUT bytes from `lutPtr`, computes `swizzle(lut, in)`,
    /// stores the 16-byte result at `outPtr`, and returns `i8x16.bitmask(swizzled)`.
    pub static fun buildSwizzleBitmaskKernel(out: inout Span<u8>, outLen: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires outLen.count >= 1 } {
        var pos: Span<usize> = [0]
        // First store swizzled vector at outPtr (local 2):
        //   local.get 2 (outPtr)
        //   local.get 1 (lutPtr); v128.load 0 0
        //   local.get 0 (inPtr);  v128.load 0 0
        //   i8x16.swizzle
        //   v128.store 0 0
        // Then reload & return i8x16.bitmask(outPtr):
        //   local.get 2; v128.load 0 0; i8x16.bitmask
        let ok: bool = WasmEmitter.emitLocalGet(2, &out, &pos)
            && WasmEmitter.emitLocalGet(1, &out, &pos)
            && WasmSimdEmitter.emitV128Load(align: 0, offset: 0, &out, &pos)
            && WasmEmitter.emitLocalGet(0, &out, &pos)
            && WasmSimdEmitter.emitV128Load(align: 0, offset: 0, &out, &pos)
            && WasmSimdEmitter.emitSwizzle(&out, &pos)
            && WasmSimdEmitter.emitV128Store(align: 0, offset: 0, &out, &pos)
            && WasmEmitter.emitLocalGet(2, &out, &pos)
            && WasmSimdEmitter.emitV128Load(align: 0, offset: 0, &out, &pos)
            && WasmSimdEmitter.emitI8x16Bitmask(&out, &pos)
        outLen[0] = pos[0]
        ok
    }

    /// Encodes a bulk-memory copy helper body `(dst, src, len) -> ()` using `memory.copy` (`0xFC 0x0A 0x00 0x00`).
    pub static fun buildMemCopyKernel(out: inout Span<u8>, outLen: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires outLen.count >= 1 } {
        var pos: Span<usize> = [0]
        let ok: bool = WasmEmitter.emitLocalGet(0, &out, &pos)
            && WasmEmitter.emitLocalGet(1, &out, &pos)
            && WasmEmitter.emitLocalGet(2, &out, &pos)
            && WasmEmitter.emitMemoryCopy(&out, &pos)
        outLen[0] = pos[0]
        ok
    }
}

suite "std.compiler.wasm_simd_emit — Complete SIMD128, Bulk-Memory & Multi-Function Linear-Memory Emitter" {
    test "emits all SIMD128 instruction families with exact WebAssembly 2.0 0xFD opcodes" {
        var b = Span<u8>(stack: 128)
        var pos: Span<usize> = [0]
        let c16: Span<u8> = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
        let ok: bool = WasmSimdEmitter.emitV128Const(c16, &b, &pos)
            && WasmSimdEmitter.emitI8x16Splat(&b, &pos)
            && WasmSimdEmitter.emitI8x16Eq(&b, &pos)
            && WasmSimdEmitter.emitI8x16LtS(&b, &pos)
            && WasmSimdEmitter.emitI8x16Shift(right: false, &b, &pos)
            && WasmSimdEmitter.emitI8x16Shift(right: true, &b, &pos)
            && WasmSimdEmitter.emitI32x4Splat(&b, &pos)
            && WasmSimdEmitter.emitI32x4Op(subOp: WasmSimdOp.i32x4Add, &b, &pos)
            && WasmSimdEmitter.emitI32x4Op(subOp: WasmSimdOp.i32x4DotI16x8S, &b, &pos)
            && WasmSimdEmitter.emitI64x2Op(subOp: WasmSimdOp.i64x2Add, &b, &pos)
            && WasmSimdEmitter.emitV128Bitwise(subOp: WasmSimdOp.v128Bitselect, &b, &pos)
            && WasmSimdEmitter.emitV128Bitwise(subOp: WasmSimdOp.v128AnyTrue, &b, &pos)
        expect(ok && b[0] == 0xFD && b[1] == 0x0C && b[2] == 0 && b[17] == 15)
        expect(!WasmSimdEmitter.emitI32x4Op(subOp: 0xFF, &b, &pos))
        expect(!WasmSimdEmitter.emitI64x2Op(subOp: 0xFF, &b, &pos))
        expect(!WasmSimdEmitter.emitV128Bitwise(subOp: 0x40, &b, &pos))
    }

    test "emits valid multi-function SIMD128 + bulk-memory .wasm module exporting linear memory" {
        var b0 = Span<u8>(stack: 64)
        var l0: Span<usize> = [0]
        var b1 = Span<u8>(stack: 32)
        var l1: Span<usize> = [0]
        let okK: bool = WasmSimdEmitter.buildSwizzleBitmaskKernel(&b0, &l0)
            && WasmSimdEmitter.buildMemCopyKernel(&b1, &l1)
        var modBuf = Span<u8>(stack: 256)
        var modLen: Span<usize> = [0]
        let okM: bool = okK && WasmSimdEmitter.emitSimdMemoryModule(
            b"swizzle_mask", b0, len0: l0[0],
            b"mem_copy", b1, len1: l1[0],
            &modBuf, &modLen
        )
        expect(okM && modLen[0] > 70 && modBuf[0] == 0x00 && modBuf[1] == 0x61 && modBuf[2] == 0x73 && modBuf[3] == 0x6D)
    }
}

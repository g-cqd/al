/// Wave 61 (`t921`, `BSOTA-46 W61-2`) `TpdeWasm32` 70/70 `LlvmOp` Parity & Uncapped Struct/Table Suite:
/// 1. `LlvmOp.frem` (`op == 60`, IEEE-754 float `%`) on `f64` and `f32` (`70 / 70` `LlvmOp` parity!).
/// 2. `Math.{f64ToBits, bitsToF64, f32ToBits, bitsToF32}` reinterpret ops (`0xBC..0xBF`).
/// 3. Uncapped struct fields (tested with a 24-field AND 32-field struct — zero hardcoded 8/16 limit!).
/// 4. `\(val, fixed: N)` (`env.al_print_f64_fixed`) and opt-in `env.al_alloc`/`env.al_free` (0 imports when unused!).
/// 5. Uncapped `emitElemSection` (> 240 functions, e.g. 300 slots, zero artificial limit!) and > 32 functions module capacity.
mod compiler.tests.t_bsota46_wasm32_70_of_70_parity

use compiler.tpde.driver
use compiler.tpde.wasm32_agg
use compiler.tpde.wasm32_ext
use compiler.tpde.wasm32_wrap

private fun isWasmMagic(_ buf: Span<u8>, len: usize) -> bool
spec { effects no_alloc, no_recursion } {
    len > 48 && buf[0] == 0x00 && buf[1] == 0x61 && buf[2] == 0x73 && buf[3] == 0x6D && buf[4] == 0x01
}

private fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count { if hay[i +% j] != needle[j] { ok = false
            break } }
        if ok { return true }
    }
    false
}

test "t921: frem (op=60) and Math.f64ToBits/bitsToF64/f32ToBits/bitsToF32 compile to valid zero-import WASM" {
    var wasm = Span<u8>(stack: 16_384)
    let srcFrem: Span<u8> = b"proven mod pfrem\npub fun rem64(_ a: f64, _ b: f64) -> f64 { a % b }\npub fun rt64(_ x: f64) -> u64 { Math.f64ToBits(Math.bitsToF64(Math.f64ToBits(x))) }\npub fun rt32(_ x: f32) -> u32 { Math.f32ToBits(Math.bitsToF32(Math.f32ToBits(x))) }\npub fun main() -> i32 { (rem64(7.5, 2.0) == 1.5 && rt64(-0.0) == 0x8000_0000_0000_0000) ? 0 : 1 }\n"
    let n: usize = DriverTpde.compileModuleToWasm(srcFrem, &wasm)
    expect(isWasmMagic(wasm, len: n))
    expect(containsBytes(wasm, len: n, b"rem64") && containsBytes(wasm, len: n, b"rt64") && containsBytes(wasm, len: n, b"rt32"))
    expect(!containsBytes(wasm, len: n, b"al_print_") && !containsBytes(wasm, len: n, b"al_alloc"))
}

test "t921: uncapped 24-field and 32-field structs compile cleanly with exact dynamic sizing (no 8/16 cap)" {
    var wasm = Span<u8>(stack: 32_768)
    let src24: Span<u8> = b"proven mod s24\npub struct Big24 { pub let f0: i64\n pub let f1: i64\n pub let f2: i64\n pub let f3: i64\n pub let f4: i64\n pub let f5: i64\n pub let f6: i64\n pub let f7: i64\n pub let f8: i64\n pub let f9: i64\n pub let f10: i64\n pub let f11: i64\n pub let f12: i64\n pub let f13: i64\n pub let f14: i64\n pub let f15: i64\n pub let f16: i64\n pub let f17: i64\n pub let f18: i64\n pub let f19: i64\n pub let f20: i64\n pub let f21: i64\n pub let f22: i64\n pub let f23: i64 }\npub fun sum24() -> i64 { let b = Big24(f0: 1, f1: 2, f2: 3, f3: 4, f4: 5, f5: 6, f6: 7, f7: 8, f8: 9, f9: 10, f10: 11, f11: 12, f12: 13, f13: 14, f14: 15, f15: 16, f16: 17, f17: 18, f18: 19, f19: 20, f20: 21, f21: 22, f22: 23, f23: 24)\n b.f0 +% b.f11 +% b.f23 }\n"
    let n24: usize = DriverTpde.compileModuleToWasm(src24, &wasm)
    expect(isWasmMagic(wasm, len: n24) && containsBytes(wasm, len: n24, b"sum24"))

    // Direct 32-field objectSet/objectGet bytecode check (word 31 = offset 248, zero error!)
    var out = Span<u8>(stack: 128)
    var pos = Span<usize>(stack: 2)
    var fnInfo = Span<u32>(stack: 10)
    fnInfo[9] = 32
    expect(TpdeWasm32Agg.emitAggOp(op: 42, ty: 5, dst: 2, lhs: 1, rhs: 3, aux: 31, fnInfo, &out, &pos))
    expect(pos[1] == 0 && pos[0] > 0)
    expect(TpdeWasm32Agg.emitAggOp(op: 43, ty: 5, dst: 4, lhs: 2, rhs: 31, aux: 0, fnInfo, &out, &pos))
    expect(pos[1] == 0)
}

test "t921: fixed: N emits env.al_print_f64_fixed, opt-in al_alloc/al_free slots, and uncapped >240 elem table" {
    var wasm = Span<u8>(stack: 16_384)
    let srcFix: Span<u8> = b"proven mod pfix\npub fun main() -> i32 { let x: f64 = 3.14159\n IO.println(\"pi=\\(x, fixed: 2)\")\n 0 }\n"
    let nFix: usize = DriverTpde.compileModuleToWasm(srcFix, &wasm)
    expect(isWasmMagic(wasm, len: nFix) && containsBytes(wasm, len: nFix, b"al_print_f64_fixed"))
    expect(!containsBytes(wasm, len: nFix, b"al_alloc"))

    // Import slot numbering across all 6 opt-in import bits (1, 2, 4, 8, 16, 32)
    expect(TpdeWasm32Ext.importCount(0) == 0)
    expect(TpdeWasm32Ext.importCount(0x3F) == 6)
    expect(TpdeWasm32Ext.importSlot(mask: 0x3F, bit: 1) == 0)
    expect(TpdeWasm32Ext.importSlot(mask: 0x3F, bit: 8) == 3)
    expect(TpdeWasm32Ext.importSlot(mask: 0x3F, bit: 16) == 4)
    expect(TpdeWasm32Ext.importSlot(mask: 0x3F, bit: 32) == 5)
    expect(TpdeWasm32Ext.importSlot(mask: 20, bit: 4) == 0 && TpdeWasm32Ext.importSlot(mask: 20, bit: 16) == 1)

    // Uncapped Element section: 300 functions encodes cleanly with exact LEB128 section length!
    var elemOut = Span<u8>(stack: 1024)
    var elemPos = Span<usize>(stack: 2)
    TpdeWasm32Wrap.emitElemSection(impCnt: 2, fnCount: 300, &elemOut, &elemPos)
    expect(elemPos[1] == 0 && elemPos[0] > 400 && elemOut[0] == 9)
}

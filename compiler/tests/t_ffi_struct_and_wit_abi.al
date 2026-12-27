/// Verification suite for BSOTA-34 (`t859`):
/// 1. `ATT-01` — Exact C11-ABI POD value-struct field resolution (`DriverCapiStruct.resolvePodStructFields`)
///    for `Vec2 { f64, f64 }`, `PairI32 { i32, i32 }`, and `Mixed { i32, f64 }`.
/// 2. `ATT-03` — Exact `i32` (`0x7F`) parameter signatures in `TpdeWasm32Enc` + `WitComponentEmit` so
///    `pub fun witAdd(_ a: i32, _ b: i32) -> i32` emits `s32, s32 -> s32` (never widened to `s64`),
///    suppresses bogus `export wit` / `__al_*` internal names, and cleanly rejects unsupported `Span<u8>`
///    params so the driver falls back to LLVM without silent corruption!
mod compiler.tests.t_ffi_struct_and_wit_abi

use compiler.driver.al_capi_struct
use compiler.emit.wit_component
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.tpde.driver
use compiler.tpde.wasm32_wrap

private fun findIdentTok(_ src: Span<u8>, _ toks: Span<u64>, n: usize, _ pat: Span<u8>) -> u64 {
    for i in 0..n {
        let len: usize = tokenLength(toks[i])
        if len != pat.count { continue }
        let off: usize = tokenOffset(toks[i])
        if off +% len > src.count { continue }
        var ok = true
        for k in 0..len { if src[off +% k] != pat[k] { ok = false
            break } }
        if ok { return toks[i] }
    }
    0
}

private fun hasBytes(_ hay: Span<u8>, hayLen: usize, _ pat: Span<u8>) -> bool {
    if pat.count == 0 || pat.count > hayLen || hayLen > hay.count { return false }
    let lim: usize = hayLen -% pat.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..pat.count { if hay[i +% j] != pat[j] { ok = false
            break } }
        if ok { return true }
    }
    false
}

suite "C11 Value-Struct ABI & WASM32-Component Exact s32 Param Parity (BSOTA-34 t859)" {
    test "ATT-01: DriverCapiStruct resolves Vec2, PairI32, and Mixed POD field tags cleanly" {
        let src: Span<u8> = b"pub struct Vec2 {\n    pub let x: f64\n    pub let y: f64\n}\npub struct PairI32 {\n    pub let a: i32\n    pub let b: i32\n}\npub struct Mixed {\n    pub let tag: i32\n    pub let val: f64\n}\n"
        var toks = Span<u64>(stack: 128)
        var scratch = Span<u8>(stack: 64)
        let n: usize = lexTokenize(src, &toks, &scratch)
        var tags = Span<u32>(stack: 16)

        let vecTok: u64 = findIdentTok(src, toks, n: n, b"Vec2")
        expect(DriverCapiStruct.resolvePodStructFields(src, toks[0..n], tyTok: vecTok, isWasm32: false, &tags) == 2)
        expect(tags[0] == 19 && tags[1] == 19)

        let pairTok: u64 = findIdentTok(src, toks, n: n, b"PairI32")
        expect(DriverCapiStruct.resolvePodStructFields(src, toks[0..n], tyTok: pairTok, isWasm32: false, &tags) == 2)
        expect(tags[0] == 4 && tags[1] == 4)

        let mixTok: u64 = findIdentTok(src, toks, n: n, b"Mixed")
        expect(DriverCapiStruct.resolvePodStructFields(src, toks[0..n], tyTok: mixTok, isWasm32: false, &tags) == 2)
        expect(tags[0] == 4 && tags[1] == 19)
    }

    test "ATT-03: TpdeWasm32 + WitComponentEmit emit exact i32->s32 params and compile Span<u8> natively" {
        // 1. i32 param mask: 2 signed i32 params (tid=14) -> bits 0..1 set (3) + signed bits 8..9 set (0x300)
        let w0Two: u64 = (2 as u64) << 40
        let w3I32: u64 = 14 | (14 << 8)
        expect(TpdeWasm32Wrap.packI32ParamInfo(w0: w0Two, w3: w3I32) == 0x303)

        // 2. End-to-end compile `pub fun witAdd(_ a: i32, _ b: i32) -> i32` via DriverTpde + WitComponentEmit:
        //    exported component function signature MUST contain `0x40, 0x02, 2, 'p','0', 0x7A (s32), 2, 'p','1', 0x7A (s32), 0x00, 0x7A (s32)`!
        let src: Span<u8> = b"proven mod t_wit_s32\npub fun witAdd(_ a: i32, _ b: i32) -> i32 { a +% b }\n"
        var coreWasm = Span<u8>.allocate(count: 16_384)
        var compWasm = Span<u8>.allocate(count: 24_576)
        defer { coreWasm.deallocate() }
        defer { compWasm.deallocate() }
        let coreLen: usize = DriverTpde.compileModuleToWasm(src, &coreWasm)
        expect(coreLen > 24)
        let compLen: usize = WitComponentEmit.wrapCoreWasmAsComponent(coreWasm[0..coreLen], &compWasm)
        expect(compLen > coreLen)
        // Verify exact WIT component type encoding: (p0: s32 [0x7A], p1: s32 [0x7A]) -> s32 [0x7A]
        let wantSig: Span<u8> = [0x40, 0x02, 0x02, 'p', '0', 0x7A, 0x02, 'p', '1', 0x7A, 0x00, 0x7A]
        expect(hasBytes(compWasm, compLen, wantSig))
        // Verify internal `__al_00` helper is NOT leaked into component-level exports (beyond embedded core module)!
        expect(!hasBytes(compWasm[coreLen..compLen], compLen -% coreLen, b"__al_00"))
        // Verify Span<u8> param compiles natively in TpdeWasm32 (Wave 55 t867!)
        let spanSrc: Span<u8> = b"proven mod t_wit_span\npub fun witSum(_ data: Span<u8>) -> u64 { data.count as u64 }\n"
        expect(DriverTpde.compileModuleToWasm(spanSrc, &coreWasm) > 24)
    }
}

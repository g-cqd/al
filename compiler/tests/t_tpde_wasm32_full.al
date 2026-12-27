/// End-to-end tests for Wave 52 expanded pure-`al` zero-LLVM `TpdeWasm32` (`t846`):
/// - Native `f64` floating-point ops (`newtonSqrt`, `f64.add/sub/mul/div/neg/sqrt/abs/cmp`, `f64`/`i64` casts)
/// - Optional `env.al_print_{i64,f64,str}` host imports + active Data Section (0 imports for pure math modules!)
/// - `__al_test_N` test function export emission (`test "..."` -> exported `() -> i32` returning 1 on pass, 0 on fail)
proven mod compiler.tests.t_tpde_wasm32_full

use compiler.tpde.driver
use compiler.tpde.wasm32_ext

private fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] { ok = false
                break }
        }
        if ok { return true }
    }
    false
}

test "TpdeWasm32 compiles f64 Newton sqrt, casts, and __al_test_0 with ZERO imports" {
    let src: Span<u8> = b"proven mod math_f64\npub fun newtonSqrt(_ x: f64) -> f64 {\n    if x <= 0.0 { return 0.0 }\n    var g: f64 = x > 1.0 ? x * 0.5 : 1.0\n    for _i in 0..16 {\n        g = 0.5 * (g + x / g)\n    }\n    g\n}\npub fun truncSqrt(_ x: f64) -> i64 {\n    newtonSqrt(x) as i64\n}\ntest \"newtonSqrt(9.0) == 3\" {\n    expect(truncSqrt(9.0) == 3)\n}\n"
    var wasm = Span<u8>(stack: 16_384)
    let n: usize = DriverTpde.compileModuleToWasm(src, &wasm)
    expect(n > 100 && wasm[0] == 0x00 && wasm[1] == 0x61 && wasm[2] == 0x73 && wasm[3] == 0x6D)
    expect(containsBytes(wasm, len: n, b"newtonSqrt"))
    expect(containsBytes(wasm, len: n, b"truncSqrt"))
    expect(containsBytes(wasm, len: n, b"__al_test_0"))
    // Pure math module has ZERO env.al_print_* imports!
    expect(!containsBytes(wasm, len: n, b"al_print_"))
}

test "TpdeWasm32 emits env.al_print_{i64,f64,str} imports + Data Section only when IO.println is used" {
    let src: Span<u8> = b"proven mod io_demo\npub fun main() -> i32 {\n    IO.println(\"hello wasm\")\n    IO.println(42)\n    IO.println(3.5)\n    0\n}\n"
    var wasm = Span<u8>(stack: 16_384)
    let n: usize = DriverTpde.compileModuleToWasm(src, &wasm)
    expect(n > 100 && wasm[0] == 0x00 && wasm[1] == 0x61 && wasm[2] == 0x73 && wasm[3] == 0x6D)
    expect(containsBytes(wasm, len: n, b"al_print_str"))
    expect(containsBytes(wasm, len: n, b"al_print_i64"))
    expect(containsBytes(wasm, len: n, b"al_print_f64"))
    expect(containsBytes(wasm, len: n, b"hello wasm"))
    expect(TpdeWasm32Ext.importCount(7) == 3 && TpdeWasm32Ext.importSlot(mask: 7, bit: 4) == 2)
}

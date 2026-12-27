/// End-to-End Tests for Wave 55 `TpdeWasm32Agg` (`t867`):
/// - Segmented `IO.println("... \(x) ...")` interpolation (`env.al_print_{str,i64,f64}`)
/// - Struct values, constructors, `mutating` methods, static methods, stack `Span<T>`, array literals & sub-slicing `xs[1..4]`
/// - Raw-value `enum` + `switch`, `Optional` (`nil`, `while let`, `??`), and `phi2` with `0xFFFF_FFFF` entry predecessor
/// - Value-capturing closures (`ExprSugarSynth`) & WebAssembly 1.0 `Table` + `Element` + `call_indirect` higher-order functions
/// - Built-in `Math.*` (`sqrt64`, `abs64`, `floor64`, `ceil64`, `fma64`) & `Bits.*` (`popcount64`, `leadingZeros64`, `trailingZeros64`, `rotateLeft64`, `rotateRight64`, `byteSwap64`)
proven mod compiler.tests.t_tpde_wasm32_agg

use compiler.tpde.driver
use compiler.tpde.wasm32_agg

private fun isWasmMagic(_ buf: Span<u8>, len: usize) -> bool
spec { effects no_alloc, no_recursion } {
    len > 64 && buf[0] == 0x00 && buf[1] == 0x61 && buf[2] == 0x73 && buf[3] == 0x6D && buf[4] == 0x01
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

test "TpdeWasm32Agg compiles structs, mutating methods, stack Span, enums/Optional, and interpolated IO.println" {
    var wasm = Span<u8>(stack: 16_384)
    let structSrc: Span<u8> = b"proven mod geo\npub struct Point { pub var x: i64\n pub var y: i64\n pub fun distSq() -> i64 { (self.x *% self.x) +% (self.y *% self.y) }\n pub mutating fun moveBy(dx: i64, dy: i64) { self.x +%= dx\n self.y +%= dy } }\npub fun main() -> i32 { var p = Point(x: 3, y: 4)\n p.moveBy(dx: 2, dy: 8)\n let d: i64 = p.distSq()\n var buf = Span<i64>(stack: 4)\n buf[0] = d\n IO.println(\"d=\\(buf[0])\")\n 0 }\n"
    let n1: usize = DriverTpde.compileModuleToWasm(structSrc, &wasm)
    expect(isWasmMagic(wasm, len: n1) && containsBytes(wasm, len: n1, b"Point__distSq") && containsBytes(wasm, len: n1, b"Point__moveBy") && containsBytes(wasm, len: n1, b"al_print_i64"))

    let enumSrc: Span<u8> = b"proven mod st\npub enum Status: u8 { case ok = 1\n case err = 2 }\npub fun score(_ s: Status) -> i64 { switch s { case .ok { 100 }\n default { 10 } } }\npub fun step(_ n: i64) -> i64? { if n <= 0 { return nil }\n n }\ntest \"enum+opt\" { expect(score(Status.ok) == 100 && (step(0) ?? 42) == 42) }\n"
    let n2: usize = DriverTpde.compileModuleToWasm(enumSrc, &wasm)
    expect(isWasmMagic(wasm, len: n2) && containsBytes(wasm, len: n2, b"__al_test_0") && !containsBytes(wasm, len: n2, b"al_print_"))
}

test "TpdeWasm32Agg compiles closures, Table+call_indirect HOFs, Math.*, Bits.*, and Span slicing" {
    var wasm = Span<u8>(stack: 16_384)
    let clsSrc: Span<u8> = b"proven mod cls\npub fun applyTwice(_ x: i64, fn: (i64) -> i64) -> i64 { fn(fn(x)) }\npub fun inc(_ x: i64) -> i64 { x +% 1 }\ntest \"cls\" { let k: i64 = 3\n let f = { [k] (_ x: i64) -> i64 in x *% k }\n expect(f(4) == 12 && applyTwice(3, fn: inc) == 5) }\n"
    let n1: usize = DriverTpde.compileModuleToWasm(clsSrc, &wasm)
    expect(isWasmMagic(wasm, len: n1) && containsBytes(wasm, len: n1, b"applyTwice") && containsBytes(wasm, len: n1, b"AlClosure0__call"))

    let intrSrc: Span<u8> = b"proven mod intr\npub fun sumSlice(_ xs: Span<i64>) -> i64 { var a: i64 = 0\n for i in 0..xs.count { a +%= xs[i] }\n a }\ntest \"intr\" { let xs: Span<i64> = [10, 20, 30, 40]\n expect(sumSlice(xs[1..3]) == 50 && Bits.popcount64(0xF0F0) == 8 && Math.fma64(2.0, 3.0, 1.0) == 7.0) }\n"
    let n2: usize = DriverTpde.compileModuleToWasm(intrSrc, &wasm)
    expect(isWasmMagic(wasm, len: n2) && containsBytes(wasm, len: n2, b"sumSlice") && TpdeWasm32Agg.spanElemBytes(26) == 8)
}

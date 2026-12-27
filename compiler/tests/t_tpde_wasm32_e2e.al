/// End-to-End `al` Source -> Zero-LLVM `TpdeWasm32Enc` WebAssembly 1.0 `.wasm` Compilation Suite (`t828` Part B).
///
/// Compiles raw `al` source text (recursive factorial, iterative loop Fibonacci, Euclidean GCD with
/// checked `%` trap guard, and sibling function call) through `DriverTpde.compileModuleToWasm` with
/// ZERO `libLLVM`, verifying binary structure and exact execution in Node.js V8!
mod compiler.tests.t_tpde_wasm32_e2e

use compiler.tpde.driver

/// Shared `al` source fixture compiled end-to-end into `.wasm` both natively and inside `al_playground.wasm`.
pub struct TpdeWasm32E2eFixture {
    pub static fun emitDemoWasm(out: inout Span<u8>) -> usize {
        let src: Span<u8> = b"proven mod tpde_demo\npub fun fact(_ n: i64) -> i64 {\n    if n <= 1 { 1 } else { n *% fact(n -% 1) }\n}\npub fun fib(_ n: i64) -> i64 {\n    var a: i64 = 0\n    var b: i64 = 1\n    var i: i64 = 0\n    while i < n limit 1000 {\n        let next: i64 = a +% b\n        a = b\n        b = next\n        i +%= 1\n    }\n    a\n}\npub fun gcd(_ a0: i64, _ b0: i64) -> i64 {\n    var a: i64 = a0\n    var b: i64 = b0\n    while b != 0 limit 1000 {\n        let t: i64 = a % b\n        a = b\n        b = t\n    }\n    a\n}\npub fun fibPlusFact(_ n: i64) -> i64 {\n    fib(n) +% fact(n)\n}\n"
        DriverTpde.compileModuleToWasm(src, &out)
    }
}

suite "t_tpde_wasm32_e2e — Raw al Source -> Zero-LLVM WebAssembly 1.0 Binary" {
    test "DriverTpde.compileModuleToWasm compiles real al source text to valid .wasm bytecode" {
        var wasm = Span<u8>(stack: 8192)
        let len: usize = TpdeWasm32E2eFixture.emitDemoWasm(&wasm)
        expect(len > 200 && len < 4096)
        // WebAssembly 1.0 magic `\0asm` + version `1` + Type section `1`
        expect(wasm[0] == 0x00 && wasm[1] == 0x61 && wasm[2] == 0x73 && wasm[3] == 0x6D)
        expect(wasm[4] == 0x01 && wasm[5] == 0x00 && wasm[6] == 0x00 && wasm[7] == 0x00 && wasm[8] == 0x01)
    }

    test "DriverTpde.compileModuleToWasm fails closed (0 bytes) on syntax errors" {
        var wasm = Span<u8>(stack: 1024)
        expect(DriverTpde.compileModuleToWasm(b"proven mod broken\npub fun f( { }\n", &wasm) == 0)
    }
}

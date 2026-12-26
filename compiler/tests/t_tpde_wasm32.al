/// Regression & Node.js V8 Live Execution Suite for `compiler/tpde/wasm32.al` (`t828`).
///
/// Builds real flat `LlvmBuilder` SSA IR kernels (64-bit arithmetic/bitwise/select, CFG `if`/`else` clamp,
/// iterative loop Fibonacci with `alloca`/`load`/`store`, linear-memory `gep`/`store`/`load` sum,
/// and multi-function sibling `call`), encodes them into WebAssembly 1.0 `.wasm` bytecode via `TpdeWasm32Enc`,
/// and verifies binary structure (plus live Node.js V8 execution in CI/local verification).
proven mod compiler.tests.t_tpde_wasm32

use compiler.tpde.wasm32

/// Pure `TpdeIr` kernel builders producing a 5-function WebAssembly 1.0 `.wasm` module.
pub struct TpdeWasm32TestKernels {
    private static fun pack(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        (op as u64) | ((ty as u64) << 8) | ((dst as u64) << 16) | ((lhs as u64) << 32) | ((rhs as u64) << 48)
    }

    private static fun push(ir: inout Span<u64>, n: inout Span<usize>, op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let base: usize = n[0] *% 2
        if base +% 1 < ir.count {
            ir[base] = TpdeWasm32TestKernels.pack(op: op, ty: ty, dst: dst, lhs: lhs, rhs: rhs)
            ir[base +% 1] = aux
            n[0] +%= 1
        }
    }

    /// Fn 0 `arith(a, b) -> i64`: `((a * b + 100000) ^ (a << 2)) - (b /s 3)`
    private static fun buildArith(ir: inout Span<u64>, n: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p0: u32 = 0x8000
        let p1: u32 = 0x8001
        TpdeWasm32TestKernels.push(&ir, &n, op: 7, ty: 5, dst: 1, lhs: p0, rhs: p1, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 1, ty: 5, dst: 2, lhs: 0, rhs: 0, aux: 100_000)
        TpdeWasm32TestKernels.push(&ir, &n, op: 5, ty: 5, dst: 3, lhs: 1, rhs: 2, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 13, ty: 5, dst: 4, lhs: p0, rhs: 0xC002, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 12, ty: 5, dst: 5, lhs: 3, rhs: 4, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 47, ty: 15, dst: 6, lhs: p1, rhs: 0xC003, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 6, ty: 5, dst: 7, lhs: 5, rhs: 6, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 31, ty: 5, dst: 0, lhs: 7, rhs: 0, aux: 0)
    }

    /// Fn 1 `clamp(x, lo, hi) -> i64`: CFG `if x < lo { return lo } else if x > hi { return hi } else { return x }`
    private static fun buildClamp(ir: inout Span<u64>, n: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p0: u32 = 0x8000
        let p1: u32 = 0x8001
        let p2: u32 = 0x8002
        TpdeWasm32TestKernels.push(&ir, &n, op: 50, ty: 1, dst: 1, lhs: p0, rhs: p1, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 29, ty: 0, dst: 0, lhs: 1, rhs: 1, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 30, ty: 0, dst: 0, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 31, ty: 5, dst: 0, lhs: p1, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 30, ty: 0, dst: 1, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 52, ty: 1, dst: 2, lhs: p0, rhs: p2, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 29, ty: 0, dst: 2, lhs: 2, rhs: 3, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 30, ty: 0, dst: 2, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 31, ty: 5, dst: 0, lhs: p2, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 30, ty: 0, dst: 3, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 31, ty: 5, dst: 0, lhs: p0, rhs: 0, aux: 0)
    }

    /// Fn 2 `fib(n) -> i64`: iterative loop with `alloca`/`load`/`store` mutable locals (`a`, `b`, `i`).
    private static fun buildFib(ir: inout Span<u64>, n: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p0: u32 = 0x8000
        TpdeWasm32TestKernels.push(&ir, &n, op: 2, ty: 5, dst: 1, lhs: 0, rhs: 0, aux: 8)
        TpdeWasm32TestKernels.push(&ir, &n, op: 2, ty: 5, dst: 2, lhs: 0, rhs: 0, aux: 8)
        TpdeWasm32TestKernels.push(&ir, &n, op: 2, ty: 5, dst: 3, lhs: 0, rhs: 0, aux: 8)
        TpdeWasm32TestKernels.push(&ir, &n, op: 4, ty: 5, dst: 0, lhs: 0xC000, rhs: 1, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 4, ty: 5, dst: 0, lhs: 0xC001, rhs: 2, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 4, ty: 5, dst: 0, lhs: 0xC000, rhs: 3, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 28, ty: 0, dst: 0, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 30, ty: 0, dst: 0, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 3, ty: 5, dst: 4, lhs: 3, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 50, ty: 1, dst: 5, lhs: 4, rhs: p0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 29, ty: 0, dst: 1, lhs: 5, rhs: 2, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 30, ty: 0, dst: 1, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 3, ty: 5, dst: 6, lhs: 1, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 3, ty: 5, dst: 7, lhs: 2, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 5, ty: 5, dst: 8, lhs: 6, rhs: 7, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 4, ty: 5, dst: 0, lhs: 7, rhs: 1, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 4, ty: 5, dst: 0, lhs: 8, rhs: 2, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 5, ty: 5, dst: 9, lhs: 4, rhs: 0xC001, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 4, ty: 5, dst: 0, lhs: 9, rhs: 3, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 28, ty: 0, dst: 0, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 30, ty: 0, dst: 2, lhs: 0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 3, ty: 5, dst: 10, lhs: 1, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 31, ty: 5, dst: 0, lhs: 10, rhs: 0, aux: 0)
    }

    /// Fn 3 `memSum(ptr, v0, v1) -> i64`: writes `v0` at `ptr[0]`, `v1` at `ptr[1]` (stride 8) and returns `ptr[0] + ptr[1]`.
    private static fun buildMemSum(ir: inout Span<u64>, n: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p0: u32 = 0x8000
        let p1: u32 = 0x8001
        let p2: u32 = 0x8002
        TpdeWasm32TestKernels.push(&ir, &n, op: 4, ty: 5, dst: 0, lhs: p1, rhs: p0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 24, ty: 6, dst: 1, lhs: p0, rhs: 0xC001, aux: 8)
        TpdeWasm32TestKernels.push(&ir, &n, op: 4, ty: 5, dst: 0, lhs: p2, rhs: 1, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 3, ty: 5, dst: 2, lhs: p0, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 3, ty: 5, dst: 3, lhs: 1, rhs: 0, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 5, ty: 5, dst: 4, lhs: 2, rhs: 3, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 31, ty: 5, dst: 0, lhs: 4, rhs: 0, aux: 0)
    }

    /// Fn 4 `doubleFib(n) -> i64`: calls sibling Fn 2 (`fib(n)`) and multiplies by 2.
    private static fun buildDoubleFib(ir: inout Span<u64>, n: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        TpdeWasm32TestKernels.push(&ir, &n, op: 34, ty: 5, dst: 1, lhs: 0x8000, rhs: 0, aux: 2 | (1 << 16))
        TpdeWasm32TestKernels.push(&ir, &n, op: 7, ty: 5, dst: 2, lhs: 1, rhs: 0xC002, aux: 0)
        TpdeWasm32TestKernels.push(&ir, &n, op: 31, ty: 5, dst: 0, lhs: 2, rhs: 0, aux: 0)
    }

    private static fun setMeta(meta: inout Span<u32>, idx: usize, irOff: usize, insts: usize, params: u32, nOff: u32, nLen: u32)
    spec { effects no_alloc, no_recursion; requires idx *% 6 +% 5 < meta.count } {
        let b: usize = idx *% 6
        meta[b] = irOff as u32
        meta[b +% 1] = insts as u32
        meta[b +% 2] = params
        meta[b +% 3] = 1
        meta[b +% 4] = nOff
        meta[b +% 5] = nLen
    }

    /// Emits the complete 5-function WebAssembly 1.0 `.wasm` test module into `out`; returns byte count.
    pub static fun emitSuiteModule(out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var ir = Span<u64>(stack: 256)
        var n = Span<usize>(stack: 1)
        var meta = Span<u32>(stack: 30)
        let s0: usize = n[0]
        TpdeWasm32TestKernels.buildArith(&ir, &n)
        TpdeWasm32TestKernels.setMeta(&meta, idx: 0, irOff: s0 *% 2, insts: n[0] -% s0, params: 2, nOff: 0, nLen: 5)
        let s1: usize = n[0]
        TpdeWasm32TestKernels.buildClamp(&ir, &n)
        TpdeWasm32TestKernels.setMeta(&meta, idx: 1, irOff: s1 *% 2, insts: n[0] -% s1, params: 3, nOff: 5, nLen: 5)
        let s2: usize = n[0]
        TpdeWasm32TestKernels.buildFib(&ir, &n)
        TpdeWasm32TestKernels.setMeta(&meta, idx: 2, irOff: s2 *% 2, insts: n[0] -% s2, params: 1, nOff: 10, nLen: 3)
        let s3: usize = n[0]
        TpdeWasm32TestKernels.buildMemSum(&ir, &n)
        TpdeWasm32TestKernels.setMeta(&meta, idx: 3, irOff: s3 *% 2, insts: n[0] -% s3, params: 3, nOff: 13, nLen: 6)
        let s4: usize = n[0]
        TpdeWasm32TestKernels.buildDoubleFib(&ir, &n)
        TpdeWasm32TestKernels.setMeta(&meta, idx: 4, irOff: s4 *% 2, insts: n[0] -% s4, params: 1, nOff: 19, nLen: 9)
        TpdeWasm32Enc.emitModule(ir, meta, fnCount: 5, b"arithclampfibmemSumdoubleFib", &out)
    }
}

suite "t_tpde_wasm32 — Pure-al Zero-LLVM WebAssembly 1.0 Bytecode Emitter" {
    test "ULEB128/SLEB128 and 5-function CFG/loop/memory/call module encode cleanly" {
        var leb = Span<u8>(stack: 16)
        var lp = Span<usize>(stack: 2)
        TpdeWasm32Enc.putUleb(624_485, &leb, &lp)
        expect(lp[1] == 0 && lp[0] == 3 && leb[0] == 0xE5 && leb[1] == 0x8E && leb[2] == 0x26)
        lp[0] = 0
        TpdeWasm32Enc.putSleb(-123_456, &leb, &lp)
        expect(lp[1] == 0 && lp[0] == 3 && leb[0] == 0xC0 && leb[1] == 0xBB && leb[2] == 0x78)

        var wasm = Span<u8>(stack: 4096)
        let len: usize = TpdeWasm32TestKernels.emitSuiteModule(&wasm)
        expect(len > 200 && len < 2048)
        // WebAssembly 1.0 magic `\0asm` + version `1` + Type section `1`
        expect(wasm[0] == 0x00 && wasm[1] == 0x61 && wasm[2] == 0x73 && wasm[3] == 0x6D)
        expect(wasm[4] == 0x01 && wasm[5] == 0x00 && wasm[6] == 0x00 && wasm[7] == 0x00 && wasm[8] == 0x01)

        // Single-function helper emitFunctionModule
        var sIr = Span<u64>(stack: 8)
        var sn = Span<usize>(stack: 1)
        sIr[0] = 5 | (5 << 8) | (1 << 16) | (0x8000 << 32) | (0x8001 << 48)
        sIr[2] = 31 | (5 << 8) | (1 << 32)
        sn[0] = 2
        var single = Span<u8>(stack: 512)
        let sLen: usize = TpdeWasm32Enc.emitFunctionModule(sIr, instCount: sn[0], paramCount: 2, retNonVoid: true, b"add", &single)
        expect(sLen > 40 && single[0] == 0x00 && single[1] == 0x61 && single[8] == 0x01)
    }
}

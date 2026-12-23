/// Head-to-head Phase 31 bSOTA benchmark (`proven mod`) for hardware ARM64 NEON `vqtbl1q` (`TBL.16B`) + `SDOT.4S` kernels:
/// 23. `q4_q8_tbl_sdot_matvec` (256 × 1024 `Q4_0` × `Q8_0` MatVec via 16-lane `vqtbl1q` nibble LUT + `SDOT.4S`)
/// 24. `iq4_xs_tbl_sdot_matvec` (256 × 1024 `IQ4_XS` × `Q8_0` MatVec via 16-lane `vqtbl1q` bell-fitted LUT + `SDOT.4S`)
proven mod benchmarks.ml_transformers.bench_ml_sdot

use al.std.bench.clock
use al.std.io.stdio
use al.std.ml.iquant
use al.std.ml.sdot_kernels

fun appendU64(_ val: u64, buf: inout Span<u8>, pos: inout Span<usize>) {
    var digits = Span<u8>(stack: 24)
    var n: usize = 0
    var v: u64 = val
    if v == 0 {
        digits[0] = 48
        n = 1
    } else {
        for v > 0 limit 24 {
            digits[n] = (48 +% (v % 10)) as u8
            v = v / 10
            n +%= 1
        }
    }
    var p: usize = pos[0]
    var i: usize = n
    for i > 0 limit 24 {
        i -%= 1
        if p < buf.count {
            buf[p] = digits[i]
            p +%= 1
        }
    }
    pos[0] = p
}

fun printMetric(_ name: Str, ns: u64, iters: u64, checkInt: i64) {
    Console.printCString(name)
    var buf = Span<u8>(stack: 96)
    var pos = Span<usize>(stack: 1)
    buf[0] = 32
    pos[0] = 1
    appendU64(ns, &buf, &pos)
    buf[pos[0]] = 32
    pos[0] = pos[0] +% 1
    appendU64(iters, &buf, &pos)
    buf[pos[0]] = 32
    pos[0] = pos[0] +% 1
    var absV = checkInt as u64
    if checkInt < 0 {
        buf[pos[0]] = 45
        pos[0] = pos[0] +% 1
        absV = (0 -% checkInt) as u64
    }
    appendU64(absV, &buf, &pos)
    buf[pos[0]] = 10
    pos[0] = pos[0] +% 1
    let _w: bool = Console.writeStdout(buf, len: pos[0])
}

fun benchQ4Q8TblSdotMatVec() {
    let rows: usize = 256
    let bpr: usize = 32
    let totalBlocks: usize = rows *% bpr
    var w = Span<u8>(heap: totalBlocks *% 18)
    for b in 0..totalBlocks {
        let off: usize = b *% 18
        w[off] = 0x00
        w[off +% 1] = 0x34
        for j in 0..16 {
            w[off +% 2 +% j] = ((b *% 29 +% j *% 13) & 0xFF) as u8
        }
    }
    var xQ8 = Span<u8>(heap: bpr *% 34)
    for b in 0..bpr {
        let off: usize = b *% 34
        xQ8[off] = 0x00
        xQ8[off +% 1] = 0x34
        for j in 0..32 {
            xQ8[off +% 2 +% j] = (((b *% 7 +% j *% 3) % 15) as i32 - 7) as u8
        }
    }
    var out = Span<f32>(heap: rows)
    let _w: bool = SdotKernels.matVecQ4ZeroSdot(w, wByteOffset: 0, xQ8, rows: rows, blocksPerRow: bpr, &out)
    let iters: usize = 400
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        xQ8[2 +% (it & 31)] = ((it & 15) as i32 - 7) as u8
        let _ok: bool = SdotKernels.matVecQ4ZeroSdot(w, wByteOffset: 0, xQ8, rows: rows, blocksPerRow: bpr, &out)
        acc += out[0] + out[rows -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("q4_q8_tbl_sdot_matvec", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchIq4XsTblSdotMatVec() {
    let rows: usize = 256
    let bpr: usize = 4
    let q8Blocks: usize = bpr *% 8
    let totalBlocks: usize = rows *% bpr
    var w = Span<u8>(heap: totalBlocks *% 136)
    for b in 0..totalBlocks {
        let off: usize = b *% 136
        w[off] = 0x00
        w[off +% 1] = 0x34
        w[off +% 2] = 0xAA
        w[off +% 3] = 0xAA
        for s in 0..4 {
            w[off +% 4 +% s] = ((b +% s *% 3) & 0xFF) as u8
        }
        for j in 0..128 {
            w[off +% 8 +% j] = ((b *% 19 +% j *% 7) & 0xFF) as u8
        }
    }
    var xQ8 = Span<u8>(heap: q8Blocks *% 34)
    for b in 0..q8Blocks {
        let off: usize = b *% 34
        xQ8[off] = 0x00
        xQ8[off +% 1] = 0x34
        for j in 0..32 {
            xQ8[off +% 2 +% j] = (((b *% 7 +% j *% 3) % 15) as i32 - 7) as u8
        }
    }
    var out = Span<f32>(heap: rows)
    let _w: bool = IQuant.matVecIq4XsSdot(w, wByteOffset: 0, xQ8, rows: rows, blocksPerRow: bpr, &out)
    let iters: usize = 400
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        xQ8[2 +% (it & 31)] = ((it & 15) as i32 - 7) as u8
        let _ok: bool = IQuant.matVecIq4XsSdot(w, wByteOffset: 0, xQ8, rows: rows, blocksPerRow: bpr, &out)
        acc += out[0] + out[rows -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("iq4_xs_tbl_sdot_matvec", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

pub fun main() -> i32 {
    benchQ4Q8TblSdotMatVec()
    benchIq4XsTblSdotMatVec()
    0
}

/// Extended Verified-Systems Benchmark Suite (`al` vs Blood vs Rattle vs C).
///
/// Exercises the exact verification, proof-carrying optimization, linear capability,
/// witness-replay, and open-world ML/FFI dimensions unique to verified systems languages:
///   1. `BSEARCH_CLAMP`: 2M binary searches + post-loop clamp (DiffGraph 0 loop/clamp traps)
///   2. `BARRETT_DIV9` : 20M bounded `u32 [0..80] / 9` (PCO W8 narrow Barrett `0 udiv`)
///   3. `SLIDING_WIN4` : 16 MiB 4-byte sliding window checksum (PCO W3 high-water bounds)
///   4. `LINEAR_CAP`   : 10M zero-overhead `linear struct` capability handle transitions
///   5. `DIFF_REPLAY`  : 100k Farkas difference-graph witness replays (`std.formal.diff_graph`)
///   6. `Q4_DOT_ML`    : 100x Q4_0 65,536-weight quantized dot product + `@export` C-ABI FFI
proven mod benchmarks.verified_langs.bench_verified

use al.std.bench.clock
use al.std.io.stdio
use std.formal.diff_graph

/// Linear capability token — must be explicitly consumed (`close()`) with zero runtime overhead.
pub linear struct CapLedger {
    pub let tokenId: u64
    pub var acc: u64

    pub mutating fun step(_ delta: u64)
    spec { effects no_alloc, no_recursion } {
        self.acc = (self.acc *% 6_364_136_223_846_793_005) +% delta +% self.tokenId
    }

    pub consuming fun close() -> u64
    spec { effects no_alloc, no_recursion } {
        self.acc ^ self.tokenId
    }
}

pub fun splitmix64(state: inout u64) -> u64
spec { effects no_alloc, no_recursion } {
    state +%= 0x9E37_79B9_7F4A_7C15
    var z: u64 = state
    z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
    z ^ (z >> 31)
}

/// Kernel 1: Binary search + post-loop clamp (DiffGraph eliminates BOTH loop & clamp bounds checks).
pub fun benchBsearchClamp(_ ts: Span<u64>, _ queries: Span<u64>, salt: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires ts.count >= 1 && ts.count <= 1_000_000
} {
    let n: usize = ts.count
    let qn: usize = queries.count
    var acc: u64 = salt
    for q in 0..qn {
        let target: u64 = queries[q]
        var lo: usize = 0
        var hi: usize = n
        for lo < hi limit 32 {
            let mid: usize = lo +% ((hi -% lo) >> 1)
            if ts[mid] < target {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        let idx: usize = lo < n ? lo : (n -% 1)
        acc = (acc *% 1_315_423_911) ^ (ts[idx] -% target)
    }
    acc
}

/// Kernel 2: Narrow bounded `u32 [0..80] / 9` via PCO W8 Barrett (`mul + lsr`, 0 `udiv`).
pub fun barrettDiv9(_ x: u32) -> u32
spec {
    effects no_alloc, no_recursion
    requires x <= 80
    ensures result <= 8
} {
    x / 9
}

pub fun benchBarrettDiv9(iters: u32, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    var acc: u64 = salt
    var x: u32 = (salt as u32) & 63
    for _ in 0..iters {
        let q: u32 = barrettDiv9(x)
        acc = (acc *% 31) +% (q as u64)
        x = x +% 7
        if x > 80 {
            x -%= 81
        }
    }
    acc
}

/// Kernel 3: 16 MiB 4-byte sliding window checksum (high-water bounds check coalescing).
pub fun benchSlidingWin4(_ buf: Span<u8>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = buf.count
    if n < 4 {
        return salt
    }
    let lim: usize = n -% 3
    var acc: u64 = salt
    for i in 0..lim {
        let w: u64 = (buf[i] as u64)
        | ((buf[i +% 1] as u64) << 8)
        | ((buf[i +% 2] as u64) << 16)
        | ((buf[i +% 3] as u64) << 24)
        acc = (acc *% 1_099_511_628_211) ^ w
    }
    acc
}

/// Kernel 4: 10M zero-overhead `linear struct` capability handle transitions.
pub fun benchLinearCap(iters: u32, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    var cap = CapLedger(tokenId: 0xA1_CA90_0001, acc: salt)
    for i in 0..iters {
        cap.step(i as u64)
    }
    cap.close()
}

/// Kernel 5: 100k zero-alloc Farkas difference-graph witness replays (`std.formal.diff_graph`).
pub fun benchDiffReplay(iters: u32, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    var src = Span<u32>(stack: 4)
    var dst = Span<u32>(stack: 4)
    var wt = Span<i64>(stack: 4)
    src[0] = 0
    dst[0] = 1
    wt[0] = 1
    src[1] = 1
    dst[1] = 2
    wt[1] = 2
    src[2] = 2
    dst[2] = 3
    wt[2] = -1
    src[3] = 3
    dst[3] = 4
    wt[3] = 5
    var wit = Span<u32>(stack: 4)
    wit[0] = 0
    wit[1] = 1
    wit[2] = 2
    wit[3] = 3
    var acc: u64 = salt
    for i in 0..iters {
        let delta = ((i & 7) as i64) -% 3
        wt[2] = delta
        let bound: i64 = 8 +% delta
        let ok: bool = DiffGraph.replayDiffPath(numNodes: 5, edgeCount: 4, src, dst, wt, wit, pathLen: 4, fromNode: 0, toNode: 4, bound: bound)
        acc = (acc *% 31) +% (ok ? ((i as u64) +% 1) : 0)
    }
    acc
}

/// Kernel 6: Open-world ML Q4_0 quantized dot product (32 weights per 18-byte block, bit-exact i32 scale).
@export("al_q4_dot_i64")
pub fun q4DotI64(_ blocks: Span<u8>, _ xs: Span<i32>, numBlocks: usize, scaleBias: i64) -> i64
spec {
    effects no_alloc, no_recursion
    requires numBlocks *% 18 <= blocks.count && numBlocks *% 32 <= xs.count
} {
    var total: i64 = 0
    for b in 0..numBlocks {
        let bo: usize = b *% 18
        let xo: usize = b *% 32
        let scale: i64 = ((blocks[bo] as i64) | ((blocks[bo +% 1] as i64) << 8)) -% 128 +% scaleBias
        var blkSum: i64 = 0
        for j in 0..16 {
            let byte: u8 = blocks[bo +% 2 +% j]
            let lo: i64 = ((byte & 0x0F) as i64) -% 8
            let hi: i64 = (((byte >> 4) & 0x0F) as i64) -% 8
            blkSum +%= lo *% (xs[xo +% j] as i64) +% hi *% (xs[xo +% 16 +% j] as i64)
        }
        total +%= blkSum *% scale
    }
    total
}

pub fun benchQ4Dot(_ blocks: Span<u8>, _ xs: Span<i32>, numBlocks: usize, reps: u32, salt: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires numBlocks *% 18 <= blocks.count && numBlocks *% 32 <= xs.count
} {
    var acc: u64 = salt
    for r in 0..reps {
        let bias = ((r as u64) ^ (salt & 7)) as i64
        let d: i64 = q4DotI64(blocks, xs, numBlocks: numBlocks, scaleBias: bias)
        acc = (acc *% 131) ^ (d as u64)
    }
    acc
}

fun median7(samples: inout Span<u64>) -> u64 {
    for i in 1..7 {
        let key: u64 = samples[i]
        var j: usize = i
        for j > 0 && samples[j -% 1] > key limit 8 {
            samples[j] = samples[j -% 1]
            j -%= 1
        }
        samples[j] = key
    }
    samples[3]
}

fun initBenchData(
    ts: inout Span<u64>, queries: inout Span<u64>, winBuf: inout Span<u8>, blocks: inout Span<u8>, xs: inout Span<i32>
) {
    var st: u64 = 0x1234_5678_9ABC_DEF0
    var prev: u64 = 1_700_000_000_000
    ts[0] = prev
    for i in 1..ts.count {
        prev +%= 10 +% (splitmix64(&st) & 127)
        ts[i] = prev
    }
    let minT: u64 = ts[0]
    let spanT: u64 = (ts[ts.count -% 1] -% minT) +% 1
    for q in 0..queries.count {
        queries[q] = minT +% (splitmix64(&st) % spanT)
    }
    for i in 0..winBuf.count {
        winBuf[i] = ((i *% 37 +% 13) & 0xFF) as u8
    }
    for i in 0..blocks.count {
        blocks[i] = ((i *% 29 +% 7) & 0xFF) as u8
    }
    for i in 0..xs.count {
        xs[i] = ((i & 31) as i32) -% 16
    }
}

fun runFirstThree(_ ts: Span<u64>, _ queries: Span<u64>, _ winBuf: Span<u8>)
spec { effects io.clock, io.stdio } {
    var s = Span<u64>(stack: 7)
    var c1: u64 = benchBsearchClamp(ts, queries, salt: 99)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        c1 ^= benchBsearchClamp(ts, queries, salt: r as u64)
        s[r] = BenchClock.nowNanoseconds() -% t0
    }
    IO.println("BSEARCH_NS=\(median7(&s)) BSEARCH_CHK=\(c1)")

    var c2: u64 = benchBarrettDiv9(iters: 20_000_000, salt: 99)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        c2 ^= benchBarrettDiv9(iters: 20_000_000, salt: r as u64)
        s[r] = BenchClock.nowNanoseconds() -% t0
    }
    IO.println("BARRETT_NS=\(median7(&s)) BARRETT_CHK=\(c2)")

    var c3: u64 = benchSlidingWin4(winBuf, salt: 99)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        c3 ^= benchSlidingWin4(winBuf, salt: r as u64)
        s[r] = BenchClock.nowNanoseconds() -% t0
    }
    IO.println("WIN4_NS=\(median7(&s)) WIN4_CHK=\(c3)")
}

fun runLastThree(_ blocks: Span<u8>, _ xs: Span<i32>, q4Blocks: usize)
spec { effects io.clock, io.stdio } {
    var s = Span<u64>(stack: 7)
    var c4: u64 = benchLinearCap(iters: 10_000_000, salt: 99)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        c4 ^= benchLinearCap(iters: 10_000_000, salt: r as u64)
        s[r] = BenchClock.nowNanoseconds() -% t0
    }
    IO.println("LINCAP_NS=\(median7(&s)) LINCAP_CHK=\(c4)")

    var c5: u64 = benchDiffReplay(iters: 100_000, salt: 99)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        c5 ^= benchDiffReplay(iters: 100_000, salt: r as u64)
        s[r] = BenchClock.nowNanoseconds() -% t0
    }
    IO.println("REPLAY_NS=\(median7(&s)) REPLAY_CHK=\(c5)")

    var c6: u64 = benchQ4Dot(blocks, xs, numBlocks: q4Blocks, reps: 100, salt: 99)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        c6 ^= benchQ4Dot(blocks, xs, numBlocks: q4Blocks, reps: 100, salt: r as u64)
        s[r] = BenchClock.nowNanoseconds() -% t0
    }
    IO.println("Q4DOT_NS=\(median7(&s)) Q4DOT_CHK=\(c6)")
}

pub fun main() -> i32
spec { effects io.clock, io.stdio } {
    let q4Blocks: usize = 2048
    var ts = Span<u64>(heap: 262_144)
    var queries = Span<u64>(heap: 2_000_000)
    var winBuf = Span<u8>(heap: 16_777_216)
    var blocks = Span<u8>(heap: q4Blocks *% 18)
    var xs = Span<i32>(heap: q4Blocks *% 32)
    initBenchData(&ts, &queries, &winBuf, &blocks, &xs)
    runFirstThree(ts, queries, winBuf)
    runLastThree(blocks, xs, q4Blocks: q4Blocks)
    ts.deallocate()
    queries.deallocate()
    winBuf.deallocate()
    blocks.deallocate()
    xs.deallocate()
    0
}

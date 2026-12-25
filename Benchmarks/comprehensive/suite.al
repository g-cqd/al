/// Comprehensive 8-scenario cross-language benchmark suite in `al` (`proven mod`).
///
/// Scenarios (100% bit-exact 64-bit checksum parity across C, C++, Rust, Go, Zig, Swift, and `al` versions):
///   1. LOG     — HTTP access-log ingestion & 5xx error triage (32 MiB)
///   2. JSON    — JSON stateful structural scanner (16 MiB)
///   3. HASH    — Streaming FNV-1a 64-bit digest (32 MiB)
///   4. BSEARCH — Sorted time-series binary search (2M queries / 262k keys)
///   5. PROTO   — Protobuf varint + zigzag + fixed64 wire encode & single-pass decode (500k records)
///   6. SORT    — 8-pass LSB radix sort over 500k `u64` keys
///   7. MATMUL  — Dense 160x160 `f64` matrix multiply (8 reps, exact integer-valued `f64`)
///   8. CHACHA  — RFC 8439 ChaCha20 20-round stream cipher (16 MiB)
proven mod benchmarks.comprehensive.suite

use al.std.bench.clock
use al.std.io.stdio

pub struct SuiteCfg {
    pub static let logBytes: usize = 33_554_432
    pub static let jsonBytes: usize = 16_777_216
    pub static let tsCount: usize = 262_144
    pub static let queryCount: usize = 2_000_000
    pub static let protoCount: usize = 500_000
    pub static let sortCount: usize = 500_000
    pub static let matN: usize = 160
    pub static let matReps: usize = 8
    pub static let chachaBytes: usize = 16_777_216
}

fun splitmix64(_ state: inout u64) -> u64
spec { effects no_alloc, no_recursion } {
    state +%= 0x9E37_79B9_7F4A_7C15
    var z: u64 = state
    z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
    z ^ (z >> 31)
}

@inline(always)
fun rotl32(_ x: u32, _ n: u32) -> u32
spec { effects no_alloc, no_recursion } {
    (x << n) | (x >> (32 -% n))
}

fun scanLogs(_ buf: Span<u8>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = buf.count
    var lines: u64 = 0
    var err5xx: u64 = 0
    var acc: u64 = salt
    for i in 0..n {
        let b: u8 = buf[i]
        if b == 10 {
            lines +%= 1
            acc +%= i
        } else if b == 53 && i > 0 && i +% 2 < n && buf[i -% 1] == 32 {
            let d1: u8 = buf[i +% 1]
            let d2: u8 = buf[i +% 2]
            if d1 >= 48 && d1 <= 57 && d2 >= 48 && d2 <= 57 {
                err5xx +%= 1
                acc ^= i
            }
        }
    }
    (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFF_FFFF)
}

@inline(always)
fun isJsonStructural(_ b: u8) -> bool
spec { effects no_alloc, no_recursion } {
    b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44
}

fun scanJson(_ buf: Span<u8>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = buf.count
    var inStr = false
    var esc = false
    var structural: u64 = 0
    var strings: u64 = 0
    var posHash: u64 = salt
    for i in 0..n {
        let b: u8 = buf[i]
        if inStr {
            if esc {
                esc = false
            } else if b == 92 {
                esc = true
            } else if b == 34 {
                inStr = false
                strings +%= 1
            }
        } else if b == 34 {
            inStr = true
        } else if isJsonStructural(b) {
            structural +%= 1
            posHash = (posHash *% 31) +% (i as u64) +% (b as u64)
        }
    }
    (structural << 32) ^ (strings << 16) ^ (posHash & 0xFFFF_FFFF)
}

fun fnv1a64(_ buf: Span<u8>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    var h: u64 = 0xCBF2_9CE4_8422_2325 ^ salt
    for i in 0..buf.count {
        h = (h ^ (buf[i] as u64)) *% 0x0000_0100_0000_01B3
    }
    h
}

fun queryTimestamps(_ ts: Span<u64>, _ queries: Span<u64>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = ts.count
    var acc: u64 = salt
    for qi in 0..queries.count {
        let target: u64 = queries[qi]
        var lo: usize = 0
        var hi: usize = n
        for lo < hi limit 32 {
            let mid: usize = lo +% ((hi -% lo) >> 1)
            if ts[mid] < target { lo = mid +% 1 } else { hi = mid }
        }
        acc = (acc *% 131) +% lo +% (lo < n ? ts[lo] : 0)
    }
    acc
}

@inline(always)
fun putVarint(buf: inout Span<u8>, at pos: usize, _ v0: u64) -> usize
spec { effects no_alloc, no_recursion } {
    var p: usize = pos
    var v: u64 = v0
    for _ in 0..10 {
        if v < 0x80 {
            if p < buf.count {
                buf[p] = v as u8
                p +%= 1
            }
            break
        }
        if p < buf.count {
            buf[p] = ((v & 0x7F) | 0x80) as u8
            p +%= 1
        }
        v >>= 7
    }
    p
}

@inline(always)
fun readVarint(_ buf: Span<u8>, at pos: usize, end: usize, outVal: inout Span<u64>) -> usize
spec { effects no_alloc, no_recursion } {
    var p: usize = pos
    var v: u64 = 0
    var sh: u64 = 0
    for _ in 0..10 {
        if p >= end { break }
        let b: u8 = buf[p]
        p +%= 1
        v |= ((b & 0x7F) as u64) << sh
        if (b & 0x80) == 0 { break }
        sh +%= 7
    }
    outVal[0] = v
    p
}

fun benchProtoWire(wire: inout Span<u8>, count: usize) -> u64
spec { effects no_alloc, no_recursion } {
    var p: usize = 0
    var seed: u64 = 0x517C_C1B7_2722_0A95
    for _ in 0..count {
        let id: u64 = splitmix64(&seed) & 0x0FFF_FFFF
        let delta: i64 = ((splitmix64(&seed) & 0xFFFF_FFFF) as i64) -% 0x7FFF_FFFF
        let ts: u64 = splitmix64(&seed)
        let zz: u64 = ((delta as u64) << 1) ^ ((delta >> 63) as u64)
        if p < wire.count {
            wire[p] = 0x08
            p +%= 1
        }
        p = putVarint(&wire, at: p, id)
        if p < wire.count {
            wire[p] = 0x10
            p +%= 1
        }
        p = putVarint(&wire, at: p, zz)
        if p +% 9 <= wire.count {
            wire[p] = 0x19
            p +%= 1
            for k in 0..8 { wire[p +% k] = ((ts >> ((k *% 8) as u64)) & 0xFF) as u8 }
            p +%= 8
        }
    }
    var r: usize = 0
    var acc = p as u64
    var val = Span<u64>(stack: 1)
    for r < p limit 2_000_000 {
        let tag: u8 = wire[r]
        r +%= 1
        if tag == 0x08 {
            r = readVarint(wire, at: r, end: p, &val)
            acc = (acc *% 131) +% val[0]
        } else if tag == 0x10 {
            r = readVarint(wire, at: r, end: p, &val)
            let d: u64 = (val[0] >> 1) ^ (0 -% (val[0] & 1))
            acc ^= d
        } else if tag == 0x19 && r +% 8 <= p {
            var v64: u64 = 0
            for k in 0..8 { v64 |= (wire[r +% k] as u64) << ((k *% 8) as u64) }
            r +%= 8
            acc +%= v64
        } else {
            break
        }
    }
    acc
}

fun radixPass(_ src: Span<u64>, dst: inout Span<u64>, shift: u64, counts: inout Span<u32>)
spec { effects no_alloc, no_recursion } {
    for b in 0..256 { counts[b] = 0 }
    let n: usize = src.count
    for i in 0..n {
        let bucket = ((src[i] >> shift) & 0xFF) as usize
        counts[bucket] +%= 1
    }
    var sum: u32 = 0
    for b in 0..256 {
        let c: u32 = counts[b]
        counts[b] = sum
        sum +%= c
    }
    for i in 0..n {
        let v: u64 = src[i]
        let bucket = ((v >> shift) & 0xFF) as usize
        let idx = counts[bucket] as usize
        counts[bucket] = (idx +% 1) as u32
        if idx < dst.count { dst[idx] = v }
    }
}

fun benchRadixSort(a: inout Span<u64>, b: inout Span<u64>) -> u64
spec { effects no_alloc, no_recursion } {
    var counts = Span<u32>(stack: 256)
    for pass in 0..4 {
        let sh0 = (pass *% 16) as u64
        radixPass(a, &b, shift: sh0, &counts)
        radixPass(b, &a, shift: sh0 +% 8, &counts)
    }
    var acc: u64 = 0
    var sortedOk: u64 = 1
    for i in 0..a.count {
        if i > 0 && a[i -% 1] > a[i] { sortedOk = 0 }
        acc = (acc *% 31) ^ a[i]
    }
    acc ^ sortedOk
}

fun benchMatmul(_ a: Span<f64>, _ b: Span<f64>, c: inout Span<f64>, n: usize, reps: usize) -> u64
spec { effects no_alloc, no_recursion } {
    var acc: u64 = 0
    for rep in 0..reps {
        for idx in 0..(n *% n) { c[idx] = 0.0 }
        for i in 0..n {
            let rowOff: usize = i *% n
            for k in 0..n {
                let aik: f64 = a[rowOff +% k]
                let bOff: usize = k *% n
                for j in 0..n {
                    c[rowOff +% j] = c[rowOff +% j] + aik * b[bOff +% j]
                }
            }
        }
        var sum: u64 = 0
        for idx in 0..(n *% n) { sum +%= c[idx] as u64 }
        acc = (acc *% 131) +% sum +% rep
    }
    acc
}

@inline(always)
fun chachaQuarter(s: inout Span<u32>, a: usize, b: usize, c: usize, d: usize)
spec { effects no_alloc, no_recursion } {
    s[a] +%= s[b]
    s[d] = rotl32(s[d] ^ s[a], 16)
    s[c] +%= s[d]
    s[b] = rotl32(s[b] ^ s[c], 12)
    s[a] +%= s[b]
    s[d] = rotl32(s[d] ^ s[a], 8)
    s[c] +%= s[d]
    s[b] = rotl32(s[b] ^ s[c], 7)
}

@inline(always)
fun loadU32LE(_ buf: Span<u8>, at off: usize) -> u32
spec { effects no_alloc, no_recursion } {
    (buf[off] as u32) | ((buf[off +% 1] as u32) << 8) | ((buf[off +% 2] as u32) << 16) | ((buf[off +% 3] as u32) << 24)
}

@inline(always)
fun storeU32LE(buf: inout Span<u8>, at off: usize, _ v: u32)
spec { effects no_alloc, no_recursion } {
    buf[off] = (v & 0xFF) as u8
    buf[off +% 1] = ((v >> 8) & 0xFF) as u8
    buf[off +% 2] = ((v >> 16) & 0xFF) as u8
    buf[off +% 3] = ((v >> 24) & 0xFF) as u8
}

fun benchChacha20(buf: inout Span<u8>) -> u64
spec { effects no_alloc, no_recursion } {
    var initSt = Span<u32>(stack: 16)
    initSt[0] = 0x6170_7865
    initSt[1] = 0x3320_646E
    initSt[2] = 0x7962_2D32
    initSt[3] = 0x6B20_6574
    for i in 0..8 { initSt[4 +% i] = 0x0302_0100 +% ((i as u32) *% 0x0404_0404) }
    initSt[12] = 1
    initSt[13] = 0x0900_0000
    initSt[14] = 0x4A00_0000
    initSt[15] = 0x0000_0000
    var st = Span<u32>(stack: 16)
    let blocks: usize = buf.count / 64
    for blk in 0..blocks {
        for i in 0..16 { st[i] = initSt[i] }
        st[12] = (blk +% 1) as u32
        for _ in 0..10 {
            chachaQuarter(&st, 0, 4, 8, 12)
            chachaQuarter(&st, 1, 5, 9, 13)
            chachaQuarter(&st, 2, 6, 10, 14)
            chachaQuarter(&st, 3, 7, 11, 15)
            chachaQuarter(&st, 0, 5, 10, 15)
            chachaQuarter(&st, 1, 6, 11, 12)
            chachaQuarter(&st, 2, 7, 8, 13)
            chachaQuarter(&st, 3, 4, 9, 14)
        }
        let base: usize = blk *% 64
        for w in 0..16 {
            let ks: u32 = st[w] +% (w == 12 ? ((blk +% 1) as u32) : initSt[w])
            let off: usize = base +% (w *% 4)
            storeU32LE(&buf, at: off, loadU32LE(buf, at: off) ^ ks)
        }
    }
    var h: u64 = 0xCBF2_9CE4_8422_2325
    var i: usize = 0
    for i < buf.count limit 262_144 {
        h = (h ^ (buf[i] as u64)) *% 0x0000_0100_0000_01B3
        i +%= 64
    }
    h
}

fun fillLogBuffer(buf: inout Span<u8>) {
    let okLine: Span<u8> = b"2026-04-12T10:15:30Z GET /api/v1/orders/98412 200 1421\n"
    let errLine: Span<u8> = b"2026-04-12T10:15:31Z POST /api/v1/checkout 503 88420\n"
    let n: usize = buf.count
    var pos: usize = 0
    var row: u64 = 0
    for pos < n limit 1_000_000 {
        let isErr: bool = (row & 7) == 5
        let ln: usize = isErr ? errLine.count : okLine.count
        for k in 0..ln {
            if pos >= n { break }
            buf[pos] = isErr ? errLine[k] : okLine[k]
            pos +%= 1
        }
        row +%= 1
    }
}

fun fillJsonBuffer(buf: inout Span<u8>) {
    let rec: Span<u8> = b"{\"id\":48219,\"service\":\"edge-gw\",\"msg\":\"ok \\\"quoted\\\" path\",\"lat_us\":312,\"tags\":[\"prod\",\"eu\"]},"
    let n: usize = buf.count
    var pos: usize = 0
    for pos < n limit 300_000 {
        for k in 0..rec.count {
            if pos >= n { break }
            buf[pos] = rec[k]
            pos +%= 1
        }
    }
}

fun printRow(_ name: Span<u8>, ns: u64, chk: u64)
spec { effects io.stdio } {
    IO.print(b"WORKLOAD=")
    IO.print(name)
    IO.print(b" NS=")
    IO.printU64(ns)
    IO.print(b" CHK=")
    IO.printlnU64(chk)
}

fun initNumericInputs(
    ts: inout Span<u64>, queries: inout Span<u64>, sortA: inout Span<u64>,
    matA: inout Span<f64>, matB: inout Span<f64>, ccBuf: inout Span<u8>
) {
    var seed: u64 = 0x243F_6A88_85A3_08D3
    var curTs: u64 = 1_700_000_000
    for i in 0..SuiteCfg.tsCount {
        curTs +%= (splitmix64(&seed) & 255) +% 1
        ts[i] = curTs
    }
    let spanTs: u64 = curTs -% 1_700_000_000 +% 64
    for i in 0..SuiteCfg.queryCount {
        queries[i] = 1_700_000_000 +% (splitmix64(&seed) % spanTs)
    }
    for i in 0..SuiteCfg.sortCount { sortA[i] = splitmix64(&seed) }
    for i in 0..SuiteCfg.matN {
        for j in 0..SuiteCfg.matN {
            matA[i *% SuiteCfg.matN +% j] = ((i *% 7 +% j *% 13) & 7) as f64
            matB[i *% SuiteCfg.matN +% j] = ((i *% 11 +% j *% 5 +% 3) & 7) as f64
        }
    }
    for i in 0..SuiteCfg.chachaBytes { ccBuf[i] = ((i *% 37 +% 11) & 0xFF) as u8 }
}

fun main() -> i32
spec { effects io.stdio } {
    var logBuf = Span<u8>(heap: SuiteCfg.logBytes)
    fillLogBuffer(&logBuf)
    var jsonBuf = Span<u8>(heap: SuiteCfg.jsonBytes)
    fillJsonBuffer(&jsonBuf)
    var ts = Span<u64>(heap: SuiteCfg.tsCount)
    var queries = Span<u64>(heap: SuiteCfg.queryCount)
    var wire = Span<u8>(heap: 16_777_216)
    var sortA = Span<u64>(heap: SuiteCfg.sortCount)
    var sortB = Span<u64>(heap: SuiteCfg.sortCount)
    let matCells: usize = SuiteCfg.matN *% SuiteCfg.matN
    var matA = Span<f64>(heap: matCells)
    var matB = Span<f64>(heap: matCells)
    var matC = Span<f64>(heap: matCells)
    var ccBuf = Span<u8>(heap: SuiteCfg.chachaBytes)
    initNumericInputs(&ts, &queries, &sortA, &matA, &matB, &ccBuf)

    var totalNs: u64 = 0
    var t0: u64 = BenchClock.nowNanoseconds()
    let c1: u64 = scanLogs(logBuf, salt: 0)
    var dt: u64 = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    printRow("LOG", ns: dt, chk: c1)

    t0 = BenchClock.nowNanoseconds()
    let c2: u64 = scanJson(jsonBuf, salt: 0)
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    printRow("JSON", ns: dt, chk: c2)

    t0 = BenchClock.nowNanoseconds()
    let c3: u64 = fnv1a64(logBuf, salt: 0)
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    printRow("HASH", ns: dt, chk: c3)

    t0 = BenchClock.nowNanoseconds()
    let c4: u64 = queryTimestamps(ts, queries, salt: 0)
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    printRow("BSEARCH", ns: dt, chk: c4)

    t0 = BenchClock.nowNanoseconds()
    let c5: u64 = benchProtoWire(&wire, count: SuiteCfg.protoCount)
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    printRow("PROTO", ns: dt, chk: c5)

    t0 = BenchClock.nowNanoseconds()
    let c6: u64 = benchRadixSort(&sortA, &sortB)
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    printRow("SORT", ns: dt, chk: c6)

    t0 = BenchClock.nowNanoseconds()
    let c7: u64 = benchMatmul(matA, matB, &matC, n: SuiteCfg.matN, reps: SuiteCfg.matReps)
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    printRow("MATMUL", ns: dt, chk: c7)

    t0 = BenchClock.nowNanoseconds()
    let c8: u64 = benchChacha20(&ccBuf)
    dt = BenchClock.nowNanoseconds() -% t0
    totalNs +%= dt
    printRow("CHACHA", ns: dt, chk: c8)

    IO.print("TOTAL_NS=")
    IO.printlnU64(totalNs)
    0
}

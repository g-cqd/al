/// Cross-language real-world systems benchmark suite in `al` (`proven mod`).
///
/// Benchmarks 4 real-world systems kernels (HTTP log triage, JSON structural scan,
/// streaming FNV-1a digest, time-series binary search) using 100% safe `Span<T>` loops
/// and `BenchClock.nowNanoseconds()`, emitting exact bit-for-bit parity checksums.
proven mod benchmarks.cross_lang.bench

use al.std.bench.clock
use al.std.io.stdio

pub struct BenchConfig {
    pub static let logBytes: usize = 33_554_432
    pub static let jsonBytes: usize = 16_777_216
    pub static let tsCount: usize = 262_144
    pub static let queryCount: usize = 2_000_000
}

fun splitmix64(_ state: inout u64) -> u64
spec { effects no_alloc, no_recursion } {
    state +%= 0x9E37_79B9_7F4A_7C15
    var z: u64 = state
    z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
    z ^ (z >> 31)
}

fun isAsciiDigit(_ b: u8) -> bool
spec { effects no_alloc, no_recursion } {
    b >= 48 && b <= 57
}

fun isJsonStructural(_ b: u8) -> bool
spec { effects no_alloc, no_recursion } {
    b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44
}

/// Workload 1: HTTP access-log ingestion & 5xx error triage over a 32 MiB buffer.
pub fun scanLogs(_ buf: Span<u8>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = buf.count
    var lines: u64 = 0
    var err5xx: u64 = 0
    var acc: u64 = salt
    for i in 0..n {
        let b: u8 = buf[i]
        if b == 10 {
            lines +%= 1
            acc +%= i as u64
        } else if b == 53 && i > 0 && i +% 2 < n && buf[i -% 1] == 32 {
            if isAsciiDigit(buf[i +% 1]) && isAsciiDigit(buf[i +% 2]) {
                err5xx +%= 1
                acc ^= i as u64
            }
        }
    }
    (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFF_FFFF)
}

/// Workload 2: API-gateway JSON Stage-1 stateful structural byte classifier (16 MiB).
pub fun scanJson(_ buf: Span<u8>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = buf.count
    var inStr: bool = false
    var esc: bool = false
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

/// Workload 3: Streaming FNV-1a 64-bit content-addressed integrity digest (32 MiB).
pub fun fnv1a64(_ buf: Span<u8>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = buf.count
    var h: u64 = 0xCBF2_9CE4_8422_2325 ^ salt
    for i in 0..n {
        h = (h ^ (buf[i] as u64)) *% 0x0000_0100_0000_01B3
    }
    h
}

/// Workload 4: Time-series sorted index binary search + branchless window clamp (2M queries).
pub fun queryTimestamps(_ ts: Span<u64>, _ queries: Span<u64>, salt: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = ts.count
    let qn: usize = queries.count
    if n == 0 {
        return 0
    }
    var acc: u64 = salt
    for q in 0..qn {
        let target: u64 = queries[q]
        var lo: usize = 0
        var hi: usize = n
        while lo < hi limit 64 {
            let mid: usize = lo +% ((hi -% lo) >> 1)
            if ts[mid] < target {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        let idx: usize = lo < n ? lo : n -% 1
        acc = (acc *% 1_315_423_911) ^ (ts[idx] -% target)
    }
    acc
}

fun median7(_ samples: inout Span<u64>) -> u64
spec {
    effects no_alloc, no_recursion
    requires samples.count >= 7
} {
    for i in 1..7 {
        let key: u64 = samples[i]
        var j: usize = i
        while j > 0 && samples[j -% 1] > key limit 7 {
            samples[j] = samples[j -% 1]
            j -%= 1
        }
        samples[j] = key
    }
    samples[3]
}

fun fillLogs(_ buf: inout Span<u8>) {
    let tmpl: Span<u8> = "GET /api/v1/items/000000000000 HTTP/1.1 200 0000000000000001420\n"
    let rows: usize = buf.count >> 6
    for r in 0..rows {
        let base: usize = r << 6
        for k in 0..64 {
            buf[base +% k] = tmpl[k]
        }
        if (r % 17) == 0 {
            buf[base +% 40] = 53
            buf[base +% 41] = 48
            buf[base +% 42] = 51
        }
        buf[base +% 29] = (48 +% (r & 7)) as u8
    }
}

fun fillJson(_ buf: inout Span<u8>) {
    let tmpl: Span<u8> = #"{"id":100001,"ok":true,"msg":"hi \"ok\"!","n":[1,2,3,4,5,6,7]}, "#
    let rows: usize = buf.count >> 6
    for r in 0..rows {
        let base: usize = r << 6
        for k in 0..63 {
            buf[base +% k] = tmpl[k]
        }
        buf[base +% 63] = 10
        buf[base +% 11] = (48 +% (r & 7)) as u8
    }
}

fun fillTimeSeries(_ ts: inout Span<u64>, _ queries: inout Span<u64>) {
    var st: u64 = 0x1234_5678_9ABC_DEF0
    ts[0] = 1_700_000_000_000
    for i in 1..ts.count {
        let step: u64 = 10 +% (splitmix64(&st) & 127)
        ts[i] = ts[i -% 1] +% step
    }
    let minT: u64 = ts[0]
    let span: u64 = (ts[ts.count -% 1] -% minT) +% 1
    for q in 0..queries.count {
        queries[q] = minT +% (splitmix64(&st) % span)
    }
}

fun runBenchLogs(_ buf: Span<u8>)
spec { effects io.stdio } {
    var chk: u64 = scanLogs(buf, salt: 99)
    var samples = Span<u64>(stack: 7)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        chk ^= scanLogs(buf, salt: r as u64)
        let t1: u64 = BenchClock.nowNanoseconds()
        samples[r] = t1 -% t0
    }
    IO.println("LOG_NS=\(median7(&samples)) LOG_CHK=\(chk)")
}

fun runBenchJson(_ buf: Span<u8>)
spec { effects io.stdio } {
    var chk: u64 = scanJson(buf, salt: 99)
    var samples = Span<u64>(stack: 7)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        chk ^= scanJson(buf, salt: r as u64)
        let t1: u64 = BenchClock.nowNanoseconds()
        samples[r] = t1 -% t0
    }
    IO.println("JSON_NS=\(median7(&samples)) JSON_CHK=\(chk)")
}

fun runBenchHash(_ buf: Span<u8>)
spec { effects io.stdio } {
    var chk: u64 = fnv1a64(buf, salt: 99)
    var samples = Span<u64>(stack: 7)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        chk ^= fnv1a64(buf, salt: r as u64)
        let t1: u64 = BenchClock.nowNanoseconds()
        samples[r] = t1 -% t0
    }
    IO.println("HASH_NS=\(median7(&samples)) HASH_CHK=\(chk)")
}

fun runBenchTs(_ ts: Span<u64>, _ queries: Span<u64>)
spec { effects io.stdio } {
    var chk: u64 = queryTimestamps(ts, queries, salt: 99)
    var samples = Span<u64>(stack: 7)
    for r in 0..7 {
        let t0: u64 = BenchClock.nowNanoseconds()
        chk ^= queryTimestamps(ts, queries, salt: r as u64)
        let t1: u64 = BenchClock.nowNanoseconds()
        samples[r] = t1 -% t0
    }
    IO.println("TS_NS=\(median7(&samples)) TS_CHK=\(chk)")
}

pub fun main() -> i32
spec { effects io.stdio, unsafe } {
    let logPtr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: BenchConfig.logBytes as u64) }
    let jsonPtr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: BenchConfig.jsonBytes as u64) }
    let tsPtr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (BenchConfig.tsCount *% 8) as u64) }
    let qPtr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (BenchConfig.queryCount *% 8) as u64) }
    if logPtr == 0 || jsonPtr == 0 || tsPtr == 0 || qPtr == 0 {
        return 1
    }
    defer {
        unsafe { UnsafeRawBuffer.free(logPtr) }
        unsafe { UnsafeRawBuffer.free(jsonPtr) }
        unsafe { UnsafeRawBuffer.free(tsPtr) }
        unsafe { UnsafeRawBuffer.free(qPtr) }
    }
    var logBuf: Span<u8> = unsafe {
        UnsafeRawBuffer.makeSpan<u8>(UnsafeRawBuffer.u64ToPointer(logPtr), BenchConfig.logBytes)
    }
    var jsonBuf: Span<u8> = unsafe {
        UnsafeRawBuffer.makeSpan<u8>(UnsafeRawBuffer.u64ToPointer(jsonPtr), BenchConfig.jsonBytes)
    }
    var tsBuf: Span<u64> = unsafe {
        UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(tsPtr), BenchConfig.tsCount)
    }
    var qBuf: Span<u64> = unsafe {
        UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(qPtr), BenchConfig.queryCount)
    }
    fillLogs(&logBuf)
    fillJson(&jsonBuf)
    fillTimeSeries(&tsBuf, &qBuf)
    runBenchLogs(logBuf)
    runBenchJson(jsonBuf)
    runBenchHash(logBuf)
    runBenchTs(tsBuf, qBuf)
    0
}

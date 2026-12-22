import Foundation

let LOG_BYTES = 33_554_432
let JSON_BYTES = 16_777_216
let TS_COUNT = 262_144
let QUERY_COUNT = 2_000_000

@inline(__always)
func nowNs() -> UInt64 {
    var ts = timespec()
    #if os(macOS) || os(iOS)
    clock_gettime(CLOCK_UPTIME_RAW, &ts)
    #else
    clock_gettime(CLOCK_MONOTONIC, &ts)
    #endif
    return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}

@inline(__always)
func splitmix64(_ state: inout UInt64) -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
}

@inline(never)
func scanLogs(_ buf: [UInt8], _ salt: UInt64) -> UInt64 {
    buf.withUnsafeBufferPointer { ptr in
        let n = ptr.count
        var lines: UInt64 = 0
        var err5xx: UInt64 = 0
        var acc: UInt64 = salt
        var i = 0
        while i < n {
            let b = ptr[i]
            if b == 10 {
                lines &+= 1
                acc &+= UInt64(i)
            } else if b == 53 && i > 0 && i &+ 2 < n && ptr[i &- 1] == 32 {
                let d1 = ptr[i &+ 1]
                let d2 = ptr[i &+ 2]
                if d1 >= 48 && d1 <= 57 && d2 >= 48 && d2 <= 57 {
                    err5xx &+= 1
                    acc ^= UInt64(i)
                }
            }
            i &+= 1
        }
        return (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFF_FFFF)
    }
}

@inline(never)
func scanJson(_ buf: [UInt8], _ salt: UInt64) -> UInt64 {
    buf.withUnsafeBufferPointer { ptr in
        let n = ptr.count
        var inStr = false
        var esc = false
        var structural: UInt64 = 0
        var strings: UInt64 = 0
        var posHash: UInt64 = salt
        var i = 0
        while i < n {
            let b = ptr[i]
            if inStr {
                if esc {
                    esc = false
                } else if b == 92 {
                    esc = true
                } else if b == 34 {
                    inStr = false
                    strings &+= 1
                }
            } else if b == 34 {
                inStr = true
            } else if b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44 {
                structural &+= 1
                posHash = (posHash &* 31) &+ UInt64(i) &+ UInt64(b)
            }
            i &+= 1
        }
        return (structural << 32) ^ (strings << 16) ^ (posHash & 0xFFFF_FFFF)
    }
}

@inline(never)
func fnv1a64(_ buf: [UInt8], _ salt: UInt64) -> UInt64 {
    buf.withUnsafeBufferPointer { ptr in
        let n = ptr.count
        var h: UInt64 = 0xCBF2_9CE4_8422_2325 ^ salt
        var i = 0
        while i < n {
            h = (h ^ UInt64(ptr[i])) &* 0x0000_0100_0000_01B3
            i &+= 1
        }
        return h
    }
}

@inline(never)
func queryTimestamps(_ ts: [UInt64], _ queries: [UInt64], _ salt: UInt64) -> UInt64 {
    ts.withUnsafeBufferPointer { tp in
        queries.withUnsafeBufferPointer { qp in
            let n = tp.count
            let qn = qp.count
            var acc: UInt64 = salt
            var q = 0
            while q < qn {
                let target = qp[q]
                var lo = 0
                var hi = n
                while lo < hi {
                    let mid = lo &+ ((hi &- lo) >> 1)
                    if tp[mid] < target {
                        lo = mid &+ 1
                    } else {
                        hi = mid
                    }
                }
                let idx = lo < n ? lo : n &- 1
                acc = (acc &* 1_315_423_911) ^ (tp[idx] &- target)
                q &+= 1
            }
            return acc
        }
    }
}

func runBench(_ prefix: String, _ fn: (UInt64) -> UInt64) {
    var chk = fn(99)
    var samples = [UInt64](repeating: 0, count: 7)
    for r in 0..<7 {
        let t0 = nowNs()
        chk ^= fn(UInt64(r))
        samples[r] = nowNs() &- t0
    }
    samples.sort()
    print("\(prefix)_NS=\(samples[3]) \(prefix)_CHK=\(chk)")
}

let logTmpl = Array("GET /api/v1/items/000000000000 HTTP/1.1 200 0000000000000001420\n".utf8)
var logBuf = [UInt8](repeating: 0, count: LOG_BYTES)
for r in 0..<(LOG_BYTES >> 6) {
    let base = r << 6
    for k in 0..<64 { logBuf[base + k] = logTmpl[k] }
    if r % 17 == 0 {
        logBuf[base + 40] = 53
        logBuf[base + 41] = 48
        logBuf[base + 42] = 51
    }
    logBuf[base + 29] = UInt8(48 + (r & 7))
}

let jsonTmpl = Array("{\"id\":100001,\"ok\":true,\"msg\":\"hi \\\"ok\\\"!\",\"n\":[1,2,3,4,5,6,7]},\n".utf8)
var jsonBuf = [UInt8](repeating: 0, count: JSON_BYTES)
for r in 0..<(JSON_BYTES >> 6) {
    let base = r << 6
    for k in 0..<64 { jsonBuf[base + k] = jsonTmpl[k] }
    jsonBuf[base + 11] = UInt8(48 + (r & 7))
}

var ts = [UInt64](repeating: 0, count: TS_COUNT)
var queries = [UInt64](repeating: 0, count: QUERY_COUNT)
var st: UInt64 = 0x1234_5678_9ABC_DEF0
ts[0] = 1_700_000_000_000
for i in 1..<TS_COUNT {
    ts[i] = ts[i - 1] + 10 + (splitmix64(&st) & 127)
}
let minT = ts[0]
let span = (ts[TS_COUNT - 1] - minT) + 1
for q in 0..<QUERY_COUNT {
    queries[q] = minT + (splitmix64(&st) % span)
}

runBench("LOG")  { scanLogs(logBuf, $0) }
runBench("JSON") { scanJson(jsonBuf, $0) }
runBench("HASH") { fnv1a64(logBuf, $0) }
runBench("TS")   { queryTimestamps(ts, queries, $0) }

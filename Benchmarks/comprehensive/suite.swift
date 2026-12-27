import Foundation

let LOG_BYTES = 33_554_432
let JSON_BYTES = 16_777_216
let TS_COUNT = 262_144
let QUERY_COUNT = 2_000_000
let PROTO_COUNT = 500_000
let SORT_COUNT = 500_000
let MAT_N = 160
let MAT_REPS = 8
let CHACHA_BYTES = 16_777_216

@inline(__always)
func nowNs() -> UInt64 {
    var ts = timespec()
    #if os(Linux)
    clock_gettime(CLOCK_MONOTONIC, &ts)
    #else
    clock_gettime(CLOCK_UPTIME_RAW, &ts)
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

@inline(__always)
func rotl32(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 &- n)) }

@inline(never)
func scanLogs(_ buf: [UInt8], salt: UInt64) -> UInt64 {
    let n = buf.count
    var lines: UInt64 = 0, err5xx: UInt64 = 0, acc: UInt64 = salt
    buf.withUnsafeBufferPointer { p in
        for i in 0..<n {
            let b = p[i]
            if b == 10 {
                lines &+= 1; acc &+= UInt64(i)
            } else if b == 53 && i > 0 && i + 2 < n && p[i - 1] == 32 {
                let d1 = p[i + 1], d2 = p[i + 2]
                if d1 >= 48 && d1 <= 57 && d2 >= 48 && d2 <= 57 {
                    err5xx &+= 1; acc ^= UInt64(i)
                }
            }
        }
    }
    return (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFF_FFFF)
}

@inline(never)
func scanJson(_ buf: [UInt8], salt: UInt64) -> UInt64 {
    var inStr = false, esc = false
    var structural: UInt64 = 0, strings: UInt64 = 0, posHash: UInt64 = salt
    buf.withUnsafeBufferPointer { p in
        for i in 0..<p.count {
            let b = p[i]
            if inStr {
                if esc { esc = false }
                else if b == 92 { esc = true }
                else if b == 34 { inStr = false; strings &+= 1 }
            } else if b == 34 {
                inStr = true
            } else if b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44 {
                structural &+= 1
                posHash = posHash &* 31 &+ UInt64(i) &+ UInt64(b)
            }
        }
    }
    return (structural << 32) ^ (strings << 16) ^ (posHash & 0xFFFF_FFFF)
}

@inline(never)
func fnv1a64(_ buf: [UInt8], salt: UInt64) -> UInt64 {
    var h: UInt64 = 0xCBF2_9CE4_8422_2325 ^ salt
    buf.withUnsafeBufferPointer { p in
        for i in 0..<p.count { h = (h ^ UInt64(p[i])) &* 0x0000_0100_0000_01B3 }
    }
    return h
}

@inline(never)
func queryTimestamps(_ ts: [UInt64], _ queries: [UInt64], salt: UInt64) -> UInt64 {
    let n = ts.count
    var acc = salt
    ts.withUnsafeBufferPointer { tp in
        queries.withUnsafeBufferPointer { qp in
            for qi in 0..<qp.count {
                let target = qp[qi]
                var lo = 0, hi = n
                while lo < hi {
                    let mid = lo + ((hi - lo) >> 1)
                    if tp[mid] < target { lo = mid + 1 } else { hi = mid }
                }
                acc = acc &* 131 &+ UInt64(lo) &+ (lo < n ? tp[lo] : 0)
            }
        }
    }
    return acc
}

@inline(__always)
func putVarint(_ p: UnsafeMutableBufferPointer<UInt8>, _ pos0: Int, _ v0: UInt64) -> Int {
    var pos = pos0, v = v0
    for _ in 0..<10 {
        if v < 0x80 {
            if pos < p.count { p[pos] = UInt8(truncatingIfNeeded: v); pos += 1 }
            break
        }
        if pos < p.count { p[pos] = UInt8(truncatingIfNeeded: (v & 0x7F) | 0x80); pos += 1 }
        v >>= 7
    }
    return pos
}

@inline(never)
func benchProtoWire(_ wire: inout [UInt8], count: Int) -> UInt64 {
    return wire.withUnsafeMutableBufferPointer { w in
        var p = 0
        var seed: UInt64 = 0x517C_C1B7_2722_0A95
        for _ in 0..<count {
            let id = splitmix64(&seed) & 0x0FFF_FFFF
            let delta = Int64(bitPattern: splitmix64(&seed) & 0xFFFF_FFFF) &- 0x7FFF_FFFF
            let ts = splitmix64(&seed)
            let zz = (UInt64(bitPattern: delta) << 1) ^ UInt64(bitPattern: delta >> 63)
            if p < w.count { w[p] = 0x08; p += 1 }
            p = putVarint(w, p, id)
            if p < w.count { w[p] = 0x10; p += 1 }
            p = putVarint(w, p, zz)
            if p + 9 <= w.count {
                w[p] = 0x19; p += 1
                for k in 0..<8 { w[p + k] = UInt8(truncatingIfNeeded: ts >> (k * 8)) }
                p += 8
            }
        }
        var r = 0, acc = UInt64(p)
        while r < p {
            let tag = w[r]; r += 1
            if tag == 0x08 || tag == 0x10 {
                var v: UInt64 = 0, sh: UInt64 = 0
                for _ in 0..<10 {
                    if r >= p { break }
                    let b = w[r]; r += 1
                    v |= UInt64(b & 0x7F) << sh
                    if (b & 0x80) == 0 { break }
                    sh += 7
                }
                if tag == 0x08 { acc = acc &* 131 &+ v }
                else { acc ^= (v >> 1) ^ (0 &- (v & 1)) }
            } else if tag == 0x19 && r + 8 <= p {
                var v64: UInt64 = 0
                for k in 0..<8 { v64 |= UInt64(w[r + k]) << (k * 8) }
                r += 8; acc &+= v64
            } else { break }
        }
        return acc
    }
}

func radixPass(_ src: UnsafeBufferPointer<UInt64>, _ dst: UnsafeMutableBufferPointer<UInt64>, _ shift: UInt64, _ counts: inout [UInt32]) {
    counts.withUnsafeMutableBufferPointer { cp in
        for b in 0..<256 { cp[b] = 0 }
        for i in 0..<src.count { cp[Int((src[i] >> shift) & 0xFF)] &+= 1 }
        var sum: UInt32 = 0
        for b in 0..<256 { let c = cp[b]; cp[b] = sum; sum &+= c }
        for i in 0..<src.count {
            let v = src[i]
            let b = Int((v >> shift) & 0xFF)
            let idx = Int(cp[b])
            cp[b] = UInt32(idx + 1)
            dst[idx] = v
        }
    }
}

@inline(never)
func benchRadixSort(_ a: inout [UInt64], _ b: inout [UInt64]) -> UInt64 {
    var counts = [UInt32](repeating: 0, count: 256)
    a.withUnsafeMutableBufferPointer { ap in
        b.withUnsafeMutableBufferPointer { bp in
            for pass in 0..<4 {
                let sh0 = UInt64(pass * 16)
                radixPass(UnsafeBufferPointer(ap), bp, sh0, &counts)
                radixPass(UnsafeBufferPointer(bp), ap, sh0 + 8, &counts)
            }
        }
    }
    var acc: UInt64 = 0, ok: UInt64 = 1
    for i in 0..<a.count {
        if i > 0 && a[i - 1] > a[i] { ok = 0 }
        acc = (acc &* 31) ^ a[i]
    }
    return acc ^ ok
}

@inline(never)
func benchMatmul(_ a: [Double], _ b: [Double], _ c: inout [Double], n: Int, reps: Int) -> UInt64 {
    var acc: UInt64 = 0
    a.withUnsafeBufferPointer { ap in
        b.withUnsafeBufferPointer { bp in
            c.withUnsafeMutableBufferPointer { cp in
                for rep in 0..<reps {
                    for idx in 0..<(n * n) { cp[idx] = 0.0 }
                    for i in 0..<n {
                        let row = i * n
                        for k in 0..<n {
                            let aik = ap[row + k]
                            let boff = k * n
                            for j in 0..<n { cp[row + j] += aik * bp[boff + j] }
                        }
                    }
                    var sum: UInt64 = 0
                    for idx in 0..<(n * n) { sum &+= UInt64(cp[idx]) }
                    acc = acc &* 131 &+ sum &+ UInt64(rep)
                }
            }
        }
    }
    return acc
}

@inline(__always)
func qr(_ s: UnsafeMutablePointer<UInt32>, _ a: Int, _ b: Int, _ c: Int, _ d: Int) {
    s[a] &+= s[b]; s[d] = rotl32(s[d] ^ s[a], 16)
    s[c] &+= s[d]; s[b] = rotl32(s[b] ^ s[c], 12)
    s[a] &+= s[b]; s[d] = rotl32(s[d] ^ s[a], 8)
    s[c] &+= s[d]; s[b] = rotl32(s[b] ^ s[c], 7)
}

@inline(never)
func benchChacha20(_ buf: inout [UInt8]) -> UInt64 {
    var initSt: [UInt32] = [0x6170_7865, 0x3320_646E, 0x7962_2D32, 0x6B20_6574,
        0, 0, 0, 0, 0, 0, 0, 0, 1, 0x0900_0000, 0x4A00_0000, 0]
    for i in 0..<8 { initSt[4 + i] = 0x0302_0100 &+ UInt32(i) &* 0x0404_0404 }
    var st = [UInt32](repeating: 0, count: 16)
    return buf.withUnsafeMutableBufferPointer { bp in
        let blocks = bp.count / 64
        st.withUnsafeMutableBufferPointer { sp in
            let spBase = sp.baseAddress!
            initSt.withUnsafeBufferPointer { ip in
                for blk in 0..<blocks {
                    for i in 0..<16 { spBase[i] = ip[i] }
                    spBase[12] = UInt32(blk + 1)
                    for _ in 0..<10 {
                        qr(spBase, 0, 4, 8, 12); qr(spBase, 1, 5, 9, 13); qr(spBase, 2, 6, 10, 14); qr(spBase, 3, 7, 11, 15)
                        qr(spBase, 0, 5, 10, 15); qr(spBase, 1, 6, 11, 12); qr(spBase, 2, 7, 8, 13); qr(spBase, 3, 4, 9, 14)
                    }
                    let base = blk * 64
                    for w in 0..<16 {
                        let ks = spBase[w] &+ (w == 12 ? UInt32(blk + 1) : ip[w])
                        let off = base + w * 4
                        var v = UInt32(bp[off]) | (UInt32(bp[off + 1]) << 8) | (UInt32(bp[off + 2]) << 16) | (UInt32(bp[off + 3]) << 24)
                        v ^= ks
                        bp[off] = UInt8(truncatingIfNeeded: v)
                        bp[off + 1] = UInt8(truncatingIfNeeded: v >> 8)
                        bp[off + 2] = UInt8(truncatingIfNeeded: v >> 16)
                        bp[off + 3] = UInt8(truncatingIfNeeded: v >> 24)
                    }
                }
            }
        }
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        var i = 0
        while i < bp.count { h = (h ^ UInt64(bp[i])) &* 0x0000_0100_0000_01B3; i += 64 }
        return h
    }
}

var logBuf = [UInt8](repeating: 0, count: LOG_BYTES)
let okBytes = Array("2026-04-12T10:15:30Z GET /api/v1/orders/98412 200 1421\n".utf8)
let errBytes = Array("2026-04-12T10:15:31Z POST /api/v1/checkout 503 88420\n".utf8)
var pos = 0, row: UInt64 = 0
while pos < LOG_BYTES {
    let line = (row & 7) == 5 ? errBytes : okBytes
    let take = min(LOG_BYTES - pos, line.count)
    for k in 0..<take { logBuf[pos + k] = line[k] }
    pos += take; row += 1
}
var jsonBuf = [UInt8](repeating: 0, count: JSON_BYTES)
let recBytes = Array("{\"id\":48219,\"service\":\"edge-gw\",\"msg\":\"ok \\\"quoted\\\" path\",\"lat_us\":312,\"tags\":[\"prod\",\"eu\"]},".utf8)
pos = 0
while pos < JSON_BYTES {
    let take = min(JSON_BYTES - pos, recBytes.count)
    for k in 0..<take { jsonBuf[pos + k] = recBytes[k] }
    pos += take
}
var ts = [UInt64](repeating: 0, count: TS_COUNT)
var seed: UInt64 = 0x243F_6A88_85A3_08D3, cur: UInt64 = 1_700_000_000
for i in 0..<TS_COUNT { cur &+= (splitmix64(&seed) & 255) + 1; ts[i] = cur }
let spanTs = cur - 1_700_000_000 + 64
var queries = [UInt64](repeating: 0, count: QUERY_COUNT)
for i in 0..<QUERY_COUNT { queries[i] = 1_700_000_000 + (splitmix64(&seed) % spanTs) }
var wire = [UInt8](repeating: 0, count: 16_777_216)
var sortA = [UInt64](repeating: 0, count: SORT_COUNT)
var sortB = [UInt64](repeating: 0, count: SORT_COUNT)
for i in 0..<SORT_COUNT { sortA[i] = splitmix64(&seed) }
var matA = [Double](repeating: 0.0, count: MAT_N * MAT_N)
var matB = [Double](repeating: 0.0, count: MAT_N * MAT_N)
var matC = [Double](repeating: 0.0, count: MAT_N * MAT_N)
for i in 0..<MAT_N {
    for j in 0..<MAT_N {
        matA[i * MAT_N + j] = Double((i * 7 + j * 13) & 7)
        matB[i * MAT_N + j] = Double((i * 11 + j * 5 + 3) & 7)
    }
}
var ccBuf = [UInt8](repeating: 0, count: CHACHA_BYTES)
for i in 0..<CHACHA_BYTES { ccBuf[i] = UInt8((i * 37 + 11) & 0xFF) }

var total: UInt64 = 0
func runW(_ name: String, _ f: () -> UInt64) {
    let t0 = nowNs(); let chk = f(); let dt = nowNs() &- t0
    total &+= dt
    print("WORKLOAD=\(name) NS=\(dt) CHK=\(chk)")
}
runW("LOG") { scanLogs(logBuf, salt: 0) }
runW("JSON") { scanJson(jsonBuf, salt: 0) }
runW("HASH") { fnv1a64(logBuf, salt: 0) }
runW("BSEARCH") { queryTimestamps(ts, queries, salt: 0) }
runW("PROTO") { benchProtoWire(&wire, count: PROTO_COUNT) }
runW("SORT") { benchRadixSort(&sortA, &sortB) }
runW("MATMUL") { benchMatmul(matA, matB, &matC, n: MAT_N, reps: MAT_REPS) }
runW("CHACHA") { benchChacha20(&ccBuf) }
print("TOTAL_NS=\(total)")

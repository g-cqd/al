#!/usr/bin/env bash
# Automated Formally-Verified (`proven mod`) & Native Pure-`al` Runtime -O3 Throughput Scorecard.
# Compiles pure-al stdlib kernels at -O3 with zero Swift/C/clang and measures MB/s, req/s & GFLOP/s.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
TMP="$(mktemp -d /tmp/al-runtime-bench.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

if [[ ! -x "$AL_BIN" ]]; then
    echo "error: compiler binary not found at $AL_BIN" >&2
    exit 1
fi

cat > "$TMP/rt_bench.al" <<'AL'
mod rt_bench

use al.std.bench.clock
use al.std.collections.bitset
use al.std.collections.btree
use al.std.collections.deque
use al.std.collections.dictionary
use al.std.collections.heap
use al.std.concurrency.atomic
use al.std.concurrency.task
use al.std.crypto.chacha20
use al.std.crypto.sha256
use al.std.encoding.base64
use al.std.encoding.binary.verified_view
use al.std.encoding.binary.writer
use al.std.encoding.json.json
use al.std.http.h1.parser
use al.std.http.types
use al.std.io.stdio
use al.std.math.simd

private fun benchCodecs(_ raw: Span<u8>) -> u64 {
    var enc = Span<u8>(capacity: 6000)
    var dec = Span<u8>(capacity: 4096)
    let encIters: usize = 40_000
    let t0: u64 = BenchClock.nowNanoseconds()
    var sink: u64 = 0
    for _ in 0..encIters {
        let n: usize = Base64.encode(raw, len: 4096, &enc, url: false)
        sink = sink +% (n as u64) +% (enc[0] as u64)
    }
    let dtEnc: u64 = BenchClock.nowNanoseconds() -% t0
    let encMBs: f64 = ((4096.0 * (encIters as f64)) / 1_000_000.0) / ((dtEnc as f64) / 1_000_000_000.0)

    let encLen: usize = Base64.encode(raw, len: 4096, &enc, url: false)
    let t1: u64 = BenchClock.nowNanoseconds()
    for _ in 0..encIters {
        let n: usize = do { try Base64.decode(enc, len: encLen, &dec, url: false) } catch _ { 0 }
        sink = sink +% (n as u64) +% (dec[0] as u64)
    }
    let dtDec: u64 = BenchClock.nowNanoseconds() -% t1
    let decMBs: f64 = ((encLen as f64) * (encIters as f64) / 1_000_000.0) / ((dtDec as f64) / 1_000_000_000.0)

    let jsonDoc: Span<u8> = #"{"id":123456,"name":"al-compiler","verified":true,"proofs":280,"metrics":[12.5,33.7,44.7,61.3,115.3],"meta":{"arch":"arm64","os":"macos","lang":"al"}}"#
    var tape = Span<u64>(capacity: 256)
    var stack = Span<u32>(capacity: 64)
    let jsonIters: usize = 300_000
    let t2: u64 = BenchClock.nowNanoseconds()
    for _ in 0..jsonIters {
        let r: u64 = JSONTape.parse(jsonDoc, length: jsonDoc.count, &tape, &stack, maxDepth: 32)
        sink = sink +% r
    }
    let dtJson: u64 = BenchClock.nowNanoseconds() -% t2
    let jsonMBs: f64 = (((jsonDoc.count as f64) * (jsonIters as f64)) / 1_000_000.0) / ((dtJson as f64) / 1_000_000_000.0)

    let req: Span<u8> = "GET /api/v1/users/42?fields=name,email HTTP/1.1\r\nHost: api.example.com\r\nUser-Agent: al-bench/0.2\r\nAccept: application/json\r\nConnection: keep-alive\r\n\r\n"
    var hdrs = Span<u32>(capacity: 64)
    let httpIters: usize = 500_000
    let t3: u64 = BenchClock.nowNanoseconds()
    for _ in 0..httpIters {
        let pr: ParseResult = HTTP1Parser.parseRequest(req, length: req.count, limits: HTTPLimits.defaults, &hdrs)
        sink = sink +% (pr.consumed as u64)
    }
    let dtHttp: u64 = BenchClock.nowNanoseconds() -% t3
    let httpMReq: f64 = ((httpIters as f64) / 1_000_000.0) / ((dtHttp as f64) / 1_000_000_000.0)
    let httpMBs: f64 = (((req.count as f64) * (httpIters as f64)) / 1_000_000.0) / ((dtHttp as f64) / 1_000_000_000.0)

    Console.println("  Base64.encode (proven -O3)      : \(encMBs, fixed: 1) MB/s")
    Console.println("  Base64.decode (proven -O3)      : \(decMBs, fixed: 1) MB/s")
    Console.println("  JSONTape.parse (proven -O3)     : \(jsonMBs, fixed: 1) MB/s")
    Console.println("  HTTP1.parse   (proven -O3)      : \(httpMReq, fixed: 2) M req/s (\(httpMBs, fixed: 1) MB/s)")
    sink
}

private fun benchComputeAndCrypto(_ raw: Span<u8>) -> u64 {
    var sink: u64 = 0
    // Simd4<f32> hardware NEON FMA throughput (8 ops per fma * 4 independent accumulators)
    var v0 = Simd4<f32>.make(1.0, 2.0, 3.0, 4.0)
    var v1 = Simd4<f32>.make(5.0, 6.0, 7.0, 8.0)
    var v2 = Simd4<f32>.make(9.0, 10.0, 11.0, 12.0)
    var v3 = Simd4<f32>.make(13.0, 14.0, 15.0, 16.0)
    let mulV = Simd4<f32>.splat(1.000001)
    let addV = Simd4<f32>.splat(0.000001)
    let fmaIters: usize = 20_000_000
    let t4: u64 = BenchClock.nowNanoseconds()
    for _ in 0..fmaIters {
        v0 = v0.fma(mulV, addV)
        v1 = v1.fma(mulV, addV)
        v2 = v2.fma(mulV, addV)
        v3 = v3.fma(mulV, addV)
    }
    let dtFma: u64 = BenchClock.nowNanoseconds() -% t4
    sink = sink +% ((v0.reduce_add() + v1.reduce_add() + v2.reduce_add() + v3.reduce_add()) as u64)
    let gflops: f64 = ((32.0 * (fmaIters as f64)) / 1_000_000_000.0) / ((dtFma as f64) / 1_000_000_000.0)

    // SwissTable Dictionary<u64, u64> lookup throughput (Simd16 + keyed SipHash-1-3)
    var dict = [u64: u64](capacity: 2048)
    for k in 0..1024 {
        dict[k as u64] = (k as u64) *% 7 +% 13
    }
    let dictIters: usize = 20_000_000
    let t5: u64 = BenchClock.nowNanoseconds()
    for i in 0..dictIters {
        sink = sink +% dict[(i & 1023) as u64]
    }
    let dtDict: u64 = BenchClock.nowNanoseconds() -% t5
    let dictMops: f64 = ((dictIters as f64) / 1_000_000.0) / ((dtDict as f64) / 1_000_000_000.0)

    // TaskGroup<u64> 8-thread POSIX pthread compute throughput
    var parTotal = Atomic<u64>(0)
    let t6: u64 = BenchClock.nowNanoseconds()
    TaskGroup<u64>.run(workers: 8) { wid in
        var acc: u64 = (wid as u64) +% 1
        for k in 0..2_000_000 {
            acc = (acc *% 6_364_136_223_846_793_005) +% ((k as u64) | 1)
        }
        let _ = parTotal.fetchAdd(acc & 0xFFFF)
    }
    let dtPar: u64 = BenchClock.nowNanoseconds() -% t6
    let parMs: f64 = (dtPar as f64) / 1_000_000.0
    sink = sink +% parTotal.load()

    // Constant-time (PSTATE.DIT) hardware-accelerated SHA256.hashSimd & ChaCha20.xorStreamSimd
    var shaDigest = Span<u8>(stack: 32)
    let shaIters: usize = 20_000
    let t7: u64 = BenchClock.nowNanoseconds()
    for _ in 0..shaIters {
        SHA256.hashSimd(raw, len: 4096, &shaDigest)
        sink = sink +% (shaDigest[0] as u64)
    }
    let dtSha: u64 = BenchClock.nowNanoseconds() -% t7
    let shaMBs: f64 = ((4096.0 * (shaIters as f64)) / 1_000_000.0) / ((dtSha as f64) / 1_000_000_000.0)

    var ccKey = Span<u8>(stack: 32)
    var ccNonce = Span<u8>(stack: 12)
    var ccOut = Span<u8>(capacity: 4096)
    for i in 0..32 { ccKey[i] = (i +% 1) as u8 }
    for i in 0..12 { ccNonce[i] = (i +% 7) as u8 }
    let ccIters: usize = 20_000
    let t8: u64 = BenchClock.nowNanoseconds()
    for _ in 0..ccIters {
        ChaCha20.xorStreamSimd(ccKey, counter: 1, ccNonce, raw, len: 4096, &ccOut)
        sink = sink +% (ccOut[0] as u64)
    }
    let dtCc: u64 = BenchClock.nowNanoseconds() -% t8
    let ccMBs: f64 = ((4096.0 * (ccIters as f64)) / 1_000_000.0) / ((dtCc as f64) / 1_000_000_000.0)

    Console.println("  Simd4<f32> NEON FMA (-O3)       : \(gflops, fixed: 1) GFLOP/s")
    Console.println("  SwissTable Dictionary lookup    : \(dictMops, fixed: 1) M ops/s")
    Console.println("  TaskGroup 8x2M LCG (8 pthreads) : \(parMs, fixed: 2) ms")
    Console.println("  SHA256.hashSimd (DIT+SHA2 -O3)  : \(shaMBs, fixed: 1) MB/s")
    Console.println("  ChaCha20.xorStreamSimd (DIT -O3): \(ccMBs, fixed: 1) MB/s")
    sink
}

private fun benchStage4And6() -> u64 {
    var sink: u64 = 0

    // Stage 4: Deque<u64> pushBack + popFront ring throughput
    var dq = Deque<u64>()
    for k in 0..512 { dq.pushBack(k as u64) }
    let dqIters: usize = 20_000_000
    let t0: u64 = BenchClock.nowNanoseconds()
    for i in 0..dqIters {
        dq.pushBack(i as u64)
        sink = sink +% dq.popFrontOr(0)
    }
    let dtDq: u64 = BenchClock.nowNanoseconds() -% t0
    let dqMops: f64 = ((2.0 * (dqIters as f64)) / 1_000_000.0) / ((dtDq as f64) / 1_000_000_000.0)
    dq.release()

    // Stage 4: BitSet256 hardware popcount/ctz bit-set iteration (mutate 1 bit/iter so LLVM can't hoist constant!)
    var bs = BitSet256()
    for b in 0..256 {
        if (b % 3) == 0 { bs.insert(b) }
    }
    let bsIters: usize = 5_000_000
    let t1: u64 = BenchClock.nowNanoseconds()
    for i in 0..bsIters {
        let bit: usize = i & 255
        if (i & 1) == 0 { bs.insert(bit) } else { bs.remove(bit) }
        sink = sink +% (bs.count() as u64) +% (bs.nextSetBit(from: (i & 191)) as u64)
    }
    let dtBs: u64 = BenchClock.nowNanoseconds() -% t1
    let bsMops: f64 = ((2.0 * (bsIters as f64)) / 1_000_000.0) / ((dtBs as f64) / 1_000_000_000.0)

    // Stage 4: BTreeMap (128B Apple Silicon cache-line nodes) lookup throughput
    var bt = BTreeMap()
    for k in 0..1024 { bt.set((k as u64) *% 3, (k as u64) *% 11) }
    let btIters: usize = 5_000_000
    let t2: u64 = BenchClock.nowNanoseconds()
    for i in 0..btIters {
        sink = sink +% bt.getOr(((i & 1023) as u64) *% 3, fallback: 0)
    }
    let dtBt: u64 = BenchClock.nowNanoseconds() -% t2
    let btMops: f64 = ((btIters as f64) / 1_000_000.0) / ((dtBt as f64) / 1_000_000_000.0)
    bt.release()

    // Stage 4: 4-ary MinHeap insert+popMin throughput
    var hp = MinHeap()
    for k in 0..512 { hp.insert((512 -% k) as u64) }
    let hpIters: usize = 2_000_000
    let t3: u64 = BenchClock.nowNanoseconds()
    for i in 0..hpIters {
        hp.insert(((i *% 2_654_435_761) & 1023) as u64)
        sink = sink +% hp.popMinOr(0)
    }
    let dtHp: u64 = BenchClock.nowNanoseconds() -% t3
    let hpMops: f64 = ((2.0 * (hpIters as f64)) / 1_000_000.0) / ((dtHp as f64) / 1_000_000_000.0)
    hp.release()

    // Stage 6B: VerifiedView zero-copy O(1) field read throughput
    var frame = Span<u8>(stack: 128)
    var vw = BinaryViewWriter.begin(maxFields: 2)
    let _u: bool = vw.putU64(&frame, tag: 1, 0xCAFE_BABE_1234_5678)
    let _s: bool = vw.putBytes(&frame, tag: 2, "zero-copy-view")
    let fLen: usize = vw.finish(&frame)
    let view: VerifiedView = VerifiedView.validate(frame, length: fLen)
    let vvIters: usize = 20_000_000
    let t4: u64 = BenchClock.nowNanoseconds()
    for _ in 0..vvIters {
        sink = sink +% view.readU64(frame, index: 0)
    }
    let dtVv: u64 = BenchClock.nowNanoseconds() -% t4
    let vvMops: f64 = ((vvIters as f64) / 1_000_000.0) / ((dtVv as f64) / 1_000_000_000.0)

    Console.println("  Deque<u64> push+pop (-O3)       : \(dqMops, fixed: 1) M ops/s")
    Console.println("  BitSet256 popcnt+ctz (-O3)      : \(bsMops, fixed: 1) M ops/s")
    Console.println("  BTreeMap 128B lookup (-O3)      : \(btMops, fixed: 1) M ops/s")
    Console.println("  4-ary MinHeap push+pop (-O3)    : \(hpMops, fixed: 1) M ops/s")
    Console.println("  VerifiedView O(1) readU64 (-O3) : \(vvMops, fixed: 1) M ops/s")
    sink
}

pub fun main() -> i32 {
    var raw = Span<u8>(capacity: 4096)
    for i in 0..4096 { raw[i] = ((i *% 37 +% 13) & 0xFF) as u8 }
    let s1: u64 = benchCodecs(raw)
    let s2: u64 = benchComputeAndCrypto(raw)
    let s3: u64 = benchStage4And6()
    BenchClock.blackHoleU64(s1 +% s2 +% s3) == 0 ? 1 : 0
}
AL

echo "=== al Native & Formally-Verified Runtime -O3 Throughput Scorecard ==="
echo "Binary : $AL_BIN"
echo "Host   : $(uname -m) $(sw_vers -productName 2>/dev/null || uname -s) $(sw_vers -productVersion 2>/dev/null || uname -r)"
(
    cd "$ROOT"
    "$AL_BIN" build -O3 --single-thread --auto "$TMP/rt_bench.al" -o "$TMP/rt_bench"
)
"$TMP/rt_bench"

#!/usr/bin/env bash
# Automated Formally-Verified (`proven mod`) Runtime -O3 Throughput Scorecard.
# Compiles pure-al stdlib kernels at -O3 with zero Swift/C/clang and measures MB/s & req/s.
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
use al.std.encoding.base64
use al.std.encoding.json.json
use al.std.http.h1.parser
use al.std.http.types
use al.std.io.stdio

pub fun main() -> i32 {
    var raw = Span<u8>(capacity: 4096)
    for i in 0..4096 { raw[i] = ((i *% 37 +% 13) & 0xFF) as u8 }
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

    let jsonDoc: Span<u8> = #"{"id":123456,"name":"al-compiler","verified":true,"proofs":276,"metrics":[12.5,33.7,44.7,61.3,115.3],"meta":{"arch":"arm64","os":"macos","lang":"al"}}"#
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

    Console.println("  Base64.encode (proven -O3) : \(encMBs, fixed: 1) MB/s")
    Console.println("  Base64.decode (proven -O3) : \(decMBs, fixed: 1) MB/s")
    Console.println("  JSONTape.parse (proven -O3): \(jsonMBs, fixed: 1) MB/s")
    Console.println("  HTTP1.parse   (proven -O3) : \(httpMReq, fixed: 2) M req/s (\(httpMBs, fixed: 1) MB/s)")
    BenchClock.blackHoleU64(sink) == 0 ? 1 : 0
}
AL

echo "=== al Formally-Verified (proven mod) Runtime -O3 Throughput Scorecard ==="
echo "Binary : $AL_BIN"
echo "Host   : $(uname -m) $(sw_vers -productName 2>/dev/null || uname -s) $(sw_vers -productVersion 2>/dev/null || uname -r)"
(
    cd "$ROOT"
    "$AL_BIN" build -O3 --single-thread --auto "$TMP/rt_bench.al" -o "$TMP/rt_bench"
)
"$TMP/rt_bench"

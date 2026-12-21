/// `oha`-inspired HTTP/1.1 load benchmark driver built on `std/net/tcp` + `HdrHistogram`.
/// Supports fixed request counts, QPS pacing with coordinated-omission correction (`recordCorrected`),
/// HTTP status-code bucketing (`2xx`/`3xx`/`4xx`/`5xx`), throughput, and tail-latency percentiles (`p50..p99.9`).
mod al.std.bench.http_load

use al.std.bench.clock
use al.std.bench.hdr_histogram
use al.std.bench.stats
use al.std.net.tcp

native fun usleep(_ usec: u32) -> i32

/// Configuration for a loopback or TCP HTTP/1.1 load benchmark.
pub struct HttpLoadConfig: Sendable {
    /// Target TCP port (`127.0.0.1:port`).
    pub let port: u16
    /// Total HTTP/1.1 GET requests to issue.
    pub let totalRequests: usize
    /// Target rate in requests/second (`0` = unthrottled max throughput).
    pub let targetQps: u64
    /// Enable `oha --latency-correction` coordinated-omission backfilling when `targetQps > 0`.
    pub let latencyCorrection: bool
    /// Deterministic PRNG seed for bootstrap confidence intervals.
    pub let seed: u64

    /// Default smoke-test load config (`50` unthrottled requests to `port`).
    pub static fun loopback(port: u16, requests: usize) -> HttpLoadConfig {
        HttpLoadConfig(
            port: port,
            totalRequests: requests,
            targetQps: 0,
            latencyCorrection: false,
            seed: 0x4770B34C0001
        )
    }
}

/// Complete HTTP/1.1 load benchmark report with status breakdown, throughput, and HDR tail latencies.
pub struct HttpLoadResult: Sendable {
    /// Total requests attempted.
    pub let totalRequests: usize
    /// Count of HTTP `2xx` responses.
    pub let status2xx: usize
    /// Count of HTTP `3xx` responses.
    pub let status3xx: usize
    /// Count of HTTP `4xx` responses.
    pub let status4xx: usize
    /// Count of HTTP `5xx` responses.
    pub let status5xx: usize
    /// Count of transport/parse errors.
    pub let errorCount: usize
    /// Total response bytes received across all requests.
    pub let totalBytesReceived: u64
    /// Total elapsed wall-clock time of the load test in nanoseconds.
    pub let totalWallNs: u64
    /// Per-request latency summary in microseconds (`median`, `ci95`, `MoE`).
    pub let latencyUs: SummaryStats
    /// HDR p50 latency in microseconds (coordinated-omission corrected if enabled).
    pub let hdrP50Us: u64
    /// HDR p90 latency in microseconds.
    pub let hdrP90Us: u64
    /// HDR p95 latency in microseconds.
    pub let hdrP95Us: u64
    /// HDR p99 latency in microseconds.
    pub let hdrP99Us: u64
    /// HDR p99.9 latency in microseconds.
    pub let hdrP999Us: u64
    /// Total samples recorded in HDR histogram (`> totalRequests` when coordinated omission backfilled stalls).
    pub let hdrSampleCount: u64

    /// Effective requests per second (`totalRequests / totalWallSeconds`).
    pub var requestsPerSecond: f64 {
        self.totalWallNs > 0 ? ((self.totalRequests as f64) * 1_000_000_000.0 / (self.totalWallNs as f64)) : 0.0
    }

    /// Success rate percentage (`100 * status2xx / totalRequests`).
    pub var successRatePct: f64 {
        self.totalRequests > 0 ? (100.0 * (self.status2xx as f64) / (self.totalRequests as f64)) : 0.0
    }
}

/// Pure-`al` HTTP/1.1 load generator with HDR tail-latency tracking and coordinated-omission correction.
pub struct HttpLoadBench: Sendable {
    /// Parses the 3-digit HTTP status code from `"HTTP/1.x NNN ..."` (`0` if malformed).
    pub static fun parseStatusCode(_ buf: Span<u8>, len: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires len <= buf.count
    } {
        if len < 12 {
            return 0
        }
        if buf[0] != 72 || buf[1] != 84 || buf[2] != 84 || buf[3] != 80 {
            return 0
        }
        let d0: u8 = buf[9]
        let d1: u8 = buf[10]
        let d2: u8 = buf[11]
        if d0 < 48 || d0 > 57 || d1 < 48 || d1 > 57 || d2 < 48 || d2 > 57 {
            return 0
        }
        (((d0 -% 48) as u32) *% 100) +% (((d1 -% 48) as u32) *% 10) +% ((d2 -% 48) as u32)
    }

    /// Issues `config.totalRequests` HTTP/1.1 GET requests against `127.0.0.1:config.port` using `rawRequest`.
    pub static fun runLoopback(_ config: HttpLoadConfig, rawRequest: Span<u8>) -> HttpLoadResult {
        let n: usize = config.totalRequests > 0 ? config.totalRequests : 1
        var samples = Span<f64>(capacity: n)
        var buckets = Span<u64>(capacity: 512)
        var meta = Span<u64>(capacity: 4)
        var rxBuf = Span<u8>(capacity: 2048)
        HdrHistogram.reset(&buckets, &meta)
        let expectedIntervalUs: u64 = config.targetQps > 0 ? (1_000_000 / config.targetQps) : 0
        var c2: usize = 0
        var c3: usize = 0
        var c4: usize = 0
        var c5: usize = 0
        var cErr: usize = 0
        var bytesRx: u64 = 0
        let wallStart: u64 = BenchClock.nowNanoseconds()
        for i in 0..n {
            let t0: u64 = BenchClock.nowNanoseconds()
            var status: u32 = 0
            var ok: bool = false
            do {
                let conn: TCPStream = try TCPStream.connectLoopback(port: config.port)
                let _sent: i64 = try conn.sendString(rawRequest, length: rawRequest.count)
                let got: i64 = try conn.receiveInto(&rxBuf, length: rxBuf.count)
                if got > 0 {
                    bytesRx = bytesRx +% (got as u64)
                    status = HttpLoadBench.parseStatusCode(rxBuf, len: got as usize)
                    ok = status >= 100
                }
            } catch _ {
                ok = false
            }
            let dtNs: u64 = BenchClock.nowNanoseconds() -% t0
            let dtUs: u64 = dtNs / 1_000
            samples[i] = (dtNs as f64) / 1_000.0
            if config.latencyCorrection && expectedIntervalUs > 0 {
                HdrHistogram.recordCorrected(&buckets, &meta, value: dtUs, expectedInterval: expectedIntervalUs)
            } else {
                HdrHistogram.record(&buckets, &meta, value: dtUs)
            }
            if !ok {
                cErr = cErr +% 1
            } else if status < 300 {
                c2 = c2 +% 1
            } else if status < 400 {
                c3 = c3 +% 1
            } else if status < 500 {
                c4 = c4 +% 1
            } else {
                c5 = c5 +% 1
            }
            if expectedIntervalUs > 0 && dtUs < expectedIntervalUs {
                let sleepUs: u64 = expectedIntervalUs -% dtUs
                let _sl: i32 = usleep(sleepUs < 1_000_000 ? (sleepUs as u32) : 1_000_000)
            }
        }
        let wallTotal: u64 = BenchClock.nowNanoseconds() -% wallStart
        let stats: SummaryStats = BenchStats.summarize(
            samples, count: n, bootstrapResamples: 400, seed: config.seed, zeroEnergyCount: 0
        )
        HttpLoadResult(
            totalRequests: n,
            status2xx: c2,
            status3xx: c3,
            status4xx: c4,
            status5xx: c5,
            errorCount: cErr,
            totalBytesReceived: bytesRx,
            totalWallNs: wallTotal,
            latencyUs: stats,
            hdrP50Us: HdrHistogram.percentile(buckets, meta, basisPoints: 5000),
            hdrP90Us: HdrHistogram.percentile(buckets, meta, basisPoints: 9000),
            hdrP95Us: HdrHistogram.percentile(buckets, meta, basisPoints: 9500),
            hdrP99Us: HdrHistogram.percentile(buckets, meta, basisPoints: 9900),
            hdrP999Us: HdrHistogram.percentile(buckets, meta, basisPoints: 9990),
            hdrSampleCount: meta[0]
        )
    }
}

suite "HttpLoadBench Status Parsing & Load Telemetry" {
    test "parseStatusCode decodes valid HTTP/1.1 status lines and rejects malformed buffers" {
        let ok: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"
        let notFound: Span<u8> = "HTTP/1.1 404 Not Found\r\n\r\n"
        let bad: Span<u8> = "NOPE"
        expect(HttpLoadBench.parseStatusCode(ok, len: ok.count) == 200)
        expect(HttpLoadBench.parseStatusCode(notFound, len: notFound.count) == 404)
        expect(HttpLoadBench.parseStatusCode(bad, len: bad.count) == 0)
    }

    test "runLoopback cleanly accounts connection errors when target port is closed" {
        let cfg: HttpLoadConfig = HttpLoadConfig.loopback(port: 1, requests: 3)
        let req: Span<u8> = "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        let res: HttpLoadResult = HttpLoadBench.runLoopback(cfg, rawRequest: req)
        expect(res.totalRequests == 3)
        expect(res.errorCount == 3)
        expect(res.status2xx == 0)
        expect(res.successRatePct == 0.0)
        expect(res.hdrSampleCount == 3)
    }
}

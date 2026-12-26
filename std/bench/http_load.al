/// `oha`-inspired HTTP/1.1 load benchmark driver built on POSIX TCP sockets + `HdrHistogram`.
/// Supports fixed request counts, QPS pacing with coordinated-omission correction (`recordCorrected`),
/// HTTP status-code bucketing (`2xx`/`3xx`/`4xx`/`5xx`), throughput, and tail-latency percentiles (`p50..p99.9`).
///
/// ```al
/// let resp: Span<u8> = "HTTP/1.1 200 OK\r\n\r\n"
/// HttpLoadBench.parseStatusCode(resp, len: resp.count) == 200
/// ```
proven mod al.std.bench.http_load

use al.std.bench.clock
use al.std.bench.hdr_histogram
use al.std.bench.stats
use al.std.net.posix

@target(posix)
extern "C" {
    fun usleep(_ usec: u32) -> i32
}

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

    /// Default smoke-test load config (`requests` unthrottled requests to `port`).
    pub static fun loopback(port: u16, requests: usize) -> HttpLoadConfig {
        HttpLoadConfig(
            port: port, totalRequests: requests, targetQps: 0,
            latencyCorrection: false, seed: 0x4770B34C0001
        )
    }
}

/// Flat HTTP/1.1 load benchmark report (`18` scalar fields) with status breakdown, throughput, and HDR tail latencies.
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
    /// Median per-request latency in microseconds.
    pub let latencyMedianUs: f64
    /// Lower bound of 95% bootstrap CI for latency (`us`).
    pub let latencyCi95LowUs: f64
    /// Upper bound of 95% bootstrap CI for latency (`us`).
    pub let latencyCi95HighUs: f64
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

    /// Symmetric 95% half-width margin of error on request latency (`us`).
    pub var latencyMoE95Us: f64 { (self.latencyCi95HighUs - self.latencyCi95LowUs) * 0.5 }

    /// Effective requests per second (`totalRequests / totalWallSeconds`).
    pub var requestsPerSecond: f64 {
        self.totalWallNs > 0 ? ((self.totalRequests as f64) * 1_000_000_000.0 / (self.totalWallNs as f64)) : 0.0
    }

    /// Success rate percentage (`100 * status2xx / totalRequests`).
    pub var successRatePct: f64 {
        self.totalRequests > 0 ? (100.0 * (self.status2xx as f64) / (self.totalRequests as f64)) : 0.0
    }
}

/// `al` HTTP/1.1 load generator with HDR tail-latency tracking and coordinated-omission correction.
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
        if buf[0] != 'H' || buf[1] != 'T' || buf[2] != 'T' || buf[3] != 'P' {
            return 0
        }
        let d0: u8 = buf[9]
        let d1: u8 = buf[10]
        let d2: u8 = buf[11]
        if d0 < '0' || d0 > '9' || d1 < '0' || d1 > '9' || d2 < '0' || d2 > '9' {
            return 0
        }
        (((d0 -% '0') as u32) *% 100) +% (((d1 -% '0') as u32) *% 10) +% ((d2 -% '0') as u32)
    }

    private static fun oneRequest(port: u16, _ rawRequest: Span<u8>, rxBuf: inout Span<u8>, outBytes: inout Span<u64>) -> u32
    spec { effects io.net } {
        let fd: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet, kind: POSIXNet.sockStream, protocolNumber: POSIXNet.ipProtoTCP)
        if fd < 0 {
            return 0
        }
        if POSIXNet.connectLoopbackFileDescriptor(fd, port: port) != 0 {
            POSIXNet.closeFileDescriptor(fd)
            return 0
        }
        let sent: i64 = POSIXNet.sendSpan(fd, rawRequest, length: rawRequest.count)
        var status: u32 = 0
        if sent == (rawRequest.count as i64) {
            let got: i64 = POSIXNet.receiveSpan(fd, &rxBuf, length: rxBuf.count)
            if got > 0 {
                outBytes[0] = outBytes[0] +% (got as u64)
                status = HttpLoadBench.parseStatusCode(rxBuf, len: got as usize)
            }
        }
        POSIXNet.closeFileDescriptor(fd)
        status
    }

    private static fun classifyStatus(_ status: u32, counts: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires counts.count >= 5
    } {
        if status < 100 {
            counts[4] = counts[4] +% 1
        }
        else if status < 300 {
            counts[0] = counts[0] +% 1
        }
        else if status < 400 {
            counts[1] = counts[1] +% 1
        }
        else if status < 500 {
            counts[2] = counts[2] +% 1
        }
        else {
            counts[3] = counts[3] +% 1
        }
    }

    private static fun sleepMicros(_ usec: u32)
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return }
        let _sl: i32 = switch Target.os { case .macOS, .iOS, .linux { usleep(usec) } }
    }

    private static fun nowNs() -> u64
    spec { effects no_alloc, no_recursion } {
        Target.arch == .wasm32 ? 0 : BenchClock.nowNanoseconds()
    }

    /// Issues `config.totalRequests` HTTP/1.1 GET requests against `127.0.0.1:config.port`, populating `outBuckets[0..512)`
    /// with the exact HDR latency histogram (for `oha`-style ASCII bar-chart rendering via `BenchCharts.writeHdrBarChart`).
    pub static fun runLoopbackInto(
        _ config: HttpLoadConfig,
        rawRequest: Span<u8>,
        outBuckets: inout Span<u64>
    ) -> HttpLoadResult
    spec {
        effects io.net
        requires outBuckets.count >= 512
    } {
        let n: usize = config.totalRequests > 0 ? config.totalRequests : 1
        var samples = Span<f64>(capacity: n)
        var meta = Span<u64>(capacity: 4)
        var rxBuf = Span<u8>(capacity: 2048)
        var bytesBox = Span<u64>(stack: 2)
        var statusCnts = Span<usize>(stack: 5)
        bytesBox[0] = 0
        for k in 0..5 {
            statusCnts[k] = 0
        }
        HdrHistogram.reset(&outBuckets, &meta)
        let expectedIntervalUs: u64 = config.targetQps > 0 ? (1_000_000 / config.targetQps) : 0
        let wallStart: u64 = HttpLoadBench.nowNs()
        for i in 0..n {
            let t0: u64 = HttpLoadBench.nowNs()
            let status: u32 = HttpLoadBench.oneRequest(port: config.port, rawRequest, &rxBuf, &bytesBox)
            let dtNs: u64 = HttpLoadBench.nowNs() -% t0
            let dtUs: u64 = dtNs / 1_000
            samples[i] = (dtNs as f64) / 1_000.0
            if config.latencyCorrection && expectedIntervalUs > 0 {
                HdrHistogram.recordCorrected(&outBuckets, &meta, value: dtUs, expectedInterval: expectedIntervalUs)
            } else {
                HdrHistogram.record(&outBuckets, &meta, value: dtUs)
            }
            HttpLoadBench.classifyStatus(status, &statusCnts)
            if expectedIntervalUs > 0 && dtUs < expectedIntervalUs {
                let sleepUs: u64 = expectedIntervalUs -% dtUs
                HttpLoadBench.sleepMicros(sleepUs < 1_000_000 ? (sleepUs as u32) : 1_000_000)
            }
        }
        let wallTotal: u64 = HttpLoadBench.nowNs() -% wallStart
        let stats: SummaryStats = BenchStats.summarize(
            samples, count: n, bootstrapResamples: 400, seed: config.seed, zeroEnergyCount: 0
        )
        HttpLoadResult(
            totalRequests: n, status2xx: statusCnts[0], status3xx: statusCnts[1],
            status4xx: statusCnts[2], status5xx: statusCnts[3], errorCount: statusCnts[4],
            totalBytesReceived: bytesBox[0], totalWallNs: wallTotal,
            latencyMedianUs: stats.median, latencyCi95LowUs: stats.ci95Low, latencyCi95HighUs: stats.ci95High,
            hdrP50Us: HdrHistogram.percentile(outBuckets, meta, basisPoints: 5000),
            hdrP90Us: HdrHistogram.percentile(outBuckets, meta, basisPoints: 9000),
            hdrP95Us: HdrHistogram.percentile(outBuckets, meta, basisPoints: 9500),
            hdrP99Us: HdrHistogram.percentile(outBuckets, meta, basisPoints: 9900),
            hdrP999Us: HdrHistogram.percentile(outBuckets, meta, basisPoints: 9990),
            hdrSampleCount: meta[0]
        )
    }

    /// Issues `config.totalRequests` HTTP/1.1 GET requests against `127.0.0.1:config.port` using `rawRequest`.
    pub static fun runLoopback(_ config: HttpLoadConfig, rawRequest: Span<u8>) -> HttpLoadResult
    spec { effects io.net } {
        var buckets = Span<u64>(capacity: 512)
        HttpLoadBench.runLoopbackInto(config, rawRequest: rawRequest, &buckets)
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
        let cfg: HttpLoadConfig = .loopback(port: 1, requests: 3)
        let req: Span<u8> = "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        let res: HttpLoadResult = HttpLoadBench.runLoopback(cfg, rawRequest: req)
        expect(res.totalRequests == 3)
        expect(res.errorCount == 3)
        expect(res.status2xx == 0)
        expect(res.successRatePct == 0.0)
        expect(res.hdrSampleCount == 3)
    }
}

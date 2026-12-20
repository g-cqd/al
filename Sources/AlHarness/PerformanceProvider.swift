internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlProcess
internal import Foundation

/// Axis E — Performance & Tail Latency:
/// - Runs release (`-O3`) interleaved benchmarks across BOTH large warm inputs (256 KiB) and tiny cold inputs (4 KiB),
///   recording `p50/p95/p99/p99.9/max`, `N`, spread, and `vm.loadavg` (noise-gated against `coreCount`).
/// - Tracks optimization-decline indicators (`@al_panic` / `llvm.trap` bounds traps remaining in emitted LLVM IR).
public struct PerformanceProvider: CheckProvider {
    public let axis: HarnessAxis = .performance
    public let name: String = "performance_tail"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        var findings: [CheckFinding] = []
        var metrics: [CheckMetric] = []

        let quiet = PerformanceStats.isHostQuiet(host: context.host, maxLoadRatio: target.thresholds.maxLoadRatio)
        if !quiet && !target.thresholds.allowLoadNoiseOverride {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisE.noisyHost",
                    severity: .warning,
                    file: "harness.toml",
                    message: String(
                        format: "loadavg(1m)=%.2f >= %.2f (cores=%d * ratio=%.2f); tail comparisons noisy",
                        context.host.loadAvg1m,
                        Double(context.host.coreCount) * target.thresholds.maxLoadRatio,
                        context.host.coreCount,
                        target.thresholds.maxLoadRatio
                    )
                )
            )
        }

        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        let declines = countOptimizationDeclines(files: files, rootDir: context.rootDir)
        metrics.append(
            CheckMetric(
                name: "opt_declines",
                value: Double(declines),
                unit: "count",
                limit: Double(target.thresholds.maxOptDeclines)
            )
        )
        if declines > target.thresholds.maxOptDeclines {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisE.optDeclineBudget",
                    severity: .error,
                    file: target.paths.first ?? "harness.toml",
                    message:
                        "emitted IR trap/decline count \(declines) exceeds max_opt_declines=\(target.thresholds.maxOptDeclines)"
                )
            )
        }

        let rounds = context.profile == .full ? 25 : 9
        if let bench = runInterleavedKernelBench(rounds: rounds, timeoutSeconds: context.timeoutSeconds) {
            appendTailMetrics(prefix: "warm_256k", summary: bench.warm, into: &metrics)
            appendTailMetrics(prefix: "cold_4k", summary: bench.cold, into: &metrics)
        } else {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisE.benchBuildFailed",
                    severity: .error,
                    file: "Benchmarks/kernels.al",
                    message: "interleaved release kernel benchmark failed to compile or execute"
                )
            )
        }

        let hasErrors = findings.contains { $0.severity == .error }
        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: hasErrors ? .fail : .pass,
                durationMs: elapsedMs(since: start),
                summary:
                    "opt_declines=\(declines)/\(target.thresholds.maxOptDeclines), rounds=\(rounds), loadavg=\(String(format: "%.2f", context.host.loadAvg1m))",
                metrics: metrics,
                findings: findings
            )
        ]
    }

    private func countOptimizationDeclines(files: [String], rootDir _: String) -> Int {
        var totalTraps = 0
        for path in files {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let resolved = ModuleLoader.resolve(parsed, filePath: path)
            let checked = Checker.check(resolved)
            guard checked.isValid else { continue }
            let ir = LLVMEmitter.emit(checked)
            for line in ir.split(separator: "\n") where line.contains("call void @llvm.trap()") {
                totalTraps += 1
            }
        }
        return totalTraps
    }

    private struct InterleavedBenchResult {
        let warm: TailLatencySummary
        let cold: TailLatencySummary
    }

    private static let interleavedDriverC = """
        #include <stdint.h>
        #include <stdio.h>
        #include <stdlib.h>
        #include <string.h>
        #include <time.h>

        extern uint64_t sumBytes(const uint8_t *ptr, size_t count);

        static uint64_t now_ns(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC, &ts);
            return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
        }

        int main(int argc, char **argv) {
            int rounds = argc > 1 ? atoi(argv[1]) : 9;
            size_t warm_sz = 262144;
            size_t cold_sz = 4096;
            uint8_t *warm_buf = (uint8_t *)malloc(warm_sz);
            uint8_t *cold_buf = (uint8_t *)malloc(cold_sz);
            if (!warm_buf || !cold_buf) return 2;
            for (size_t i = 0; i < warm_sz; ++i) warm_buf[i] = (uint8_t)(i * 31u + 7u);
            for (size_t i = 0; i < cold_sz; ++i) cold_buf[i] = (uint8_t)(i * 17u + 3u);
            volatile uint64_t sink = 0;
            sink += sumBytes(warm_buf, warm_sz);
            for (int r = 0; r < rounds; ++r) {
                uint64_t t0 = now_ns();
                sink += sumBytes(warm_buf, warm_sz);
                uint64_t t1 = now_ns();
                uint64_t t2 = now_ns();
                for (int c = 0; c < 64; ++c) {
                    sink += sumBytes(cold_buf, cold_sz);
                }
                uint64_t t3 = now_ns();
                printf("W %.2f\\nC %.2f\\n", (double)(t1 - t0), (double)(t3 - t2) / 64.0);
            }
            free(warm_buf);
            free(cold_buf);
            return sink == 0 ? 1 : 0;
        }
        """

    /// Compiles a standalone `al` scan kernel with `-O3` and runs interleaved warm (256 KiB) vs cold (4 KiB) rounds.
    private func runInterleavedKernelBench(rounds: Int, timeoutSeconds: Int) -> InterleavedBenchResult? {
        let kernelSrc = """
            safe mod harness.bench_kernel
            pub fun sumBytes(_ ptr: Span<u8>) -> u64 {
                var acc: u64 = 0
                for i in 0..ptr.count {
                    acc = acc +% (ptr[i] as u64)
                }
                acc
            }
            """
        guard let parsed = try? Parser.parse(kernelSrc) else { return nil }
        let checked = Checker.check(parsed)
        guard checked.isValid else { return nil }
        let llvmIR = LLVMEmitter.emit(checked)

        return HarnessAtomicIO.withIsolatedTempDir(prefix: "al-perf") { dir in
            let llPath = "\(dir)/kernel.ll"
            let drvPath = "\(dir)/driver.c"
            let binPath = "\(dir)/bench"
            guard (try? HarnessAtomicIO.writeAtomically(llvmIR, toPath: llPath)) != nil,
                (try? HarnessAtomicIO.writeAtomically(Self.interleavedDriverC, toPath: drvPath)) != nil
            else { return nil }
            do {
                try LinkerDriver.linkExecutable(inputs: [llPath, drvPath], outputPath: binPath, optimization: "-O3")
            } catch {
                return nil
            }
            let out = AlProcess.run(binPath, args: ["\(rounds)"], timeoutSeconds: min(timeoutSeconds, 30))
            guard !out.timedOut, out.status == 0 else { return nil }

            var warmSamples: [Double] = []
            var coldSamples: [Double] = []
            for line in out.stdout.split(separator: "\n") {
                let parts = line.split(separator: " ")
                guard parts.count == 2, let ns = Double(parts[1]) else { continue }
                if parts[0] == "W" { warmSamples.append(ns) }
                if parts[0] == "C" { coldSamples.append(ns) }
            }
            guard !warmSamples.isEmpty, !coldSamples.isEmpty else { return nil }
            return InterleavedBenchResult(
                warm: PerformanceStats.summarize(samplesNs: warmSamples),
                cold: PerformanceStats.summarize(samplesNs: coldSamples)
            )
        }
    }

    private func appendTailMetrics(prefix: String, summary: TailLatencySummary, into metrics: inout [CheckMetric]) {
        metrics.append(CheckMetric(name: "\(prefix)_p50_ns", value: summary.p50Ns, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_p95_ns", value: summary.p95Ns, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_p99_ns", value: summary.p99Ns, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_p999_ns", value: summary.p999Ns, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_max_ns", value: summary.maxNs, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_spread", value: summary.spreadRatio, unit: "ratio"))
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}

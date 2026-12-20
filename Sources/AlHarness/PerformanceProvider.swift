internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlProcess
internal import Foundation

/// Axis E — Performance, Tail Latency & Optimization Transparency:
/// - Collects real structured compiler `--opt-notes` (`LLVMEmitter.collectOptimizationDeclineNotes`) +
///   single-thread atomic demotion eligibility (`LLVMEmitter.isProvablySingleThreaded`).
/// - Runs `-O3` interleaved benchmarks across BOTH large warm (256 KiB) & tiny cold (4 KiB) scan kernels
///   PLUS a branch/state-machine byte-class parser kernel, recording `p50/p95/p99/p99.9/max`, 95% bootstrap CI,
///   throughput (`MB/s`), tail amplification (`p99/p50`), and `vm.loadavg` noise gating.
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
        let optStats = collectCompilerOptTelemetry(files: files)
        metrics.append(
            CheckMetric(
                name: "opt_declines",
                value: Double(optStats.declines),
                unit: "count",
                limit: Double(target.thresholds.maxOptDeclines)
            )
        )
        metrics.append(
            CheckMetric(
                name: "atomic_demotion_eligible_modules",
                value: Double(optStats.singleThreadedModules),
                unit: "count"
            )
        )
        if optStats.declines > target.thresholds.maxOptDeclines {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisE.optDeclineBudget",
                    severity: .error,
                    file: target.paths.first ?? "harness.toml",
                    message:
                        "compiler optimization declines \(optStats.declines) exceed max_opt_declines=\(target.thresholds.maxOptDeclines)"
                )
            )
        }

        let rounds = context.profile == .full ? 25 : 9
        recordKernelBenchmarks(
            rounds: rounds,
            quiet: quiet,
            target: target,
            timeoutSeconds: context.timeoutSeconds,
            metrics: &metrics,
            findings: &findings
        )

        let hasErrors = findings.contains { $0.severity == .error }
        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: hasErrors ? .fail : .pass,
                durationMs: elapsedMs(since: start),
                summary:
                    "opt_declines=\(optStats.declines)/\(target.thresholds.maxOptDeclines), single_thread_demote=\(optStats.singleThreadedModules), rounds=\(rounds), loadavg=\(String(format: "%.2f", context.host.loadAvg1m))",
                metrics: metrics,
                findings: findings
            )
        ]
    }

    private func recordKernelBenchmarks(
        rounds: Int,
        quiet: Bool,
        target: HarnessTargetSpec,
        timeoutSeconds: Int,
        metrics: inout [CheckMetric],
        findings: inout [CheckFinding]
    ) {
        guard let bench = runInterleavedKernels(rounds: rounds, timeoutSeconds: timeoutSeconds) else {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisE.benchBuildFailed",
                    severity: .error,
                    file: "Benchmarks/kernels.al",
                    message: "interleaved release kernel benchmark failed to compile or execute"
                )
            )
            return
        }
        appendTailMetrics(prefix: "warm_256k", bytes: 262_144, summary: bench.warm, into: &metrics)
        appendTailMetrics(prefix: "cold_4k", bytes: 4_096, summary: bench.cold, into: &metrics)
        appendTailMetrics(prefix: "parser_16k", bytes: 16_384, summary: bench.parser, into: &metrics)
        if quiet && bench.warm.tailAmplification > target.thresholds.maxTailAmplification {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisE.tailAmplification",
                    severity: .error,
                    file: "Benchmarks/kernels.al",
                    message: String(
                        format: "warm_256k p99/p50 tail amplification %.2fx exceeds %.2fx",
                        bench.warm.tailAmplification,
                        target.thresholds.maxTailAmplification
                    )
                )
            )
        }
    }

    private struct OptTelemetry {
        let declines: Int
        let singleThreadedModules: Int
    }

    private func collectCompilerOptTelemetry(files: [String]) -> OptTelemetry {
        var declines = 0
        var singleThread = 0
        for path in files {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let resolved = ModuleLoader.resolve(parsed, filePath: path)
            let checked = Checker.check(resolved)
            guard checked.isValid else { continue }
            if LLVMEmitter.isProvablySingleThreaded(checked) { singleThread += 1 }
            let notes = LLVMEmitter.collectOptimizationDeclineNotes(
                checked,
                platform: .host,
                wholeProgram: true,
                splitSecretsForDMP: true
            )
            declines += notes.count
        }
        return OptTelemetry(declines: declines, singleThreadedModules: singleThread)
    }

    private struct InterleavedBenchResult {
        let warm: TailLatencySummary
        let cold: TailLatencySummary
        let parser: TailLatencySummary
    }

    private static let benchKernelSource = """
        proven mod harness.bench_kernels
        pub fun sumBytes(_ ptr: Span<u8>) -> u64
        spec {
            effects no_alloc, no_recursion
        } {
            var acc: u64 = 0
            for i in 0..ptr.count {
                acc = acc +% (ptr[i] as u64)
            }
            acc
        }

        pub fun countStructural(_ ptr: Span<u8>) -> u64
        spec {
            effects no_alloc, no_recursion
        } {
            var hits: u64 = 0
            var inStr: u64 = 0
            for i in 0..ptr.count {
                let b: u8 = ptr[i]
                if b == 34 {
                    inStr = inStr ^ 1
                } else {
                    if inStr == 0 && (b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44) {
                        hits = hits +% 1
                    }
                }
            }
            hits
        }
        """

    private static let interleavedDriverC = """
        #include <stdint.h>
        #include <stdio.h>
        #include <stdlib.h>
        #include <time.h>

        extern uint64_t sumBytes(const uint8_t *ptr, size_t count);
        extern uint64_t countStructural(const uint8_t *ptr, size_t count);

        static uint64_t now_ns(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC, &ts);
            return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
        }

        int main(int argc, char **argv) {
            int rounds = argc > 1 ? atoi(argv[1]) : 9;
            size_t warm_sz = 262144, cold_sz = 4096, parse_sz = 16384;
            uint8_t *wb = (uint8_t *)malloc(warm_sz);
            uint8_t *cb = (uint8_t *)malloc(cold_sz);
            uint8_t *pb = (uint8_t *)malloc(parse_sz);
            if (!wb || !cb || !pb) return 2;
            const char *sample = "{\\"id\\":42,\\"items\\":[1,2,3],\\"ok\\":true}";
            for (size_t i = 0; i < warm_sz; ++i) wb[i] = (uint8_t)(i * 31u + 7u);
            for (size_t i = 0; i < cold_sz; ++i) cb[i] = (uint8_t)(i * 17u + 3u);
            for (size_t i = 0; i < parse_sz; ++i) pb[i] = (uint8_t)sample[i % 34];
            volatile uint64_t sink = sumBytes(wb, warm_sz) + countStructural(pb, parse_sz);
            for (int r = 0; r < rounds; ++r) {
                uint64_t t0 = now_ns(); sink += sumBytes(wb, warm_sz); uint64_t t1 = now_ns();
                uint64_t t2 = now_ns(); for (int c = 0; c < 64; ++c) sink += sumBytes(cb, cold_sz); uint64_t t3 = now_ns();
                uint64_t t4 = now_ns(); for (int p = 0; p < 16; ++p) sink += countStructural(pb, parse_sz); uint64_t t5 = now_ns();
                printf("W %.2f\\nC %.2f\\nP %.2f\\n", (double)(t1 - t0), (double)(t3 - t2) / 64.0, (double)(t5 - t4) / 16.0);
            }
            free(wb); free(cb); free(pb);
            return sink == 0 ? 1 : 0;
        }
        """

    private func runInterleavedKernels(rounds: Int, timeoutSeconds: Int) -> InterleavedBenchResult? {
        guard let parsed = try? Parser.parse(Self.benchKernelSource) else { return nil }
        let checked = Checker.check(parsed)
        guard checked.isValid else { return nil }
        let llvmIR = LLVMEmitter.emit(checked, wholeProgram: true)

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

            var warm: [Double] = []
            var cold: [Double] = []
            var parser: [Double] = []
            for line in out.stdout.split(separator: "\n") {
                let parts = line.split(separator: " ")
                guard parts.count == 2, let ns = Double(parts[1]) else { continue }
                if parts[0] == "W" { warm.append(ns) }
                if parts[0] == "C" { cold.append(ns) }
                if parts[0] == "P" { parser.append(ns) }
            }
            guard !warm.isEmpty, !cold.isEmpty, !parser.isEmpty else { return nil }
            return InterleavedBenchResult(
                warm: PerformanceStats.summarize(samplesNs: warm),
                cold: PerformanceStats.summarize(samplesNs: cold),
                parser: PerformanceStats.summarize(samplesNs: parser)
            )
        }
    }

    private func appendTailMetrics(
        prefix: String,
        bytes: Int,
        summary: TailLatencySummary,
        into metrics: inout [CheckMetric]
    ) {
        let mbps = PerformanceStats.throughputMBPerSec(bytes: bytes, latencyNs: summary.p50Ns)
        metrics.append(CheckMetric(name: "\(prefix)_p50_ns", value: summary.p50Ns, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_p95_ns", value: summary.p95Ns, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_p99_ns", value: summary.p99Ns, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_p999_ns", value: summary.p999Ns, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_max_ns", value: summary.maxNs, unit: "ns"))
        metrics.append(CheckMetric(name: "\(prefix)_tail_amp", value: summary.tailAmplification, unit: "x"))
        metrics.append(CheckMetric(name: "\(prefix)_mb_per_sec", value: mbps, unit: "MB/s"))
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}

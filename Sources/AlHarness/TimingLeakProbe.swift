internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlProcess
internal import Foundation

/// Result of an empirical compiled-binary Welch's t-test timing probe (`dudect`-style;
/// Reparaz et al. / Gerlach, Pietsch & Schwarz, LNCS 2026 *Do Compilers Break Constant-Time Guarantees?*).
public struct TimingLeakOutcome: Sendable, Equatable {
    public let absWelchT: Double
    public let classAMeanNs: Double
    public let classBMeanNs: Double
    public let sampleCountPerClass: Int
    public let passed: Bool
    public let detail: String

    public init(
        absWelchT: Double,
        classAMeanNs: Double,
        classBMeanNs: Double,
        sampleCountPerClass: Int,
        passed: Bool,
        detail: String
    ) {
        self.absWelchT = absWelchT
        self.classAMeanNs = classAMeanNs
        self.classBMeanNs = classBMeanNs
        self.sampleCountPerClass = sampleCountPerClass
        self.passed = passed
        self.detail = detail
    }
}

/// Compiles an `al` buffer-comparison function at `-O3` with `splitSecretsForDMP: true` and runs
/// P-core pinned (`QOS_CLASS_USER_INTERACTIVE`), randomized `AB`/`BA` interleaved `dudect` timing trials
/// across 5 quantile crops (`{50%, 75%, 90%, 95%, 99%}`) with strict `max |t| < 4.5` (`AL-SEC-08`).
public enum TimingLeakProbe {
    public static let ctCompareSource = """
        proven mod harness.ct_probe
        pub fun cmpBytes(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret u8
        spec {
            effects constant_time
            requires a.count == b.count
        } {
            var acc: secret u8 = 0
            for i in 0..a.count {
                acc = acc | (a[i] ^ b[i])
            }
            acc
        }
        """

    public static let leakyCompareSource = """
        safe mod harness.leaky_probe
        pub fun cmpBytes(_ a: Span<u8>, _ b: Span<u8>) -> u8
        spec {
            requires a.count == b.count
        } {
            for i in 0..a.count {
                if a[i] != b[i] {
                    return 1
                }
            }
            0
        }
        """

    /// P-core pinned (`pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE)` on Darwin) +
    /// deterministic PRNG-randomized `AB`/`BA` class order driver (`AL-SEC-08`).
    private static let probeDriverC = """
        #include <stdint.h>
        #include <stdio.h>
        #include <stdlib.h>
        #include <string.h>
        #include <time.h>
        #if defined(__APPLE__)
        #include <pthread/qos.h>
        #endif

        extern uint8_t cmpBytes(const uint8_t *a, size_t alen, const uint8_t *b, size_t blen);

        static uint64_t now_ns(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
            return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
        }

        static uint64_t xorshift64(uint64_t *s) {
            uint64_t x = *s;
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            *s = x;
            return x;
        }

        int main(int argc, char **argv) {
        #if defined(__APPLE__)
            pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
        #endif
            int trials = argc > 1 ? atoi(argv[1]) : 400;
            size_t len = 16384;
            int inner = 16;
            uint8_t *a = (uint8_t *)malloc(len);
            uint8_t *b_eq = (uint8_t *)malloc(len);
            uint8_t *b_ne = (uint8_t *)malloc(len);
            if (!a || !b_eq || !b_ne) return 2;
            for (size_t i = 0; i < len; ++i) {
                uint8_t v = (uint8_t)((i * 73u + 19u) & 0xFFu);
                a[i] = v;
                b_eq[i] = v;
                b_ne[i] = v;
            }
            b_ne[0] ^= 0xFFu;
            volatile uint8_t sink = 0;
            for (int w = 0; w < 32; ++w) {
                sink ^= cmpBytes(a, len, b_eq, len);
                sink ^= cmpBytes(a, len, b_ne, len);
            }
            uint64_t rng = 0x9E3779B97F4A7C15ULL;
            for (int t = 0; t < trials; ++t) {
                int flip = (int)(xorshift64(&rng) & 1ULL);
                if (!flip) {
                    uint64_t t0 = now_ns();
                    for (int k = 0; k < inner; ++k) sink ^= cmpBytes(a, len, b_eq, len);
                    uint64_t t1 = now_ns();
                    uint64_t t2 = now_ns();
                    for (int k = 0; k < inner; ++k) sink ^= cmpBytes(a, len, b_ne, len);
                    uint64_t t3 = now_ns();
                    printf("A %.2f\\nB %.2f\\n", (double)(t1 - t0) / inner, (double)(t3 - t2) / inner);
                } else {
                    uint64_t t2 = now_ns();
                    for (int k = 0; k < inner; ++k) sink ^= cmpBytes(a, len, b_ne, len);
                    uint64_t t3 = now_ns();
                    uint64_t t0 = now_ns();
                    for (int k = 0; k < inner; ++k) sink ^= cmpBytes(a, len, b_eq, len);
                    uint64_t t1 = now_ns();
                    printf("A %.2f\\nB %.2f\\n", (double)(t1 - t0) / inner, (double)(t3 - t2) / inner);
                }
            }
            free(a);
            free(b_eq);
            free(b_ne);
            return (sink == 255) ? 0 : 0;
        }
        """

    private static func fail(_ detail: String) -> TimingLeakOutcome {
        TimingLeakOutcome(
            absWelchT: 999,
            classAMeanNs: 0,
            classBMeanNs: 0,
            sampleCountPerClass: 0,
            passed: false,
            detail: detail
        )
    }

    public static func run(
        source: String = ctCompareSource,
        trials: Int = 250,
        maxAbsT: Double = 4.5,
        timeoutSeconds: Int = 30
    ) -> TimingLeakOutcome {
        guard let parsed = try? Parser.parse(source) else { return fail("timing probe parse failed") }
        let checked = Checker.check(parsed)
        guard checked.isValid else { return fail("timing probe check failed") }
        let ir = LLVMEmitter.emit(checked, splitSecretsForDMP: true)
        return HarnessAtomicIO.withIsolatedTempDir(prefix: "al-ct-probe") { dir in
            let llPath = "\(dir)/probe.ll"
            let drvPath = "\(dir)/driver.c"
            let binPath = "\(dir)/probe"
            guard (try? HarnessAtomicIO.writeAtomically(ir, toPath: llPath)) != nil,
                (try? HarnessAtomicIO.writeAtomically(probeDriverC, toPath: drvPath)) != nil
            else { return fail("failed writing timing probe files") }
            do {
                try LinkerDriver.linkExecutable(inputs: [llPath, drvPath], outputPath: binPath, optimization: "-O3")
            } catch {
                return fail("failed linking timing probe: \(error)")
            }
            let out = AlProcess.run(binPath, args: ["\(trials)"], timeoutSeconds: timeoutSeconds)
            guard !out.timedOut, out.status == 0 else { return fail("timing probe execution failed") }
            return evaluateOutput(out.stdout, maxAbsT: maxAbsT)
        }
    }

    /// Evaluates 5 `dudect` upper-tail crops (`{50%, 75%, 90%, 95%, 99%}`) and reports the worst-case `max |t|`
    /// across all crops so heavy-tailed OS/scheduler noise cannot blind genuine leaks (`AL-SEC-08` / `METH-01`).
    private static func evaluateOutput(_ stdout: String, maxAbsT: Double) -> TimingLeakOutcome {
        var classA: [Double] = []
        var classB: [Double] = []
        for line in stdout.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let ns = Double(parts[1]) else { continue }
            if parts[0] == "A" { classA.append(ns) }
            if parts[0] == "B" { classB.append(ns) }
        }
        let crops: [Double] = [0.50, 0.75, 0.90, 0.95, 0.99]
        var maxT = 0.0
        for ratio in crops {
            let ta = PerformanceStats.cropUpperTail(classA, keepRatio: ratio)
            let tb = PerformanceStats.cropUpperTail(classB, keepRatio: ratio)
            let tVal = abs(PerformanceStats.welchTStatistic(ta, tb))
            if tVal > maxT { maxT = tVal }
        }
        let trimmedA = PerformanceStats.cropUpperTail(classA, keepRatio: 0.90)
        let trimmedB = PerformanceStats.cropUpperTail(classB, keepRatio: 0.90)
        let meanA = PerformanceStats.mean(trimmedA)
        let meanB = PerformanceStats.mean(trimmedB)
        return TimingLeakOutcome(
            absWelchT: maxT,
            classAMeanNs: meanA,
            classBMeanNs: meanB,
            sampleCountPerClass: min(trimmedA.count, trimmedB.count),
            passed: maxT < maxAbsT,
            detail: String(
                format: "max|t|(5-crop)=%.2f (limit %.1f), equal=%.1fns, diff0=%.1fns",
                maxT,
                maxAbsT,
                meanA,
                meanB
            )
        )
    }
}

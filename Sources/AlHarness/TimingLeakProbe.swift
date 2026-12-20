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

/// Compiles an `al` buffer-comparison function at `-O3` with `splitSecretsForDMP: true` and runs interleaved
/// Class-A (all-equal) vs Class-B (first-byte-differs) timing trials to detect compiler-introduced early-exit leaks.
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

    private static let probeDriverC = """
        #include <stdint.h>
        #include <stdio.h>
        #include <stdlib.h>
        #include <string.h>
        #include <time.h>

        extern uint8_t cmpBytes(const uint8_t *a, size_t alen, const uint8_t *b, size_t blen);

        static uint64_t now_ns(void) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC, &ts);
            return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
        }

        int main(int argc, char **argv) {
            int trials = argc > 1 ? atoi(argv[1]) : 80;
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
            sink ^= cmpBytes(a, len, b_eq, len);
            sink ^= cmpBytes(a, len, b_ne, len);
            for (int t = 0; t < trials; ++t) {
                uint64_t t0 = now_ns();
                for (int k = 0; k < inner; ++k) sink ^= cmpBytes(a, len, b_eq, len);
                uint64_t t1 = now_ns();
                uint64_t t2 = now_ns();
                for (int k = 0; k < inner; ++k) sink ^= cmpBytes(a, len, b_ne, len);
                uint64_t t3 = now_ns();
                printf("A %.2f\\nB %.2f\\n", (double)(t1 - t0) / inner, (double)(t3 - t2) / inner);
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
        trials: Int = 60,
        maxAbsT: Double = 10.0,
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

    private static func evaluateOutput(_ stdout: String, maxAbsT: Double) -> TimingLeakOutcome {
        var classA: [Double] = []
        var classB: [Double] = []
        for line in stdout.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let ns = Double(parts[1]) else { continue }
            if parts[0] == "A" { classA.append(ns) }
            if parts[0] == "B" { classB.append(ns) }
        }
        let trimmedA = PerformanceStats.cropUpperTail(classA, keepRatio: 0.90)
        let trimmedB = PerformanceStats.cropUpperTail(classB, keepRatio: 0.90)
        let absT = abs(PerformanceStats.welchTStatistic(trimmedA, trimmedB))
        let meanA = PerformanceStats.mean(trimmedA)
        let meanB = PerformanceStats.mean(trimmedB)
        return TimingLeakOutcome(
            absWelchT: absT,
            classAMeanNs: meanA,
            classBMeanNs: meanB,
            sampleCountPerClass: min(trimmedA.count, trimmedB.count),
            passed: absT < maxAbsT,
            detail: String(format: "|t|=%.2f (limit %.1f), equal=%.1fns, diff0=%.1fns", absT, maxAbsT, meanA, meanB)
        )
    }
}

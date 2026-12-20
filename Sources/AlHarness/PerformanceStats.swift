internal import Foundation

/// Tail-first distribution summary with Kalibera-Jones 95% bootstrap CI and tail amplification (`p99/p50`).
public struct TailLatencySummary: Codable, Sendable, Equatable {
    public let sampleCount: Int
    public let minNs: Double
    public let p50Ns: Double
    public let p95Ns: Double
    public let p99Ns: Double
    public let p999Ns: Double
    public let maxNs: Double
    public let spreadRatio: Double
    public let tailAmplification: Double
    public let ci95LowNs: Double
    public let ci95HighNs: Double

    public init(
        sampleCount: Int,
        minNs: Double,
        p50Ns: Double,
        p95Ns: Double,
        p99Ns: Double,
        p999Ns: Double,
        maxNs: Double,
        spreadRatio: Double,
        tailAmplification: Double = 1.0,
        ci95LowNs: Double = 0.0,
        ci95HighNs: Double = 0.0
    ) {
        self.sampleCount = sampleCount
        self.minNs = minNs
        self.p50Ns = p50Ns
        self.p95Ns = p95Ns
        self.p99Ns = p99Ns
        self.p999Ns = p999Ns
        self.maxNs = maxNs
        self.spreadRatio = spreadRatio
        self.tailAmplification = tailAmplification
        self.ci95LowNs = ci95LowNs
        self.ci95HighNs = ci95HighNs
    }
}

/// Statistically rigorous performance & timing utilities (Kalibera & Jones ISMM 2013; Chen & Revels 2016;
/// Reparaz et al. / Gerlach et al. LNCS 2026 Welch's t-test).
public enum PerformanceStats {
    public static func summarize(samplesNs: [Double]) -> TailLatencySummary {
        guard !samplesNs.isEmpty else {
            return TailLatencySummary(
                sampleCount: 0,
                minNs: 0,
                p50Ns: 0,
                p95Ns: 0,
                p99Ns: 0,
                p999Ns: 0,
                maxNs: 0,
                spreadRatio: 0
            )
        }
        let sorted = samplesNs.sorted()
        let p50 = percentile(sorted, 0.50)
        let p99 = percentile(sorted, 0.99)
        let minV = sorted[0]
        let maxV = sorted[sorted.count - 1]
        let spread = p50 > 0 ? (maxV - minV) / p50 : 0.0
        let tailAmp = p50 > 0 ? (p99 / p50) : 1.0
        let (ciLow, ciHigh) = bootstrapMedianCI95(samples: samplesNs)
        return TailLatencySummary(
            sampleCount: sorted.count,
            minNs: minV,
            p50Ns: p50,
            p95Ns: percentile(sorted, 0.95),
            p99Ns: p99,
            p999Ns: percentile(sorted, 0.999),
            maxNs: maxV,
            spreadRatio: spread,
            tailAmplification: tailAmp,
            ci95LowNs: ciLow,
            ci95HighNs: ciHigh
        )
    }

    public static func percentile(_ sorted: [Double], _ q: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let clamped = min(1.0, max(0.0, q))
        let rank = Int(ceil(clamped * Double(sorted.count))) - 1
        let idx = min(sorted.count - 1, max(0, rank))
        return sorted[idx]
    }

    public static func mean(_ samples: [Double]) -> Double {
        guard !samples.isEmpty else { return 0 }
        return samples.reduce(0.0, +) / Double(samples.count)
    }

    public static func sampleVariance(_ samples: [Double]) -> Double {
        guard samples.count >= 2 else { return 0 }
        let m = mean(samples)
        let sumSq = samples.reduce(0.0) { acc, x in
            let d = x - m
            return acc + d * d
        }
        return sumSq / Double(samples.count - 1)
    }

    /// Crops the upper tail (`keepRatio` in 0..1) to remove OS preemption outliers before Welch's t-test.
    public static func cropUpperTail(_ samples: [Double], keepRatio: Double = 0.90) -> [Double] {
        guard samples.count > 4 else { return samples }
        let sorted = samples.sorted()
        let keep = max(2, Int(Double(sorted.count) * keepRatio))
        return Array(sorted.prefix(keep))
    }

    /// Computes Welch's unequal-variances two-sample t-statistic (used for CT leakage & regression significance).
    public static func welchTStatistic(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count >= 2, b.count >= 2 else { return 0 }
        let meanA = mean(a)
        let meanB = mean(b)
        let varA = sampleVariance(a)
        let varB = sampleVariance(b)
        let se = sqrt(varA / Double(a.count) + varB / Double(b.count))
        guard se > 1e-12 else { return abs(meanA - meanB) > 1e-12 ? 999.0 : 0.0 }
        return (meanA - meanB) / se
    }

    /// Deterministic seeded percentile bootstrap 95% confidence interval for the median (Kalibera & Jones, ISMM 2013).
    public static func bootstrapMedianCI95(
        samples: [Double],
        resamples: Int = 200,
        seed: UInt64 = 0x5EED_C195_A100
    ) -> (low: Double, high: Double) {
        guard samples.count >= 2 else {
            let v = samples.first ?? 0
            return (v, v)
        }
        var rng = seed
        var medians: [Double] = []
        medians.reserveCapacity(resamples)
        let n = samples.count
        var draw = [Double](repeating: 0, count: n)
        for _ in 0 ..< resamples {
            for i in 0 ..< n {
                rng &+= 0x9E37_79B9_7F4A_7C15
                var z = rng
                z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                let idx = Int((z ^ (z >> 31)) % UInt64(n))
                draw[i] = samples[idx]
            }
            let s = draw.sorted()
            medians.append(percentile(s, 0.50))
        }
        medians.sort()
        return (percentile(medians, 0.025), percentile(medians, 0.975))
    }

    /// Throughput in MB/s given `bytes` processed in `latencyNs`.
    public static func throughputMBPerSec(bytes: Int, latencyNs: Double) -> Double {
        guard latencyNs > 0, bytes > 0 else { return 0 }
        return (Double(bytes) / 1_048_576.0) / (latencyNs / 1e9)
    }

    public static func isHostQuiet(host: HostTelemetry, maxLoadRatio: Double) -> Bool {
        let ceiling = Double(max(1, host.coreCount)) * max(0.1, maxLoadRatio)
        return host.loadAvg1m < ceiling
    }

    public static func didRegress(
        baselineNs: Double,
        currentNs: Double,
        maxRegressionRatio: Double
    ) -> Bool {
        guard baselineNs > 0 else { return false }
        return ((currentNs - baselineNs) / baselineNs) > maxRegressionRatio
    }
}

internal import Foundation

/// Tail-first distribution summary (never gate on median alone; §TAIL compliant).
public struct TailLatencySummary: Codable, Sendable, Equatable {
    public let sampleCount: Int
    public let minNs: Double
    public let p50Ns: Double
    public let p95Ns: Double
    public let p99Ns: Double
    public let p999Ns: Double
    public let maxNs: Double
    public let spreadRatio: Double

    public init(
        sampleCount: Int,
        minNs: Double,
        p50Ns: Double,
        p95Ns: Double,
        p99Ns: Double,
        p999Ns: Double,
        maxNs: Double,
        spreadRatio: Double
    ) {
        self.sampleCount = sampleCount
        self.minNs = minNs
        self.p50Ns = p50Ns
        self.p95Ns = p95Ns
        self.p99Ns = p99Ns
        self.p999Ns = p999Ns
        self.maxNs = maxNs
        self.spreadRatio = spreadRatio
    }
}

/// Pure statistical & noise-gating utilities for Axis E performance benchmarks.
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
        let minV = sorted[0]
        let maxV = sorted[sorted.count - 1]
        let spread = p50 > 0 ? (maxV - minV) / p50 : 0.0
        return TailLatencySummary(
            sampleCount: sorted.count,
            minNs: minV,
            p50Ns: p50,
            p95Ns: percentile(sorted, 0.95),
            p99Ns: percentile(sorted, 0.99),
            p999Ns: percentile(sorted, 0.999),
            maxNs: maxV,
            spreadRatio: spread
        )
    }

    public static func percentile(_ sorted: [Double], _ q: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let clamped = min(1.0, max(0.0, q))
        let rank = Int(ceil(clamped * Double(sorted.count))) - 1
        let idx = min(sorted.count - 1, max(0, rank))
        return sorted[idx]
    }

    /// Returns `true` when host load is quiet enough for valid tail comparisons (`loadavg < coreCount * maxLoadRatio`).
    public static func isHostQuiet(host: HostTelemetry, maxLoadRatio: Double) -> Bool {
        let ceiling = Double(max(1, host.coreCount)) * max(0.1, maxLoadRatio)
        return host.loadAvg1m < ceiling
    }

    /// Evaluates whether `currentP99` regressed past `baselineP99 * (1 + maxRegressionRatio)`.
    public static func didRegress(
        baselineNs: Double,
        currentNs: Double,
        maxRegressionRatio: Double
    ) -> Bool {
        guard baselineNs > 0 else { return false }
        return ((currentNs - baselineNs) / baselineNs) > maxRegressionRatio
    }
}

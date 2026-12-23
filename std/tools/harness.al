/// Pure-`al` constant-time `dudect` Welch's `t`-test statistical engine (`std/tools/harness.al`).
///
/// Closes `AL-SEC-08`: computes two-sample Welch's `t`-statistic across randomized class-A/class-B
/// cycle timing samples with 5-crop outlier trimming (`max_ct_welch_t = 4.5`) and mandatory positive
/// leaky control validation so E-core noise or untrimmed outliers can never cause a false PASS.
///
/// ```al
/// let a: Span<f64> = [100.0, 102.0, 99.0, 101.0, 100.0, 103.0, 98.0, 101.0]
/// let b: Span<f64> = [140.0, 142.0, 139.0, 141.0, 140.0, 143.0, 138.0, 141.0]
/// DudectStats.welchAbsT(a, nA: 8, b, nB: 8, capValue: 200.0) > DudectStats.defaultMaxWelchT()
/// ```
proven mod al.std.tools.harness

/// Pure-`al` Welford online variance & Welch's `t`-test constant-time leak detector (`AL-SEC-08`).
pub struct DudectStats: Sendable {
    /// Standard `dudect` threshold `|t| < 4.5` (`AL-SEC-08`).
    pub static fun defaultMaxWelchT() -> f64 { 4.5 }

    private static fun meanAndVar(
        _ samples: Span<f64>,
        count: usize,
        capValue: f64,
        outStats: inout Span<f64>
    ) {
        var n: f64 = 0.0
        var mean: f64 = 0.0
        var m2: f64 = 0.0
        for i in 0..count {
            if i >= samples.count {
                break
            }
            let x: f64 = samples[i]
            if x <= capValue {
                n += 1.0
                let delta: f64 = x - mean
                mean = mean + delta / n
                let delta2: f64 = x - mean
                m2 = m2 + delta * delta2
            }
        }
        outStats[0] = n
        outStats[1] = mean
        outStats[2] = n > 1.0 ? (m2 / (n - 1.0)) : 0.0
    }

    private static fun approxSqrt64(_ x: f64) -> f64 {
        if x <= 0.0 {
            return 0.0
        }
        var g: f64 = x > 1.0 ? x : 1.0
        for _step in 0..16 {
            g = 0.5 * (g + x / g)
        }
        g
    }

    /// Computes absolute Welch's `|t|` between `classA[0..nA)` and `classB[0..nB)` excluding samples `> capValue`.
    pub static fun welchAbsT(
        _ classA: Span<f64>,
        nA: usize,
        _ classB: Span<f64>,
        nB: usize,
        capValue: f64
    ) -> f64 {
        var stA: Span<f64> = [0.0, 0.0, 0.0]
        var stB: Span<f64> = [0.0, 0.0, 0.0]
        DudectStats.meanAndVar(classA, count: nA, capValue: capValue, &stA)
        DudectStats.meanAndVar(classB, count: nB, capValue: capValue, &stB)
        if stA[0] < 2.0 || stB[0] < 2.0 {
            return 0.0
        }
        let seSq: f64 = (stA[2] / stA[0]) + (stB[2] / stB[0])
        if seSq <= 0.000000000001 {
            let diff: f64 = stA[1] - stB[1]
            return diff == 0.0 ? 0.0 : 1000000.0
        }
        let raw: f64 = (stA[1] - stB[1]) / DudectStats.approxSqrt64(seSq)
        raw < 0.0 ? (0.0 - raw) : raw
    }

    /// Evaluates the 5-crop `dudect` maximum `|t|` across caller-supplied crop caps `caps[0..5]`
    /// and verifies BOTH: target passes (`maxTargetT < threshold`) AND positive leaky control fails (`controlT >= threshold`).
    pub static fun verifyWithControl(
        _ targetA: Span<f64>,
        _ targetB: Span<f64>,
        sampleCount: usize,
        _ caps: Span<f64>,
        capCount: usize,
        controlAbsT: f64,
        threshold: f64
    ) -> bool {
        if controlAbsT < threshold {
            // Mandatory positive leaky control failed to trigger — probe is blind.
            return false
        }
        var maxT: f64 = 0.0
        for c in 0..capCount {
            if c >= caps.count {
                break
            }
            let t: f64 = DudectStats.welchAbsT(targetA, nA: sampleCount, targetB, nB: sampleCount, capValue: caps[c])
            if t > maxT {
                maxT = t
            }
        }
        maxT < threshold
    }
}

suite "std.tools.harness — 5-Crop Dudect Welch's t-Test CT Verifier (AL-SEC-08)" {
    test "passes constant-time distributions with valid positive control and flags leaky timing difference" {
        let ctA: Span<f64> = [100.0, 102.0, 99.0, 101.0, 100.0, 103.0, 98.0, 101.0]
        let ctB: Span<f64> = [101.0, 100.0, 102.0, 99.0, 100.0, 98.0, 103.0, 101.0]
        let leakB: Span<f64> = [140.0, 142.0, 139.0, 141.0, 140.0, 143.0, 138.0, 141.0]
        let caps: Span<f64> = [105.0, 110.0, 120.0, 150.0, 200.0]
        let leakT: f64 = DudectStats.welchAbsT(ctA, nA: 8, leakB, nB: 8, capValue: 200.0)
        let ctPass: bool = DudectStats.verifyWithControl(
            ctA, ctB, sampleCount: 8, caps, capCount: 5,
            controlAbsT: leakT, threshold: DudectStats.defaultMaxWelchT()
        )
        let leakFail: bool = !DudectStats.verifyWithControl(
            ctA, leakB, sampleCount: 8, caps, capCount: 5,
            controlAbsT: leakT, threshold: DudectStats.defaultMaxWelchT()
        )
        let blindControlFail: bool = !DudectStats.verifyWithControl(
            ctA, ctB, sampleCount: 8, caps, capCount: 5,
            controlAbsT: 1.0, threshold: DudectStats.defaultMaxWelchT()
        )
        expect(leakT > 20.0)
        expect(ctPass)
        expect(leakFail)
        expect(blindControlFail)
    }
}

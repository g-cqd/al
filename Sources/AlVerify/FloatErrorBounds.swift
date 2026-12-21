/// Subnormal handling policy parameterized per `(target_arch, fp_format)` (`AL-SEC-06` / Round G).
///
/// Live hardware experiments on Apple M2 Pro Metal GPU (`Metal 32023.922`) proved that `f32` flushes
/// subnormals to zero (`2^-126` floor) even under `-fno-fast-math`, while `f16` preserves gradual
/// subnormals (`2^-24` floor). Verifiers MUST select the target-specific subnormal policy rather than
/// assuming IEEE-754 gradual underflow everywhere!
public enum SubnormalPolicy: Sendable, Equatable {
    /// Standard IEEE-754 gradual underflow (`2^-24` for `f16`, `2^-149` for `f32`, `2^-1074` for `f64`).
    case ieeeGradual
    /// Hardware flush-to-zero (`--ftz` / Metal AGX `f32` / CUDA `--ftz=true`):
    /// raises absolute underflow floor to smallest normal (`2^-14` for `f16`, `2^-126` for `f32`, `2^-1022` for `f64`).
    case flushToZero
}

/// Sound IEEE-754 interval & rounding error bound analyzer modeled on **FloatLib** (Lean 4, 2026)
/// and **VCFloat2** (Appel & Kellison, CPP 2024), hardened with outward-rounded `nextDown`/`nextUp`
/// endpoints and per-target `SubnormalPolicy` (`AL-SEC-06`).
public enum FloatPrecision: Sendable, Equatable {
    case f16
    case f32
    case f64

    /// Unit roundoff $u = 2^{-p}$ (IEEE-754 round-to-nearest-even relative error bound).
    public var unitRoundoff: Double {
        switch self {
            case .f16: return 0x1p-11  // 2^-11
            case .f32: return 0x1p-24  // 2^-24
            case .f64: return 0x1p-53  // 2^-53
        }
    }

    /// Smallest positive subnormal absolute floor $\eta$ under gradual underflow (backward-compatible default).
    public var underflowFloor: Double {
        underflowFloor(policy: .ieeeGradual)
    }

    /// Target-aware underflow error floor $\eta(\text{format}, \text{policy})$ (`AL-SEC-06`):
    /// under `.flushToZero`, any subnormal value `< minNormal` flushes to `0`, introducing up to `minNormal` error!
    public func underflowFloor(policy: SubnormalPolicy) -> Double {
        switch (self, policy) {
            case (.f16, .ieeeGradual): return 0x1p-24
            case (.f32, .ieeeGradual): return Double(Float.leastNonzeroMagnitude)  // 2^-149
            case (.f64, .ieeeGradual): return Double.leastNonzeroMagnitude  // 2^-1074
            case (.f16, .flushToZero): return 0x1p-14
            case (.f32, .flushToZero): return 0x1p-126
            case (.f64, .flushToZero): return 0x1p-1022
        }
    }
}

/// Rigorous enclosure of a floating-point value: outward-rounded real range `[lo, hi]` plus
/// outward-rounded accumulated absolute error `maxAbsError` (`AL-SEC-06`).
public struct FloatErrorInterval: Sendable, Equatable {
    public let lo: Double
    public let hi: Double
    public let maxAbsError: Double

    public init(lo: Double, hi: Double, maxAbsError: Double = 0.0) {
        self.lo = min(lo, hi)
        self.hi = max(lo, hi)
        self.maxAbsError = max(0.0, maxAbsError)
    }

    public var maxMagnitude: Double { max(abs(lo), abs(hi)) }
    public var isFinite: Bool { lo.isFinite && hi.isFinite && maxAbsError.isFinite }

    /// Outward-rounded lower bound `a + b` (always `<=` exact real sum even for `f64`).
    private static func addDown(_ a: Double, _ b: Double) -> Double { (a + b).nextDown }
    /// Outward-rounded upper bound `a + b` (always `>=` exact real sum even for `f64`).
    private static func addUp(_ a: Double, _ b: Double) -> Double { (a + b).nextUp }
    /// Outward-rounded lower bound `a * b`.
    private static func mulDown(_ a: Double, _ b: Double) -> Double { (a * b).nextDown }
    /// Outward-rounded upper bound `a * b`.
    private static func mulUp(_ a: Double, _ b: Double) -> Double { (a * b).nextUp }

    /// Exact constant with zero initial rounding error.
    public static func exact(_ value: Double) -> FloatErrorInterval {
        FloatErrorInterval(lo: value, hi: value, maxAbsError: 0.0)
    }

    /// Sound IEEE-754 addition enclosure with outward-rounded endpoints & configurable `SubnormalPolicy`:
    /// $|\mathrm{fl}(a + b) - (a_{\text{real}} + b_{\text{real}})| \le e_a + e_b + u \cdot \max|a+b| + \eta(\text{policy})$.
    public static func add(
        _ a: FloatErrorInterval,
        _ b: FloatErrorInterval,
        precision: FloatPrecision,
        subnormalPolicy: SubnormalPolicy = .ieeeGradual
    ) -> FloatErrorInterval {
        let sumLo = addDown(a.lo, b.lo)
        let sumHi = addUp(a.hi, b.hi)
        let mag = max(abs(sumLo), abs(sumHi))
        let roundErr = addUp(mulUp(precision.unitRoundoff, mag), precision.underflowFloor(policy: subnormalPolicy))
        let totalErr = addUp(addUp(a.maxAbsError, b.maxAbsError), roundErr)
        return FloatErrorInterval(lo: addDown(sumLo, -roundErr), hi: addUp(sumHi, roundErr), maxAbsError: totalErr)
    }

    /// Sound IEEE-754 multiplication enclosure with outward-rounded propagated + rounding error bound.
    public static func mul(
        _ a: FloatErrorInterval,
        _ b: FloatErrorInterval,
        precision: FloatPrecision,
        subnormalPolicy: SubnormalPolicy = .ieeeGradual
    ) -> FloatErrorInterval {
        let prodLo =
            [
                mulDown(a.lo, b.lo), mulDown(a.lo, b.hi), mulDown(a.hi, b.lo), mulDown(a.hi, b.hi)
            ]
            .min() ?? 0.0
        let prodHi =
            [
                mulUp(a.lo, b.lo), mulUp(a.lo, b.hi), mulUp(a.hi, b.lo), mulUp(a.hi, b.hi)
            ]
            .max() ?? 0.0
        let mag = max(abs(prodLo), abs(prodHi))
        let p1 = mulUp(a.maxMagnitude, b.maxAbsError)
        let p2 = mulUp(b.maxMagnitude, a.maxAbsError)
        let p3 = mulUp(a.maxAbsError, b.maxAbsError)
        let propagated = addUp(addUp(p1, p2), p3)
        let roundErr = addUp(mulUp(precision.unitRoundoff, mag), precision.underflowFloor(policy: subnormalPolicy))
        return FloatErrorInterval(
            lo: addDown(prodLo, -roundErr),
            hi: addUp(prodHi, roundErr),
            maxAbsError: addUp(propagated, roundErr)
        )
    }

    /// Sound fused multiply-add (`fma(a, b, c)`) with ONE single outward-rounded rounding step.
    public static func fma(
        _ a: FloatErrorInterval,
        _ b: FloatErrorInterval,
        _ c: FloatErrorInterval,
        precision: FloatPrecision,
        subnormalPolicy: SubnormalPolicy = .ieeeGradual
    ) -> FloatErrorInterval {
        let prodLo =
            [
                mulDown(a.lo, b.lo), mulDown(a.lo, b.hi), mulDown(a.hi, b.lo), mulDown(a.hi, b.hi)
            ]
            .min() ?? 0.0
        let prodHi =
            [
                mulUp(a.lo, b.lo), mulUp(a.lo, b.hi), mulUp(a.hi, b.lo), mulUp(a.hi, b.hi)
            ]
            .max() ?? 0.0
        let fmaLo = addDown(prodLo, c.lo)
        let fmaHi = addUp(prodHi, c.hi)
        let mag = max(abs(fmaLo), abs(fmaHi))
        let p1 = mulUp(a.maxMagnitude, b.maxAbsError)
        let p2 = mulUp(b.maxMagnitude, a.maxAbsError)
        let p3 = mulUp(a.maxAbsError, b.maxAbsError)
        let propagated = addUp(addUp(addUp(p1, p2), p3), c.maxAbsError)
        let roundErr = addUp(mulUp(precision.unitRoundoff, mag), precision.underflowFloor(policy: subnormalPolicy))
        return FloatErrorInterval(
            lo: addDown(fmaLo, -roundErr),
            hi: addUp(fmaHi, roundErr),
            maxAbsError: addUp(propagated, roundErr)
        )
    }

    /// Verifies a `Near(real, eps)` specification: `isFinite && maxAbsError <= tolerance`.
    public func satisfiesNear(tolerance: Double) -> Bool {
        isFinite && maxAbsError <= tolerance
    }
}

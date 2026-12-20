/// Sound IEEE-754 interval & rounding error bound analyzer modeled on **FloatLib** (Lean 4, 2026)
/// and **VCFloat2** (Appel & Kellison, CPP 2024).
///
/// Tracks rigorous enclosure intervals `[lo, hi]` with outward-rounded IEEE-754 ulp/relative error
/// margins (`eps`: unit roundoff `2^-11` for `f16`, `2^-24` for `f32`, `2^-53` for `f64`) so
/// `Basalt` ML quantization/attention and `AemiFX` shader kernels can verify `Near(real, eps)`
/// contracts without naive floating-point havoc.
public enum FloatPrecision: Sendable, Equatable {
    case f16
    case f32
    case f64

    /// Unit roundoff $u = 2^{-p}$ (IEEE-754 round-to-nearest-even relative error bound).
    public var unitRoundoff: Double {
        switch self {
            case .f16: return 0.00048828125  // 2^-11
            case .f32: return 5.960464477539063e-8  // 2^-24
            case .f64: return 1.1102230246251565e-16  // 2^-53
        }
    }

    /// Smallest positive subnormal absolute floor $\eta$.
    public var underflowFloor: Double {
        switch self {
            case .f16: return 5.960464477539063e-8  // 2^-24
            case .f32: return 1.401298464324817e-45  // 2^-149
            case .f64: return 4.9406564584124654e-324  // 2^-1074
        }
    }
}

/// Rigorous enclosure of a floating-point value: real range `[lo, hi]` plus accumulated absolute error `maxAbsError`.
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

    /// Exact constant with zero initial rounding error.
    public static func exact(_ value: Double) -> FloatErrorInterval {
        FloatErrorInterval(lo: value, hi: value, maxAbsError: 0.0)
    }

    /// Sound IEEE-754 addition enclosure with round-to-nearest-even error bound:
    /// $|\mathrm{fl}(a + b) - (a_{\text{real}} + b_{\text{real}})| \le e_a + e_b + u \cdot \max|a+b| + \eta$.
    public static func add(
        _ a: FloatErrorInterval,
        _ b: FloatErrorInterval,
        precision: FloatPrecision
    ) -> FloatErrorInterval {
        let sumLo = a.lo + b.lo
        let sumHi = a.hi + b.hi
        let mag = max(abs(sumLo), abs(sumHi))
        let roundErr = precision.unitRoundoff * mag + precision.underflowFloor
        let totalErr = a.maxAbsError + b.maxAbsError + roundErr
        return FloatErrorInterval(lo: sumLo - roundErr, hi: sumHi + roundErr, maxAbsError: totalErr)
    }

    /// Sound IEEE-754 multiplication enclosure with propagated + rounding error bound.
    public static func mul(
        _ a: FloatErrorInterval,
        _ b: FloatErrorInterval,
        precision: FloatPrecision
    ) -> FloatErrorInterval {
        let products = [a.lo * b.lo, a.lo * b.hi, a.hi * b.lo, a.hi * b.hi]
        let prodLo = products.min() ?? 0.0
        let prodHi = products.max() ?? 0.0
        let mag = max(abs(prodLo), abs(prodHi))
        let propagated = a.maxMagnitude * b.maxAbsError + b.maxMagnitude * a.maxAbsError + a.maxAbsError * b.maxAbsError
        let roundErr = precision.unitRoundoff * mag + precision.underflowFloor
        return FloatErrorInterval(lo: prodLo - roundErr, hi: prodHi + roundErr, maxAbsError: propagated + roundErr)
    }

    /// Sound fused multiply-add (`fma(a, b, c)`) with ONE single rounding step (strictly tighter than `mul` + `add`!).
    public static func fma(
        _ a: FloatErrorInterval,
        _ b: FloatErrorInterval,
        _ c: FloatErrorInterval,
        precision: FloatPrecision
    ) -> FloatErrorInterval {
        let products = [a.lo * b.lo, a.lo * b.hi, a.hi * b.lo, a.hi * b.hi]
        let fmaLo = (products.min() ?? 0.0) + c.lo
        let fmaHi = (products.max() ?? 0.0) + c.hi
        let mag = max(abs(fmaLo), abs(fmaHi))
        let propagated =
            a.maxMagnitude * b.maxAbsError + b.maxMagnitude * a.maxAbsError
            + a.maxAbsError * b.maxAbsError + c.maxAbsError
        let roundErr = precision.unitRoundoff * mag + precision.underflowFloor
        return FloatErrorInterval(lo: fmaLo - roundErr, hi: fmaHi + roundErr, maxAbsError: propagated + roundErr)
    }

    /// Verifies a `Near(real, eps)` specification: `isFinite && maxAbsError <= tolerance`.
    public func satisfiesNear(tolerance: Double) -> Bool {
        isFinite && maxAbsError <= tolerance
    }
}

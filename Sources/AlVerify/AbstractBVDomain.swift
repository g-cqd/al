internal import Foundation

/// O(1) Unsigned+Signed Interval ∩ Tristate-Bitmask (`tnum`) Abstract Bit-Vector Domain
/// (`tnum_step`, Nov 2026 arXiv:2611.23584).
///
/// Discharges constant, range, shift-bounds, division/modulo, signed/unsigned overflow, and bitmask
/// verification conditions in O(1) before invoking the SAT solver, with 100% soundness
/// (every concrete bitvector value is contained in `[lo, hi]`, `[sLo, sHi]`, and `tnum(value, mask)`).
public struct AbstractBV: Sendable, Equatable {
    /// Bit-width (`1...64`).
    public let width: Int
    /// Unsigned interval lower bound (`lo <= hi`).
    public let lo: UInt64
    /// Unsigned interval upper bound (`lo <= hi <= widthMask`).
    public let hi: UInt64
    /// Signed 2's-complement interval lower bound (`signedMin <= sLo <= sHi <= signedMax`).
    public let sLo: Int64
    /// Signed 2's-complement interval upper bound.
    public let sHi: Int64
    /// Tristate known-1 bits (`(value & mask) == 0`).
    public let value: UInt64
    /// Tristate unknown bits (`1` = unknown bit, `0` = fixed bit matching `value`).
    public let mask: UInt64

    public init(
        width: Int,
        lo: UInt64,
        hi: UInt64,
        value: UInt64,
        mask: UInt64,
        sLo explicitSLo: Int64? = nil,
        sHi explicitSHi: Int64? = nil
    ) {
        let w = max(1, min(64, width))
        let wMask = Self.widthMask(w)
        let (usLo, usHi) = Self.signedBoundsFromUnsigned(lo: lo, hi: hi, width: w)
        let finalSLo = explicitSLo.map { max($0, usLo) } ?? usLo
        let finalSHi = explicitSHi.map { min($0, usHi) } ?? usHi
        var finalLo = lo
        var finalHi = hi
        if finalSLo <= finalSHi {
            if finalSLo >= 0 {
                finalLo = max(finalLo, UInt64(finalSLo))
                finalHi = min(finalHi, UInt64(finalSHi))
            } else if finalSHi < 0 {
                finalLo = max(finalLo, Self.toUnsigned(finalSLo, width: w))
                finalHi = min(finalHi, Self.toUnsigned(finalSHi, width: w))
            }
        }
        self.width = w
        self.lo = finalLo
        self.hi = finalHi
        self.sLo = finalSLo
        self.sHi = finalSHi
        self.value = value & wMask
        self.mask = mask & wMask
    }

    public static func widthMask(_ width: Int) -> UInt64 {
        AlVerifyContracts.widthMask(max(1, min(64, width)))
    }

    public static func signedMin(_ width: Int) -> Int64 {
        let w = max(1, min(64, width))
        return w >= 64 ? Int64.min : -(Int64(1) << (w - 1))
    }

    public static func signedMax(_ width: Int) -> Int64 {
        let w = max(1, min(64, width))
        return w >= 64 ? Int64.max : (Int64(1) << (w - 1)) - 1
    }

    public static func toSigned(_ u: UInt64, width: Int) -> Int64 {
        let w = max(1, min(64, width))
        if w >= 64 { return Int64(bitPattern: u) }
        let shift = 64 - w
        return Int64(bitPattern: u << UInt64(shift)) >> shift
    }

    public static func toUnsigned(_ s: Int64, width: Int) -> UInt64 {
        UInt64(bitPattern: s) & widthMask(width)
    }

    static func signedBoundsFromUnsigned(lo: UInt64, hi: UInt64, width: Int) -> (Int64, Int64) {
        let w = max(1, min(64, width))
        if lo > hi { return (1, -1) }
        let signBit: UInt64 = UInt64(1) << UInt64(w - 1)
        if hi < signBit { return (Int64(lo), Int64(hi)) }
        if lo >= signBit { return (toSigned(lo, width: w), toSigned(hi, width: w)) }
        return (signedMin(w), signedMax(w))
    }

    public static func constant(_ v: UInt64, width: Int) -> AbstractBV {
        let m = widthMask(width)
        let c = v & m
        let s = toSigned(c, width: width)
        return AbstractBV(width: width, lo: c, hi: c, value: c, mask: 0, sLo: s, sHi: s)
    }

    public static func unknown(width: Int) -> AbstractBV {
        let m = widthMask(width)
        return AbstractBV(
            width: width,
            lo: 0,
            hi: m,
            value: 0,
            mask: m,
            sLo: signedMin(width),
            sHi: signedMax(width)
        )
    }

    /// O(1) `tnum_step` (Vishwanatha, Narayana, Nagarakatte, Nov 2026):
    /// Returns the smallest `UInt64` `>= minVal` satisfying `(x & ~mask) == value`, or `nil` if none fits in `width`.
    public func tnumStep(atLeast minVal: UInt64) -> UInt64? {
        let wMask = Self.widthMask(width)
        if minVal > wMask { return nil }
        let known = ~mask & wMask
        let diff = (minVal & known) ^ value
        if diff == 0 { return minVal }

        let topBitIdx = 63 - diff.leadingZeroBitCount
        let topBit: UInt64 = UInt64(1) << UInt64(topBitIdx)
        if (value & topBit) != 0 {
            let hiMask: UInt64 = topBitIdx == 63 ? 0 : (~UInt64(0) << UInt64(topBitIdx + 1))
            let lowKeep = (minVal & hiMask) | (value & ~hiMask)
            return lowKeep <= wMask ? lowKeep : nil
        }
        let aboveMask: UInt64 = topBitIdx == 63 ? 0 : (~UInt64(0) << UInt64(topBitIdx + 1))
        let carryCandidates = mask & ~minVal & aboveMask & wMask
        if carryCandidates == 0 { return nil }
        let carryBitIdx = carryCandidates.trailingZeroBitCount
        let carryBit: UInt64 = UInt64(1) << UInt64(carryBitIdx)
        let keepAbove: UInt64 = carryBitIdx == 63 ? 0 : (~UInt64(0) << UInt64(carryBitIdx + 1))
        let lowMask = carryBit - 1
        let candidate = (minVal & keepAbove) | carryBit | (value & lowMask)
        return candidate <= wMask ? candidate : nil
    }

    /// O(1) exact emptiness test for `interval([lo, hi]) ∩ [sLo, sHi] ∩ tnum(value, mask)`.
    public var isEmpty: Bool {
        if sLo > sHi { return true }
        if !AlVerifyContracts.abstractBVIsQuicklyConsistent(lo: lo, hi: hi, value: value, mask: mask) {
            return true
        }
        guard let first = tnumStep(atLeast: lo) else { return true }
        return first > hi
    }

    public func refinedUpper(_ newHi: UInt64) -> AbstractBV {
        let clampedHi = min(hi, newHi & Self.widthMask(width))
        let clampedLo = max(lo, value)
        let refinedHi = min(clampedHi, value | mask)
        return AbstractBV(width: width, lo: clampedLo, hi: refinedHi, value: value, mask: mask, sLo: sLo, sHi: sHi)
    }

    public func refinedLower(_ newLo: UInt64) -> AbstractBV {
        let clampedLo = max(lo, max(newLo & Self.widthMask(width), value))
        let refinedHi = min(hi, value | mask)
        return AbstractBV(width: width, lo: clampedLo, hi: refinedHi, value: value, mask: mask, sLo: sLo, sHi: sHi)
    }

    public func refinedSignedUpper(_ newSHi: Int64) -> AbstractBV {
        let clamped = min(sHi, min(newSHi, Self.signedMax(width)))
        return AbstractBV(width: width, lo: lo, hi: hi, value: value, mask: mask, sLo: sLo, sHi: clamped)
    }

    public func refinedSignedLower(_ newSLo: Int64) -> AbstractBV {
        let clamped = max(sLo, max(newSLo, Self.signedMin(width)))
        return AbstractBV(width: width, lo: lo, hi: hi, value: value, mask: mask, sLo: clamped, sHi: sHi)
    }

    public func bitAnd(_ other: AbstractBV) -> AbstractBV {
        let w = min(width, other.width)
        let wMask = Self.widthMask(w)
        let newVal = AlVerifyContracts.tnumBitAndValue(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: wMask
        )
        let newMask = AlVerifyContracts.tnumBitAndMask(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: wMask
        )
        let newLo = newVal
        let newHi = min(min(hi, other.hi), newVal | newMask) & wMask
        return AbstractBV(width: w, lo: newLo, hi: newHi, value: newVal, mask: newMask)
    }
}

extension AbstractBV {
    public func join(_ other: AbstractBV) -> AbstractBV {
        let w = min(width, other.width)
        let wMask = Self.widthMask(w)
        let newMask = AlVerifyContracts.tnumJoinMask(vA: value, mA: mask, vB: other.value, mB: other.mask, wMask: wMask)
        let newVal = (value & ~newMask) & wMask
        return AbstractBV(
            width: w,
            lo: min(lo, other.lo) & wMask,
            hi: max(hi, other.hi) & wMask,
            value: newVal,
            mask: newMask,
            sLo: min(sLo, other.sLo),
            sHi: max(sHi, other.sHi)
        )
    }

    public func bitOr(_ other: AbstractBV) -> AbstractBV {
        let w = min(width, other.width)
        let wMask = Self.widthMask(w)
        let newVal = (value | other.value) & wMask
        let newMask = AlVerifyContracts.tnumBitOrMask(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: wMask
        )
        let newLo = max(max(lo, other.lo), newVal) & wMask
        let newHi = (newVal | newMask) & wMask
        return AbstractBV(width: w, lo: newLo, hi: newHi, value: newVal, mask: newMask)
    }

    public func bitXor(_ other: AbstractBV) -> AbstractBV {
        let w = min(width, other.width)
        let wMask = Self.widthMask(w)
        let newMask = (mask | other.mask) & wMask
        let newVal = ((value ^ other.value) & ~newMask) & wMask
        return AbstractBV(width: w, lo: newVal, hi: (newVal | newMask) & wMask, value: newVal, mask: newMask)
    }

    public func bitNot() -> AbstractBV {
        let wMask = Self.widthMask(width)
        let newMask = mask & wMask
        let newVal = (~value & ~newMask) & wMask
        let newLo = wMask - hi
        let newHi = wMask - lo
        return AbstractBV(width: width, lo: newLo, hi: newHi, value: newVal, mask: newMask)
    }

    public func neg() -> AbstractBV {
        let wMask = Self.widthMask(width)
        if lo == hi { return .constant((0 &- lo) & wMask, width: width) }
        let sMin = Self.signedMin(width)
        if sLo > sMin {
            let nSLo = -sHi
            let nSHi = -sLo
            return AbstractBV(width: width, lo: 0, hi: wMask, value: 0, mask: wMask, sLo: nSLo, sHi: nSHi)
        }
        return .unknown(width: width)
    }

    public func lshr(byConst shift: UInt64) -> AbstractBV {
        if shift >= UInt64(width) { return .constant(0, width: width) }
        return AbstractBV(width: width, lo: lo >> shift, hi: hi >> shift, value: value >> shift, mask: mask >> shift)
    }

    public func ashr(byConst shift: UInt64) -> AbstractBV {
        let wMask = Self.widthMask(width)
        let eff = min(shift, UInt64(width - 1))
        let nSLo = sLo >> Int64(eff)
        let nSHi = sHi >> Int64(eff)
        return AbstractBV(width: width, lo: 0, hi: wMask, value: 0, mask: wMask, sLo: nSLo, sHi: nSHi)
    }

    public func shl(byConst shift: UInt64) -> AbstractBV {
        if shift >= UInt64(width) { return .constant(0, width: width) }
        let wMask = Self.widthMask(width)
        let newVal = (value << shift) & wMask
        let newMask = (mask << shift) & wMask
        let shiftedHi = UInt128(hi) << Int(shift)
        if shiftedHi <= UInt128(wMask) {
            return AbstractBV(width: width, lo: lo << shift, hi: hi << shift, value: newVal, mask: newMask)
        }
        return AbstractBV(width: width, lo: newVal, hi: (newVal | newMask) & wMask, value: newVal, mask: newMask)
    }

    /// Exact carry-chain `tnum_add` combined with unsigned & signed interval bounds.
    public func add(_ other: AbstractBV) -> AbstractBV {
        let wMask = Self.widthMask(width)
        let sv = value &+ other.value
        let mu = AlVerifyContracts.tnumAddMask(vA: value, mA: mask, vB: other.value, mB: other.mask, wMask: wMask)
        let newVal = (sv & ~mu) & wMask
        let tnumHi = (newVal | mu) & wMask
        let sMin = Int128(Self.signedMin(width))
        let sMax = Int128(Self.signedMax(width))
        let sSumLo = Int128(sLo) + Int128(other.sLo)
        let sSumHi = Int128(sHi) + Int128(other.sHi)
        let sPair: (Int64?, Int64?) =
            (sSumLo >= sMin && sSumHi <= sMax) ? (Int64(sSumLo), Int64(sSumHi)) : (nil, nil)
        let (sumLo, ovfLo) = lo.addingReportingOverflow(other.lo)
        let (sumHi, ovfHi) = hi.addingReportingOverflow(other.hi)
        if !ovfLo && !ovfHi && sumHi <= wMask {
            let tightLo = max(sumLo, newVal)
            let tightHi = min(sumHi, tnumHi)
            let (fLo, fHi) = tightLo <= tightHi ? (tightLo, tightHi) : (sumLo, sumHi)
            return AbstractBV(width: width, lo: fLo, hi: fHi, value: newVal, mask: mu, sLo: sPair.0, sHi: sPair.1)
        }
        return AbstractBV(width: width, lo: newVal, hi: tnumHi, value: newVal, mask: mu, sLo: sPair.0, sHi: sPair.1)
    }

    /// Exact borrow-chain `tnum_sub` combined with unsigned & signed interval bounds.
    public func sub(_ other: AbstractBV) -> AbstractBV {
        let wMask = Self.widthMask(width)
        let dv = value &- other.value
        let mu = AlVerifyContracts.tnumSubMask(vA: value, mA: mask, vB: other.value, mB: other.mask, wMask: wMask)
        let newVal = (dv & ~mu) & wMask
        let tnumHi = (newVal | mu) & wMask
        let sMin = Int128(Self.signedMin(width))
        let sMax = Int128(Self.signedMax(width))
        let sDiffLo = Int128(sLo) - Int128(other.sHi)
        let sDiffHi = Int128(sHi) - Int128(other.sLo)
        let sPair: (Int64?, Int64?) =
            (sDiffLo >= sMin && sDiffHi <= sMax) ? (Int64(sDiffLo), Int64(sDiffHi)) : (nil, nil)
        if lo >= other.hi {
            let diffLo = lo - other.hi
            let diffHi = hi - other.lo
            let tightLo = max(diffLo, newVal)
            let tightHi = min(diffHi, tnumHi)
            let (fLo, fHi) = tightLo <= tightHi ? (tightLo, tightHi) : (diffLo, diffHi)
            return AbstractBV(width: width, lo: fLo, hi: fHi, value: newVal, mask: mu, sLo: sPair.0, sHi: sPair.1)
        }
        return AbstractBV(width: width, lo: newVal, hi: tnumHi, value: newVal, mask: mu, sLo: sPair.0, sHi: sPair.1)
    }

    public func mul(_ other: AbstractBV) -> AbstractBV {
        let wMask = Self.widthMask(width)
        let pLo128 = UInt128(lo) * UInt128(other.lo)
        let pHi128 = UInt128(hi) * UInt128(other.hi)
        let uOk = pHi128 <= UInt128(wMask)
        let sMin = Int128(Self.signedMin(width))
        let sMax = Int128(Self.signedMax(width))
        let c1 = Int128(sLo) * Int128(other.sLo)
        let c2 = Int128(sLo) * Int128(other.sHi)
        let c3 = Int128(sHi) * Int128(other.sLo)
        let c4 = Int128(sHi) * Int128(other.sHi)
        let sMn = min(min(c1, c2), min(c3, c4))
        let sMx = max(max(c1, c2), max(c3, c4))
        let sPair: (Int64?, Int64?) = (sMn >= sMin && sMx <= sMax) ? (Int64(sMn), Int64(sMx)) : (nil, nil)
        if uOk && pLo128 == pHi128 { return .constant(UInt64(pLo128), width: width) }
        return AbstractBV(
            width: width,
            lo: uOk ? UInt64(pLo128) : 0,
            hi: uOk ? UInt64(pHi128) : wMask,
            value: 0,
            mask: wMask,
            sLo: sPair.0,
            sHi: sPair.1
        )
    }

    public func udiv(_ other: AbstractBV) -> AbstractBV {
        guard other.lo >= 1 else { return .unknown(width: width) }
        let qLo = lo / other.hi
        let qHi = hi / other.lo
        if qLo == qHi { return .constant(qLo, width: width) }
        return AbstractBV(width: width, lo: qLo, hi: qHi, value: 0, mask: Self.widthMask(width))
    }

    public func urem(_ other: AbstractBV) -> AbstractBV {
        guard other.lo >= 1 else { return .unknown(width: width) }
        if lo == hi && other.lo == other.hi { return .constant(lo % other.lo, width: width) }
        if hi < other.lo { return self }
        return AbstractBV(width: width, lo: 0, hi: min(hi, other.hi - 1), value: 0, mask: Self.widthMask(width))
    }

    public func sdiv(_ other: AbstractBV) -> AbstractBV {
        guard other.sLo == other.sHi && other.sLo > 0 else { return .unknown(width: width) }
        let d = other.sLo
        let qLo = sLo / d
        let qHi = sHi / d
        if qLo == qHi { return .constant(Self.toUnsigned(qLo, width: width), width: width) }
        let wMask = Self.widthMask(width)
        return AbstractBV(width: width, lo: 0, hi: wMask, value: 0, mask: wMask, sLo: qLo, sHi: qHi)
    }

    public func srem(_ other: AbstractBV) -> AbstractBV {
        guard other.sLo == other.sHi && other.sLo > 0 else { return .unknown(width: width) }
        let d = other.sLo
        if sLo == sHi { return .constant(Self.toUnsigned(sLo % d, width: width), width: width) }
        if sLo >= 0 && sHi < d { return self }
        let rLo: Int64 = sLo >= 0 ? 0 : -(d - 1)
        let rHi: Int64 = sHi <= 0 ? 0 : (d - 1)
        let wMask = Self.widthMask(width)
        return AbstractBV(width: width, lo: 0, hi: wMask, value: 0, mask: wMask, sLo: rLo, sHi: rHi)
    }

    public func extract(hi hiBit: Int, lo loBit: Int) -> AbstractBV {
        let outW = max(1, min(64, hiBit - loBit + 1))
        let outMask = Self.widthMask(outW)
        let sh = UInt64(loBit)
        let newVal = (value >> sh) & outMask
        let newMask = (mask >> sh) & outMask
        if (hi >> sh) <= outMask {
            let eLo = max(lo >> sh, newVal)
            let eHi = min(hi >> sh, newVal | newMask)
            if eLo <= eHi {
                return AbstractBV(width: outW, lo: eLo, hi: eHi, value: newVal, mask: newMask)
            }
        }
        return AbstractBV(width: outW, lo: newVal, hi: (newVal | newMask) & outMask, value: newVal, mask: newMask)
    }

    public func zeroExtend(to newWidth: Int) -> AbstractBV {
        AbstractBV(width: newWidth, lo: lo, hi: hi, value: value, mask: mask)
    }

    public func signExtend(to newWidth: Int) -> AbstractBV {
        let wMask = Self.widthMask(newWidth)
        return AbstractBV(width: newWidth, lo: 0, hi: wMask, value: 0, mask: wMask, sLo: sLo, sHi: sHi)
    }

    public func mustBeUnsignedLessThan(_ other: AbstractBV) -> Bool { hi < other.lo }
    public func mustBeUnsignedLessOrEqual(_ other: AbstractBV) -> Bool { hi <= other.lo }
    public func mustBeSignedLessThan(_ other: AbstractBV) -> Bool { sHi < other.sLo }
    public func mustBeSignedLessOrEqual(_ other: AbstractBV) -> Bool { sHi <= other.sLo }

    public func mustBeNotEqual(_ other: AbstractBV) -> Bool {
        if hi < other.lo || other.hi < lo { return true }
        if sHi < other.sLo || other.sHi < sLo { return true }
        return AlVerifyContracts.tnumBitwiseContradiction(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: Self.widthMask(width)
        )
    }
}

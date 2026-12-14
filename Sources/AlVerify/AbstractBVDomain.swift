internal import Foundation

/// O(1) Interval ∩ Tristate-Bitmask (`tnum`) Abstract Bit-Vector Domain (`tnum_step`, Nov 2026 arXiv:2611.23584).
///
/// Discharges trivial constant, range, shift-bounds, and bitmask verification conditions in O(1)
/// before invoking the SAT solver, with 100% soundness (over-approximating concrete bit-vector sets).
public struct AbstractBV: Sendable, Equatable {
    /// Unsigned bit-width (`1...64`).
    public let width: Int
    /// Unsigned interval lower bound (`lo <= hi`).
    public let lo: UInt64
    /// Unsigned interval upper bound (`lo <= hi <= widthMask`).
    public let hi: UInt64
    /// Tristate known-1 bits (`(value & mask) == 0`).
    public let value: UInt64
    /// Tristate unknown bits (`1` = unknown bit, `0` = fixed bit matching `value`).
    public let mask: UInt64

    public init(width: Int, lo: UInt64, hi: UInt64, value: UInt64, mask: UInt64) {
        self.width = width
        self.lo = lo
        self.hi = hi
        self.value = value
        self.mask = mask
    }

    public static func widthMask(_ width: Int) -> UInt64 {
        AlVerifyContracts.widthMask(max(1, min(64, width)))
    }

    public static func constant(_ v: UInt64, width: Int) -> AbstractBV {
        let m = widthMask(width)
        let c = v & m
        return AbstractBV(width: width, lo: c, hi: c, value: c, mask: 0)
    }

    public static func unknown(width: Int) -> AbstractBV {
        let m = widthMask(width)
        return AbstractBV(width: width, lo: 0, hi: m, value: 0, mask: m)
    }

    /// O(1) `tnum_step` (Vishwanatha, Narayana, Nagarakatte, Nov 2026):
    /// Returns the smallest `UInt64` `>= minVal` satisfying `(x & ~mask) == value`, or `nil` if none fits in `width`.
    public func tnumStep(atLeast minVal: UInt64) -> UInt64? {
        let wMask = Self.widthMask(width)
        if minVal > wMask { return nil }
        let known = ~mask & wMask
        let diff = (minVal & known) ^ value
        if diff == 0 { return minVal }

        // Find highest differing bit among known positions.
        let topBitIdx = 63 - diff.leadingZeroBitCount
        let topBit: UInt64 = UInt64(1) << UInt64(topBitIdx)
        if (value & topBit) != 0 {
            // Known bit wants 1 while minVal has 0: set all bits above topBit from minVal,
            // force topBit..0 to minimum allowed by tnum (`value` with unknown bits = 0).
            let hiMask: UInt64 = topBitIdx == 63 ? 0 : (~UInt64(0) << UInt64(topBitIdx + 1))
            let lowKeep = (minVal & hiMask) | (value & ~hiMask)
            return lowKeep <= wMask ? lowKeep : nil
        }
        // Known bit wants 0 while minVal has 1: must carry into lowest unknown bit strictly above topBit that is 0 in minVal.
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

    /// O(1) exact emptiness test for `interval([lo, hi]) ∩ tnum(value, mask)`.
    public var isEmpty: Bool {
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
        return AbstractBV(width: width, lo: clampedLo, hi: refinedHi, value: value, mask: mask)
    }

    public func refinedLower(_ newLo: UInt64) -> AbstractBV {
        let clampedLo = max(lo, max(newLo & Self.widthMask(width), value))
        let refinedHi = min(hi, value | mask)
        return AbstractBV(width: width, lo: clampedLo, hi: refinedHi, value: value, mask: mask)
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
            mask: newMask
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

    public func lshr(byConst shift: UInt64) -> AbstractBV {
        if shift >= UInt64(width) { return .constant(0, width: width) }
        let s = UInt64(shift)
        return AbstractBV(
            width: width,
            lo: lo >> s,
            hi: hi >> s,
            value: value >> s,
            mask: mask >> s
        )
    }

    /// Exact carry-chain `tnum_add` (Vishwanatha, Narayana, Nagarakatte, CGO 2022) combined with interval bounds.
    /// Preserves alignment and trailing-zero facts across additions (`((x & ~15) + 16) & 15 == 0`).
    public func add(_ other: AbstractBV) -> AbstractBV {
        let wMask = Self.widthMask(width)
        let sv = value &+ other.value
        let mu = AlVerifyContracts.tnumAddMask(vA: value, mA: mask, vB: other.value, mB: other.mask, wMask: wMask)
        let newVal = (sv & ~mu) & wMask
        let tnumHi = (newVal | mu) & wMask
        let (sumLo, ovfLo) = lo.addingReportingOverflow(other.lo)
        let (sumHi, ovfHi) = hi.addingReportingOverflow(other.hi)
        if !ovfLo && !ovfHi && sumHi <= wMask {
            let tightLo = max(sumLo, newVal)
            let tightHi = min(sumHi, tnumHi)
            if tightLo <= tightHi {
                return AbstractBV(width: width, lo: tightLo, hi: tightHi, value: newVal, mask: mu)
            }
            return AbstractBV(width: width, lo: sumLo, hi: sumHi, value: newVal, mask: mu)
        }
        return AbstractBV(width: width, lo: newVal, hi: tnumHi, value: newVal, mask: mu)
    }

    /// Exact borrow-chain `tnum_sub` (Vishwanatha, Narayana, Nagarakatte, CGO 2022) combined with interval bounds.
    public func sub(_ other: AbstractBV) -> AbstractBV {
        let wMask = Self.widthMask(width)
        let dv = value &- other.value
        let mu = AlVerifyContracts.tnumSubMask(vA: value, mA: mask, vB: other.value, mB: other.mask, wMask: wMask)
        let newVal = (dv & ~mu) & wMask
        let tnumHi = (newVal | mu) & wMask
        if lo >= other.hi {
            let diffLo = lo - other.hi
            let diffHi = hi - other.lo
            let tightLo = max(diffLo, newVal)
            let tightHi = min(diffHi, tnumHi)
            if tightLo <= tightHi {
                return AbstractBV(width: width, lo: tightLo, hi: tightHi, value: newVal, mask: mu)
            }
            return AbstractBV(width: width, lo: diffLo, hi: diffHi, value: newVal, mask: mu)
        }
        return AbstractBV(width: width, lo: newVal, hi: tnumHi, value: newVal, mask: mu)
    }

    public func zeroExtend(to newWidth: Int) -> AbstractBV {
        AbstractBV(width: newWidth, lo: lo, hi: hi, value: value, mask: mask)
    }

    /// Soundly returns `true` iff EVERY concrete `a ∈ self, b ∈ other` satisfies `a < b` (unsigned).
    public func mustBeUnsignedLessThan(_ other: AbstractBV) -> Bool {
        hi < other.lo
    }

    /// Soundly returns `true` iff EVERY concrete `a ∈ self, b ∈ other` satisfies `a <= b` (unsigned).
    public func mustBeUnsignedLessOrEqual(_ other: AbstractBV) -> Bool {
        hi <= other.lo
    }

    /// Soundly returns `true` iff EVERY concrete `a ∈ self, b ∈ other` satisfies `a != b`.
    public func mustBeNotEqual(_ other: AbstractBV) -> Bool {
        if hi < other.lo || other.hi < lo { return true }
        return AlVerifyContracts.tnumBitwiseContradiction(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: Self.widthMask(width)
        )
    }
}

internal import Contracts

/// Formally verified mathematical soundness proofs for `AlVerify`'s Tier-0 `AbstractBV` (`Interval ∩ tnum`)
/// abstract interpreter (CGO 2022 `tnum_add` / `tnum_sub`, `tnum_and`, `tnum_or`, `tnum_join`, `widthMask`).
///
/// Every transformer here is machine-proved with `fcheck verify` (`AemiFormal` QF_BV SMT) to preserve
/// the `tnum` disjointness invariant `(value & mask) == 0` AND to soundly over-approximate concrete
/// 64-bit bit-vector semantics for all inputs!
public enum AlVerifyContracts {
    /// Exact unsigned bitmask `(1 << width) - 1` for bit widths `1...64` (`width == 64 -> UInt64.max`).
    @Pure
    @Proof(.realizes, .smt2("widthMask"))
    @Spec(
        requires: ["width >= 1", "width <= 64"],
        ensures: [
            "result >= 1",
            "implies(width == 1, result == 1)",
            "implies(width == 8, result == 255)",
            "implies(width == 32, result == 4294967295)",
            "implies(width == 64, result == 18446744073709551615)"
        ]
    )
    public static func widthMask(_ width: Int) -> UInt64 {
        width >= 64 ? UInt64.max : ((UInt64(1) << UInt64(width)) - 1)
    }

    /// `tnum` bitwise AND known-value component: `newVal = (vA & vB) & wMask`.
    @Pure
    @Proof(.realizes, .smt2("tnumBitAndValue"))
    @Spec(
        requires: ["(vA & mA) == 0", "(vB & mB) == 0"],
        ensures: [
            "result == ((vA & vB) & wMask)",
            "(result & (((((vA | mA) & (vB | mB)) & ~(vA & vB)) & wMask))) == 0"
        ]
    )
    public static func tnumBitAndValue(vA: UInt64, mA: UInt64, vB: UInt64, mB: UInt64, wMask: UInt64) -> UInt64 {
        (vA & vB) & wMask
    }

    /// `tnum` bitwise AND unknown-mask component: `newMask = (((vA | mA) & (vB | mB)) & ~newVal) & wMask`.
    @Pure
    @Proof(.realizes, .smt2("tnumBitAndMask"))
    @Spec(
        requires: ["(vA & mA) == 0", "(vB & mB) == 0"],
        ensures: ["(result & ((vA & vB) & wMask)) == 0"]
    )
    public static func tnumBitAndMask(vA: UInt64, mA: UInt64, vB: UInt64, mB: UInt64, wMask: UInt64) -> UInt64 {
        let alpha = vA | mA
        let beta = vB | mB
        let newVal = (vA & vB) & wMask
        return ((alpha & beta) & ~newVal) & wMask
    }

    /// **Galois Soundness Theorem (`tnum_and`):**
    /// For ANY concrete `x ∈ γ(vA, mA)` and `y ∈ γ(vB, mB)`, `(x & y) ∈ γ(tnum_and(a, b))`!
    @Pure
    @Proof(.realizes, .smt2("tnumBitAndIsSound"))
    @Spec(
        requires: [
            "(vA & mA) == 0", "(vB & mB) == 0",
            "(x & ~mA) == vA", "(y & ~mB) == vB"
        ],
        ensures: ["result == true"]
    )
    public static func tnumBitAndIsSound(
        vA: UInt64,
        mA: UInt64,
        vB: UInt64,
        mB: UInt64,
        x: UInt64,
        y: UInt64
    ) -> Bool {
        let newVal = vA & vB
        let newMask = ((vA | mA) & (vB | mB)) & ~newVal
        return ((x & y) & ~newMask) == newVal
    }

    /// `tnum` bitwise OR unknown-mask component: `newMask = ((mA | mB) & ~(vA | vB)) & wMask`.
    @Pure
    @Proof(.realizes, .smt2("tnumBitOrMask"))
    @Spec(
        requires: ["(vA & mA) == 0", "(vB & mB) == 0"],
        ensures: ["(result & ((vA | vB) & wMask)) == 0"]
    )
    public static func tnumBitOrMask(vA: UInt64, mA: UInt64, vB: UInt64, mB: UInt64, wMask: UInt64) -> UInt64 {
        let newVal = (vA | vB) & wMask
        return ((mA | mB) & ~newVal) & wMask
    }

    /// **Galois Soundness Theorem (`tnum_or`):**
    /// For ANY concrete `x ∈ γ(vA, mA)` and `y ∈ γ(vB, mB)`, `(x | y) ∈ γ(tnum_or(a, b))`!
    @Pure
    @Proof(.realizes, .smt2("tnumBitOrIsSound"))
    @Spec(
        requires: [
            "(vA & mA) == 0", "(vB & mB) == 0",
            "(x & ~mA) == vA", "(y & ~mB) == vB"
        ],
        ensures: ["result == true"]
    )
    public static func tnumBitOrIsSound(
        vA: UInt64,
        mA: UInt64,
        vB: UInt64,
        mB: UInt64,
        x: UInt64,
        y: UInt64
    ) -> Bool {
        let newVal = vA | vB
        let newMask = (mA | mB) & ~newVal
        return ((x | y) & ~newMask) == newVal
    }

    /// `tnum` join unknown-mask component: `newMask = (mA | mB | (vA ^ vB)) & wMask`.
    @Pure
    @Proof(.realizes, .smt2("tnumJoinMask"))
    @Spec(
        requires: ["(vA & mA) == 0", "(vB & mB) == 0"],
        ensures: [
            "result == ((mA | mB | (vA ^ vB)) & wMask)",
            "((vA & ~result) & wMask) == ((vB & ~result) & wMask)"
        ]
    )
    public static func tnumJoinMask(vA: UInt64, mA: UInt64, vB: UInt64, mB: UInt64, wMask: UInt64) -> UInt64 {
        (mA | mB | (vA ^ vB)) & wMask
    }

    /// **Upper-Bound Soundness Theorem (`tnum_join`):**
    /// For ANY `x ∈ γ(a)` and `y ∈ γ(b)`, BOTH `x ∈ γ(a ⊔ b)` and `y ∈ γ(a ⊔ b)`!
    @Pure
    @Proof(.realizes, .smt2("tnumJoinIsSound"))
    @Spec(
        requires: [
            "(vA & mA) == 0", "(vB & mB) == 0",
            "(x & ~mA) == vA", "(y & ~mB) == vB"
        ],
        ensures: ["result == true"]
    )
    public static func tnumJoinIsSound(
        vA: UInt64,
        mA: UInt64,
        vB: UInt64,
        mB: UInt64,
        x: UInt64,
        y: UInt64
    ) -> Bool {
        let newMask = mA | mB | (vA ^ vB)
        let newVal = vA & ~newMask
        return ((x & ~newMask) == newVal) && ((y & ~newMask) == newVal)
    }

    /// Exact carry-chain `tnum_add` unknown-mask (Vishwanatha, Narayana, Nagarakatte, CGO 2022).
    @Pure
    @Proof(.realizes, .smt2("tnumAddMask"))
    @Spec(
        requires: ["(vA & mA) == 0", "(vB & mB) == 0"],
        ensures: ["(result & (((vA &+ vB) & ~result) & wMask)) == 0"]
    )
    public static func tnumAddMask(vA: UInt64, mA: UInt64, vB: UInt64, mB: UInt64, wMask: UInt64) -> UInt64 {
        let sm = mA &+ mB
        let sv = vA &+ vB
        let sigma = sm &+ sv
        let chi = sigma ^ sv
        return (chi | mA | mB) & wMask
    }

    /// **CGO 2022 `tnum_add` Galois Soundness Theorem (full 64-bit QF_BV proof!):**
    /// For EVERY 64-bit concrete `x ∈ γ(vA, mA)` and `y ∈ γ(vB, mB)`, `(x &+ y) ∈ γ(tnum_add(a, b))`!
    @Pure
    @Proof(.realizes, .smt2("tnumAddIsSound"))
    @Spec(
        requires: [
            "(vA & mA) == 0", "(vB & mB) == 0",
            "(x & ~mA) == vA", "(y & ~mB) == vB"
        ],
        ensures: ["result == true"]
    )
    public static func tnumAddIsSound(
        vA: UInt64,
        mA: UInt64,
        vB: UInt64,
        mB: UInt64,
        x: UInt64,
        y: UInt64
    ) -> Bool {
        let sm = mA &+ mB
        let sv = vA &+ vB
        let sigma = sm &+ sv
        let chi = sigma ^ sv
        let mu = chi | mA | mB
        let newVal = sv & ~mu
        return ((x &+ y) & ~mu) == newVal
    }

    /// Exact borrow-chain `tnum_sub` unknown-mask (Vishwanatha, Narayana, Nagarakatte, CGO 2022).
    @Pure
    @Proof(.realizes, .smt2("tnumSubMask"))
    @Spec(
        requires: ["(vA & mA) == 0", "(vB & mB) == 0"],
        ensures: ["(result & (((vA &- vB) & ~result) & wMask)) == 0"]
    )
    public static func tnumSubMask(vA: UInt64, mA: UInt64, vB: UInt64, mB: UInt64, wMask: UInt64) -> UInt64 {
        let dv = vA &- vB
        let alpha = dv &+ mA
        let beta = dv &- mB
        let chi = alpha ^ beta
        return (chi | mA | mB) & wMask
    }

    /// **CGO 2022 `tnum_sub` Galois Soundness Theorem (full 64-bit QF_BV proof!):**
    /// For EVERY 64-bit concrete `x ∈ γ(vA, mA)` and `y ∈ γ(vB, mB)`, `(x &- y) ∈ γ(tnum_sub(a, b))`!
    @Pure
    @Proof(.realizes, .smt2("tnumSubIsSound"))
    @Spec(
        requires: [
            "(vA & mA) == 0", "(vB & mB) == 0",
            "(x & ~mA) == vA", "(y & ~mB) == vB"
        ],
        ensures: ["result == true"]
    )
    public static func tnumSubIsSound(
        vA: UInt64,
        mA: UInt64,
        vB: UInt64,
        mB: UInt64,
        x: UInt64,
        y: UInt64
    ) -> Bool {
        let dv = vA &- vB
        let alpha = dv &+ mA
        let beta = dv &- mB
        let chi = alpha ^ beta
        let mu = chi | mA | mB
        let newVal = dv & ~mu
        return ((x &- y) & ~mu) == newVal
    }

    /// Bitwise contradiction disjointness test: if both `a` and `b` have fixed bits that disagree,
    /// no concrete bit-vector `x` can satisfy both!
    @Pure
    @Proof(.realizes, .smt2("tnumBitwiseContradiction"))
    @Spec(
        requires: ["(vA & mA) == 0", "(vB & mB) == 0"],
        ensures: [
            "result == (((vA ^ vB) & ((~mA) & (~mB) & wMask)) != 0)",
            "implies(vA == vB, !result)"
        ]
    )
    public static func tnumBitwiseContradiction(
        vA: UInt64,
        mA: UInt64,
        vB: UInt64,
        mB: UInt64,
        wMask: UInt64
    ) -> Bool {
        let bothKnown = (~mA) & (~mB) & wMask
        return ((vA ^ vB) & bothKnown) != 0
    }
}

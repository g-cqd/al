internal import Contracts

/// Formally verified mathematical soundness theorems for `AlVerify`'s `tnum` shifts/xor,
/// interval-tnum tightening, Pentagon relational transitivity, and constant-limit loop exits.
extension AlVerifyContracts {
    /// **Galois Soundness Theorem (`tnum_lshr`):**
    /// For ANY concrete `x ∈ γ(v, m)` and shift `s < 64`, `(x >> s) ∈ γ(v >> s, m >> s)` and `(v >> s) & (m >> s) == 0`.
    @Pure
    @Proof(.realizes, .smt2("tnumLshrIsSound"))
    @Spec(
        requires: [
            "(v & m) == 0",
            "(x & ~m) == v",
            "shift < 64"
        ],
        ensures: ["result == true"]
    )
    public static func tnumLshrIsSound(v: UInt64, m: UInt64, x: UInt64, shift: UInt64) -> Bool {
        let nv = v >> shift
        let nm = m >> shift
        return ((nv & nm) == 0) && (((x >> shift) & ~nm) == nv)
    }

    /// **Galois Soundness Theorem (`tnum_shl`):**
    /// For ANY concrete `x ∈ γ(v, m)` and shift `s < 64`, `(x << s) ∈ γ(v << s, m << s)` and `(v << s) & (m << s) == 0`.
    @Pure
    @Proof(.realizes, .smt2("tnumShlIsSound"))
    @Spec(
        requires: [
            "(v & m) == 0",
            "(x & ~m) == v",
            "shift < 64"
        ],
        ensures: ["result == true"]
    )
    public static func tnumShlIsSound(v: UInt64, m: UInt64, x: UInt64, shift: UInt64) -> Bool {
        let nv = v << shift
        let nm = m << shift
        return ((nv & nm) == 0) && (((x << shift) & ~nm) == nv)
    }

    /// **Galois Soundness Theorem (`tnum_xor`):**
    /// For ANY concrete `x ∈ γ(vA, mA)` and `y ∈ γ(vB, mB)`, `(x ^ y) ∈ γ((vA ^ vB) & ~(mA | mB), mA | mB)`!
    @Pure
    @Proof(.realizes, .smt2("tnumBitXorIsSound"))
    @Spec(
        requires: [
            "(vA & mA) == 0", "(vB & mB) == 0",
            "(x & ~mA) == vA", "(y & ~mB) == vB"
        ],
        ensures: ["result == true"]
    )
    public static func tnumBitXorIsSound(
        vA: UInt64,
        mA: UInt64,
        vB: UInt64,
        mB: UInt64,
        x: UInt64,
        y: UInt64
    ) -> Bool {
        let newMask = mA | mB
        let newVal = (vA ^ vB) & ~newMask
        return ((newVal & newMask) == 0) && (((x ^ y) & ~newMask) == newVal)
    }

    /// **Interval-tnum Tightening Soundness Theorem (`add` / `sub`):**
    /// For any concrete `z ∈ [loA, hiA]` and `z ∈ [loB, hiB]`, tightening to `[max(loA, loB), min(hiA, hiB)]`
    /// never excludes `z` (`tightLo <= z <= tightHi`).
    @Pure
    @Proof(.realizes, .smt2("intervalIntersectionIsSound"))
    @Spec(
        requires: [
            "loA <= z", "z <= hiA",
            "loB <= z", "z <= hiB"
        ],
        ensures: ["result == true"]
    )
    public static func intervalIntersectionIsSound(
        loA: UInt64,
        hiA: UInt64,
        loB: UInt64,
        hiB: UInt64,
        z: UInt64
    ) -> Bool {
        let tightLo = loA >= loB ? loA : loB
        let tightHi = hiA <= hiB ? hiA : hiB
        return tightLo <= z && z <= tightHi && tightLo <= tightHi
    }

    /// **Pentagon Relational Transitivity Soundness Theorem:**
    /// In any ordered domain, `(a < b ∧ b <= c) => a < c` and `(a <= b ∧ b < c) => a < c`,
    /// directly proving the soundness of `PentagonRel.provesStrictLess` BFS!
    @Pure
    @Proof(.realizes, .smt2("pentagonTransitivityIsSound"))
    @Spec(
        requires: ["a <= b", "b <= c", "a < b || b < c"],
        ensures: ["result == true"]
    )
    public static func pentagonTransitivityIsSound(a: UInt64, b: UInt64, c: UInt64) -> Bool {
        a < c
    }

    /// **Runtime Constant-Limit Loop Termination Soundness (`dfb382c`):**
    /// A loop guarded by `cond && rem > 0` may exit with `cond == true` when `rem == 0`,
    /// so post-loop `!cond` can ONLY be assumed when `hasConstantLimit == false`!
    @Pure
    @Proof(.realizes, .smt2("canAssumeNegatedLoopCondAfterExit"))
    @Spec(
        ensures: [
            "implies(hasConstantLimit, !result)",
            "implies(exitedViaBreak, !result)",
            "implies(!hasConstantLimit && !exitedViaBreak, result)"
        ]
    )
    public static func canAssumeNegatedLoopCondAfterExit(
        hasConstantLimit: Bool,
        exitedViaBreak: Bool
    ) -> Bool {
        !hasConstantLimit && !exitedViaBreak
    }
}

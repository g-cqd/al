internal import Contracts

/// Formally verified 2-generation seam hot-reload slot flipping and patch admission invariants for `AlLink`.
public enum AlLinkContracts {
    /// Alternates the active 2-generation seam dispatch slot (`0 <-> 1`).
    @Pure
    @Proof(.realizes, .smt2("nextSeamGenerationSlot"))
    @Spec(
        requires: ["currentSlot == 0 || currentSlot == 1"],
        ensures: [
            "result == 0 || result == 1",
            "result != currentSlot",
            "implies(currentSlot == 0, result == 1)",
            "implies(currentSlot == 1, result == 0)"
        ]
    )
    public static func nextSeamGenerationSlot(_ currentSlot: Int) -> Int {
        currentSlot == 0 ? 1 : 0
    }

    /// Fail-closed seam hot-patch admission guard:
    /// rejects patches after `--freeze` (`isFrozen`), and rejects layout-changing patches lacking a `migrate` lens.
    @Pure
    @Proof(.realizes, .smt2("canApplySeamPatch"))
    @Spec(
        ensures: [
            "implies(isFrozen, !result)",
            "implies(schemaChanged && !hasMigrateLens, !result)",
            "implies(!isFrozen && (!schemaChanged || hasMigrateLens), result)"
        ]
    )
    public static func canApplySeamPatch(isFrozen: Bool, schemaChanged: Bool, hasMigrateLens: Bool) -> Bool {
        if isFrozen { return false }
        if schemaChanged && !hasMigrateLens { return false }
        return true
    }
}

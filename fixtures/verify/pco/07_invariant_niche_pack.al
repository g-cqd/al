/// W7 Red-TDD (Study 30 F2 Invariant Niche-Tag Packing — `11.29x` on `Optional<BoundedModQ>`):
/// Verified `BoundedModQ` (`invariant { self.val <= 3328 }`) packs into 4-byte niche storage via `ProofOpt.nicheSentinel`.
proven mod fixtures.verify.pco.w7_invariant_niche_pack

use al.std.compiler.proof_opt
use al.std.core.niche_pack

/// Computes the 4-byte niche-packed optional sum of two bounded `ModQ` values (target: 4B `i32` niche ABI).
pub fun pcoNicheOptionalSum(_ a: u32, _ b: u32) -> u64
spec {
    effects no_alloc, no_recursion
    requires a <= 3328 && b <= 3328
} {
    let nl: NicheLayout = ProofOpt.nicheSentinel(minVal: 0, maxVal: 3328, bitWidth: 32)
    let sent = nl.sentinel as u32
    var slots = Span<u32>(stack: 4)
    NichePackedU32.fillNone(&slots, len: 4, sentinel: sent)
    let _ok0: bool = NichePackedU32.setSome(&slots, index: 0, value: a, minVal: 0, maxVal: 3328, sentinel: sent)
    let _ok1: bool = NichePackedU32.setSome(&slots, index: 2, value: b, minVal: 0, maxVal: 3328, sentinel: sent)
    NichePackedU32.sumPresent(slots, len: 4, sentinel: sent)
}

suite "W7 Red-TDD — Invariant Niche-Tag Packing (4B Optional<BoundedModQ>)" {
    test "BoundedModQ invariant + 4B niche packing round-trips exact sum" {
        var q = BoundedModQ(3320)
        q.addMod(15)
        expect(q.value() == 6)
        expect(pcoNicheOptionalSum(q.value(), 100) == 106)
    }
}

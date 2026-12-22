/// Positive Contrast #09: acyclic module-level `pub let` comptime constant chain (`ConstCheck`).
proven mod fixtures.verify.accept.valid_const_comptime_chain

pub let kBase: u64 = 16
pub let kStride: u64 = kBase *% 4

pub fun alignedSize(_ n: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires n <= 1000
    ensures result >= 48 && result <= 1048
} {
    n +% kBase +% (kStride / 2)
}

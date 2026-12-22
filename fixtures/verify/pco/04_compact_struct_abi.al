/// W4 Red-TDD (Study 31 Compact Exact-Size Register Struct ABI — `20.77x`):
/// Small 16-byte struct `OrderedPair64` SHOULD return in registers (`{ i64, i64 }`) instead of `512 B` `%al_obj`.
proven mod fixtures.verify.pco.w4_compact_struct_abi

/// Compact 16-byte bounded range with verified invariant `lo <= 1_000_000 && hi <= 1_000_000`.
pub struct CompactPair64: Sendable {
    private var lo: u64
    private var hi: u64
    invariant { self.lo <= 1_000_000 && self.hi <= 1_000_000 }

    /// Constructs a canonical bounded pair clamped to `1_000_000`.
    pub init(_ a: u64, _ b: u64) {
        CompactPair64(lo: a <= 1_000_000 ? a : 1_000_000, hi: b <= 1_000_000 ? b : 1_000_000)
    }

    /// Returns the first field.
    pub fun first() -> u64
    spec { effects no_alloc, no_recursion } {
        self.lo
    }

    /// Returns the second field.
    pub fun second() -> u64
    spec { effects no_alloc, no_recursion } {
        self.hi
    }
}

/// Non-inlined small-struct factory: SHOULD lower as `{ i64, i64 }` instead of `512 B` `%al_obj`.
pub fun pcoMakeCompactPair(_ a: u64, _ b: u64) -> CompactPair64
spec { effects no_alloc, no_recursion } {
    CompactPair64(a, b)
}

suite "W4 Red-TDD — Compact Exact-Size Register Struct ABI" {
    test "CompactPair64 preserves invariant and exact field values" {
        let p: CompactPair64 = pcoMakeCompactPair(12, 99)
        expect(p.first() == 12 && p.second() == 99)
    }
}

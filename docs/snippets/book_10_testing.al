mod docs.snippets.book_10_testing

// al:region testing_suite
use al.std.core.error
use al.std.testing.expect

suite "ring buffer invariants" {
    test "verifies range and floating-point tolerance" {
        expect(Expect.inRangeI64(42, from: 0, to: 100))
        require(Expect.nearF32(0.1 + 0.2, 0.3, tolerance: 0.0001))
    }

    throws test "propagates domain errors cleanly" {
        let q: u64 = try CheckedMath.divide(100, by: 4)
        expect(q == 25)
    }
}
// al:endregion testing_suite

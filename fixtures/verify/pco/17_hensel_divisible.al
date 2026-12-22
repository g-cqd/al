/// W17 Phase-2 Red-TDD (Theorem U5 — Hensel 2-Adic Runtime Divisibility Hoisting, `1.82x`):
/// Inside a loop testing `xs[i] % d == 0` with runtime odd `d >= 1`, hoisting `d^{-1} mod 2^64`
/// replaces per-element `urem` with `mul + icmp ule` (`0` `urem` inside the loop body).
proven mod fixtures.verify.pco.w17_hensel_divisible

/// Counts elements of `xs[0..len)` divisible by runtime odd `d` (target: hoisted Hensel inverse, `0` loop `urem`).
pub fun pcoCountDivisibleOdd(_ xs: Span<u64>, len: usize, d: u64) -> usize
spec {
    effects no_alloc, no_recursion
    requires len <= xs.count && len <= 65_536 && d >= 1 && (d & 1) == 1
    ensures result <= len
} {
    var count: usize = 0
    for i in 0..len invariant count <= i {
        if (xs[i] % d) == 0 {
            count +%= 1
        }
    }
    count
}

suite "W17 Phase-2 Red-TDD — Hensel 2-Adic Runtime Odd Divisibility" {
    test "pcoCountDivisibleOdd counts exact multiples of runtime odd divisors" {
        let xs: Span<u64> = [0, 7, 13, 14, 21, 22, 997, 1994]
        expect(pcoCountDivisibleOdd(xs, len: xs.count, d: 7) == 4)
        expect(pcoCountDivisibleOdd(xs, len: xs.count, d: 997) == 3)
    }
}

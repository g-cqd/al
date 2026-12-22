/// Self-Hosted Stage-2 Direct-LLVM Integration Test (SH19):
/// Exercises subscript slicing (`a[lo..hi]`, `a[lo..=hi]`, `a[..hi]`, `a[lo..]`, `a[..]`, nested),
/// `for x in span` iteration, and partial iterable decomposition (`let [first, ...remaining] = xs`)
/// directly under zero-Swift, zero-C11, zero-text `al3 jit-bin` and zero-clang `al3 build` (`ld_prime`)!
proven mod compiler.tests.sh19_slices_forin_decomp

/// Sums every element of `xs` using `for x in xs`.
pub fun sumSpan(_ xs: Span<u64>) -> u64 {
    var acc: u64 = 0
    for x in xs {
        acc = acc +% x
    }
    acc
}

test "SH19 zero-Swift al3: subscript slicing, for-in, and partial decomposition let [first, ...remaining]" {
    var buf: Span<u64> = [10, 20, 30, 40, 50, 60]
    let mid: Span<u64> = buf[1..4]
    let inc: Span<u64> = buf[1..=4]
    let head: Span<u64> = buf[..3]
    let tail: Span<u64> = buf[4..]
    let all: Span<u64> = buf[..]
    let nested: Span<u64> = buf[1..6][1..3]

    let [first, ...remaining] = buf
    let [a0, a1, ...afterTwo] = buf
    let raw: Span<u8> = "Hello"
    let [h0, ...hRest] = raw

    expect(mid.count == 3)
    expect(mid[0] == 20)
    expect(mid[2] == 40)
    expect(inc.count == 4)
    expect(inc[3] == 50)
    expect(head.count == 3)
    expect(sumSpan(head) == 60)
    expect(tail.count == 2)
    expect(sumSpan(tail) == 110)
    expect(all.count == 6)
    expect(sumSpan(all) == 210)
    expect(nested.count == 2)
    expect(nested[0] == 30)
    expect(nested[1] == 40)
    expect(sumSpan(buf[2..5]) == 120)
    expect(first == 10)
    expect(remaining.count == 5)
    expect(sumSpan(remaining) == 200)
    expect(a0 == 10)
    expect(a1 == 20)
    expect(afterTwo.count == 4)
    expect(afterTwo[0] == 30)
    expect(h0 == 72)
    expect(hRest.count == 4)
    expect(hRest[0] == 101)
    expect(hRest[3] == 111)
}

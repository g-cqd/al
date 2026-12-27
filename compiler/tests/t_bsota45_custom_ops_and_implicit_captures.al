/// End-to-End Regression Suite — `BSOTA-45` Decisions #5b & #6 (`t911`):
/// 1. Custom symbolic `infix operator` & `prefix operator` declarations (`**`, `<+>`, `~+`, `<>`)
///    usable BOTH infix/prefix (`2 ** 10 == 1024`, `~+5 == 11`, `3 <+> 4 == 10`) AND passed directly
///    as unannotated first-class function arguments (`xs.iter().fold(2, **)`, `xs.iter().fold(0, <+>)`,
///    `xs.iter().map(~+)`, `arr.sorted(by: <>)`), with `0` heap allocations and `0` new hard keywords!
/// 2. Implicit stack-only non-escaping closure captures (`let limit = 10; let scale = 3;
///    let total = xs.iter().filter { $0 > limit }.map { $0 * scale }.fold(0, +)`) inside `proven mod`
///    and `effects no_alloc` (`0` heap allocs, `0` leaks under `--sanitize=all --check-leaks`)!
proven mod compiler.tests.t_bsota45_custom_ops_and_implicit_captures

use al.std.collections.array
use al.std.collections.iter

/// Custom infix integer exponentiation operator `a ** b` (0 alloc, bounded loop).
infix operator **(_ base: i64, _ exp: i64) -> i64
spec { effects no_alloc, no_recursion } {
    var acc: i64 = 1
    var n: i64 = exp > 0 ? exp : 0
    while n > 0 limit 64 {
        acc *%= base
        n -%= 1
    }
    acc
}

/// Custom infix saturating weighted sum operator `a <+> b = a + 2*b`.
infix operator <+>(_ a: i64, _ b: i64) -> i64
spec { effects no_alloc, no_recursion } {
    a +% (b *% 2)
}

/// Custom infix descending-distance comparator `a <> b` (`a > b`, usable in `arr.sorted(by: <>)`).
infix operator <>(_ a: i64, _ b: i64) -> bool
spec { effects no_alloc, no_recursion } {
    a > b
}

/// Custom prefix double-plus-one operator `~+x = 2*x + 1`.
prefix operator ~+(_ x: i64) -> i64
spec { effects no_alloc, no_recursion } {
    (x *% 2) +% 1
}

/// Pure `effects no_alloc` function exercising implicit stack-only non-escaping captures in `.iter()` pipeline!
pub fun filterScaleSum(_ xs: Span<i64>, threshold: i64, scale: i64) -> i64
spec { effects no_alloc, no_recursion } {
    let total: i64 = xs.iter().filter { $0 > threshold }.map { $0 * scale }.fold(0, +)
    total
}

/// Pure `effects no_alloc` function exercising named-param `{ x in ... }` implicit captures + custom fold op!
pub fun filterBiasCustomFold(_ xs: Span<i64>, minVal: i64, bias: i64) -> i64
spec { effects no_alloc, no_recursion } {
    let out: i64 = xs.iter().filter { x in x >= minVal }.map { x in x + bias }.fold(0, <+>)
    out
}

test "t911: custom infix & prefix operators work both inline and as bare unannotated fn args" {
    // 1. Direct infix & prefix expression syntax
    expect((2 ** 10) == 1024 && (3 ** 4) == 81)
    expect((3 <+> 4) == 11 && (~+5) == 11 && (9 <> 3) && !(3 <> 9))

    // 2. Passed directly as unannotated function arguments to .fold / .map / .sorted(by:)
    let exps = [2, 3]
    // fold(2, **): ((2 ** 2) ** 3) = 4 ** 3 = 64
    expect(exps.iter().fold(2, **) == 64)

    let nums = [1, 2, 3]
    // fold(0, <+>): ((0 + 2*1) + 2*2) + 2*3 = 12
    expect(nums.iter().fold(0, <+>) == 12)
    // map(~+): [3, 5, 7] -> fold(0, +) = 15
    expect(nums.iter().map(~+).fold(0, +) == 15)

    // Custom comparator `<>` passed directly to `Array.sorted(by: <>)`
    var arr: [i64] = [10, 50, 20, 40, 30]
    var sortedDesc: [i64] = arr.sorted(by: <>)
    expect(sortedDesc[0] == 50 && sortedDesc[2] == 30 && sortedDesc[4] == 10)
    sortedDesc.release()
    arr.release()
}

test "t911: implicit stack-only non-escaping closure captures work in proven mod & effects no_alloc with 0 leaks" {
    let xs: Span<i64> = [2, 5, 11, 14, 20]
    let limit: i64 = 10
    let scale: i64 = 3
    // Direct test-scope implicit capture pipeline: (11 + 14 + 20) * 3 = 135
    let total: i64 = xs.iter().filter { $0 > limit }.map { $0 * scale }.fold(0, +)
    expect(total == 135)
    expect(filterScaleSum(xs, threshold: 10, scale: 3) == 135)
    expect(filterScaleSum(xs, threshold: 15, scale: 4) == 80)

    // Named-parameter implicit capture + custom operator `<+>` in `.fold`!
    // Elements >= 11: [11, 14, 20] -> +1 = [12, 15, 21] -> fold(0, <+>) = 2*(12 + 15 + 21) = 96
    expect(filterBiasCustomFold(xs, minVal: 11, bias: 1) == 96)

    // Works identically on owned linear `Array<i64>` with zero extra allocations!
    var arr: [i64] = [1, 8, 12, 16]
    let arrRes: i64 = arr.iter().filter { $0 > limit }.map { $0 * scale }.fold(0, +)
    expect(arrRes == 84)
    arr.release()

    // Explicit capture list `{ [k] ... in ... }` continues to work seamlessly alongside implicit captures!
    let k: i64 = 7
    let adder = { [k] (_ x: i64) -> i64 in x +% k }
    expect(adder(35) == 42)
}

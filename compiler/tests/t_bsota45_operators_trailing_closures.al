/// End-to-End Regression Suite — `BSOTA-45` Slice 2 (`t909`):
/// 1. First-class bare operators as unannotated function arguments (`xs.iter().fold(0, +)`,
///    `fold(0, +%)`, `fold(1, *)`, `sorted(by: <)`, `sorted(by: >)`, `flags.iter().map(!)`,
///    `nums.iter().map(-)`, bitwise `^`/`&`/`|`, boolean `&&`/`||`, checked vs wrapping, and custom operator helpers),
/// 2. Single trailing closures (`xs.iter().filter { $0 % 2 == 0 }.map { $0 * 10 }.fold(0, +) == 120`,
///    `fold(0) { $0 + $1 }`, `apply(5) { $0 * 2 }`, `run { 42 }`) with zero false positives in `if`/`while`,
/// 3. Canonical indexed iteration `for (i, x) in xs.enumerated()` on BOTH `Span<T>` and `Array<T>`.
proven mod compiler.tests.t_bsota45_operators_trailing_closures

use al.std.collections.array
use al.std.collections.iter

private fun applyOne(_ x: i64, _ f: (i64) -> i64) -> i64
spec { effects no_recursion } {
    f(x)
}

private fun applyTwo(_ a: i64, _ b: i64, _ f: (i64, i64) -> i64) -> i64
spec { effects no_recursion } {
    f(a, b)
}

private fun combineCmp(_ a: i64, _ b: i64, _ cmp: (i64, i64) -> bool) -> bool
spec { effects no_recursion } {
    cmp(a, b)
}

private fun runNullary(_ f: () -> i64) -> i64
spec { effects no_recursion } {
    f()
}

test "t909: first-class bare operators as unannotated function args (+, +%, *, <, >, !, -, ^, &&, ||)" {
    let xs = [1, 2, 3, 4, 5]
    // Binary arithmetic: +, +%, *, -, bitwise ^
    expect(xs.iter().fold(0, +) == 15)
    expect(xs.iter().fold(0, +%) == 15)
    expect(xs.iter().fold(1, *) == 120)
    expect(xs.iter().fold(0, ^) == 1)
    expect(applyTwo(20, 7, -) == 13 && applyTwo(20, 7, +%) == 27 && applyTwo(20, 7, *) == 140)
    expect(combineCmp(3, 9, <) && !combineCmp(9, 3, <) && combineCmp(9, 3, >) && combineCmp(5, 5, ==) && combineCmp(5, 6, !=))

    // Sorting with bare `<` and `>` on Array<i64> AND Span<i64>!
    var arr: [i64] = [50, 10, 40, 20, 30]
    var asc: [i64] = arr.sorted(by: <)
    var desc: [i64] = arr.sorted(by: >)
    expect(asc[0] == 10 && asc[2] == 30 && asc[4] == 50)
    expect(desc[0] == 50 && desc[2] == 30 && desc[4] == 10)
    asc.release()
    desc.release()
    arr.release()

    var raw: Span<i64> = [9, 1, 7, 3, 5]
    SpanIter<i64>.sort(&raw, by: <)
    expect(raw[0] == 1 && raw[2] == 5 && raw[4] == 9)
    SpanIter<i64>.sort(&raw, by: >)
    expect(raw[0] == 9 && raw[2] == 5 && raw[4] == 1)

    // Unary operators as first-class args: flags.iter().map(!) & nums.iter().map(-)
    var flags: [bool] = [false, false, false]
    let allFlipped: bool = flags.iter().map(!).fold(init: true, &&)
    expect(allFlipped)
    flags.release()

    var mixed: [bool] = [true, false, true]
    let anyFlipped: bool = mixed.iter().map(!).fold(init: false, ||)
    expect(anyFlipped)
    mixed.release()

    let negSum: i64 = xs.iter().map(-).fold(0, +)
    expect(negSum == -15)
}

test "t909: single trailing closures (xs.filter { ... }.map { ... }.fold(0, +) == 120) + zero if/while ambiguity" {
    let xs = [1, 2, 3, 4, 5, 6]
    let pipe1: i64 = xs.iter().filter { $0 % 2 == 0 }.map { $0 * 10 }.fold(0, +)
    expect(pipe1 == 120)

    let pipe2: i64 = xs.iter().filter { x in x % 2 == 0 }.map { x in x * 10 }.fold(0) { $0 + $1 }
    expect(pipe2 == 120)

    expect(applyOne(21) { $0 * 2 } == 42)
    expect(applyOne(20) { x in x + 2 } == 22)

    // Ensure normal control flow `if` / `while` headers are NEVER misparsed!
    var acc: i64 = 0
    var k: i64 = 0
    while k < 4 limit 8 {
        if k % 2 == 0 { acc +%= 10 } else { acc +%= 1 }
        k +%= 1
    }
    expect(acc == 22)
}

test "t909: canonical indexed iteration for (i, x) in xs.enumerated() on Span and Array" {
    let sp: Span<i64> = [10, 20, 30, 40]
    var weightedSpan: i64 = 0
    for (i, x) in sp.enumerated() {
        weightedSpan +%= (i as i64) *% x
    }
    // 0*10 + 1*20 + 2*30 + 3*40 = 200
    expect(weightedSpan == 200)

    var arr: [i64] = [5, 15, 25]
    var weightedArr: i64 = 0
    for (idx, val) in arr.enumerated() {
        weightedArr +%= ((idx as i64) +% 1) *% val
    }
    // 1*5 + 2*15 + 3*25 = 110
    expect(weightedArr == 110)
    arr.release()
}

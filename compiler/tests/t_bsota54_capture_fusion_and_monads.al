/// End-to-End Regression Suite — `BSOTA-54` W74-C (`t1014`):
/// 1. Universal single- & multi-line implicit-capture collection pipeline fusion WITHOUT mandatory `.iter()`
///    across `.filter`, `.map`, `.fold`, `.sum()`, `.count()`, `.any`, `.all`, `.find`, `.firstIndex`,
///    `.forEach`, and `.collectInto(&out)` inside `proven mod` + `effects no_alloc` (0 heap allocs, 0 leaks!).
/// 2. `Optional<T>` monadic combinators (`.map`, `.flatMap`, `.filter`) with `nil` short-circuiting,
///    `Some(0)` preservation, implicit captures, chaining, and `??`.
/// 3. `Result<T, E>` monadic combinators (`.map`, `.flatMap`, `.mapError`, `.orElse`, `.ok()`, `.err()`)
///    with both named function refs and capture-capable inline closures.
/// 4. `bool.then { expr } -> T?` (lazy non-evaluation when `false`!) and `bool.thenSome(val) -> T?`,
///    composing directly with `??`, `if let`, and `.map { ... }`.
proven mod compiler.tests.t_bsota54_capture_fusion_and_monads

use al.std.collections.array
use al.std.collections.output_span
use al.std.core.result

private struct PairOpt {
    pub a: i64
    pub b: i64
}

private enum ParseErr {
    case negative
    case tooLarge
    case fallbackErr
}

private fun bumpAndReturn(_ counter: inout i64, val: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    counter +%= 1
    val
}

private fun halfIfEven(_ x: i64) -> i64?
spec { effects no_alloc, no_recursion }
{
    if x % 2 != 0 { return nil }
    x / 2
}

private fun checkBoundRes(_ x: i64, maxVal: i64) -> Result<i64, ParseErr>
spec { effects no_alloc, no_recursion }
{
    if x < 0 { return Result.err(ParseErr.negative) }
    if x > maxVal { return Result.err(ParseErr.tooLarge) }
    Result.ok(x +% 10)
}

/// Pure `effects no_alloc` helper exercising multi-line `.sum()`, `.fold()`, and `.count()`.
pub fun pipelineSumAndFold(_ xs: Span<i64>, limit: i64, scale: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    let sumMulti: i64 = xs
        .filter { $0 > limit }
        .map { $0 *% scale }
        .sum()
    let folded: i64 = xs.filter { $0 > limit }.map { $0 *% scale }.fold(0, +)
    let cnt: usize = xs.filter { $0 > limit }.count()
    sumMulti +% folded +% (cnt as i64)
}

/// Pure `effects no_alloc` helper exercising `.any` and `.all`.
pub fun pipelineAnyAll(_ xs: Span<i64>, limit: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    let hasBig: bool = xs.any { $0 > limit *% 2 }
    let allPos: bool = xs.all { $0 >= 1 }
    (hasBig ? 1000 : 0) +% (allPos ? 100 : 0)
}

/// Pure `effects no_alloc` helper exercising `.find` and `.firstIndex`.
pub fun pipelineFindIdx(_ xs: Span<i64>, limit: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    let firstBig: i64 = xs.find { $0 > limit } ?? -1
    let firstIdx: usize = xs.firstIndex { $0 > limit } ?? 999
    firstBig +% (firstIdx as i64)
}

/// Combined `effects no_alloc` pipeline verification entrypoint.
pub fun pipelineNoAlloc(_ xs: Span<i64>, limit: i64, scale: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    pipelineSumAndFold(xs, limit: limit, scale: scale) +% pipelineAnyAll(xs, limit: limit) +% pipelineFindIdx(xs, limit: limit)
}

test "t1014 #1: direct single- & multi-line capture fusion without .iter() in effects no_alloc (0 leaks)" {
    let xs: Span<i64> = [2, 5, 11, 14, 25]
    let limit: i64 = 10
    let scale: i64 = 3
    // Elements > 10: [11, 14, 25] -> *3 = [33, 42, 75] -> sum = 150, count = 3
    // hasBig (> 20) = true (+1000), allPos (>= 1) = true (+100), firstBig = 11, firstIdx = 2
    // Expected: 150 + 150 + 3 + 1000 + 100 + 11 + 2 = 1416
    expect(pipelineNoAlloc(xs, limit: limit, scale: scale) == 1416)

    // .forEach mutating outer local directly (0 allocs!)
    var acc: i64 = 0
    xs.filter { $0 > limit }.forEach { acc +%= $0 *% scale }
    expect(acc == 150)

    // .collectInto(&out) into BOTH stack OutputSpan<i64> and heap Array<i64> (0 leaks!)
    var outSpan = OutputSpan<i64>(stack: 8)
    let nSpan: usize = xs.filter { $0 > limit }.map { $0 *% scale }.collectInto(&outSpan)
    expect(nSpan == 3 && outSpan[0] == 33 && outSpan[1] == 42 && outSpan[2] == 75)

    var outArr = Array<i64>()
    let nArr: usize = xs.map { $0 +% limit }.collectInto(&outArr)
    expect(nArr == 5 && outArr.count == 5 && outArr[0] == 12 && outArr[4] == 35)

    // .find and .firstIndex returning nil when no element matches
    let target: i64 = 999
    let missing: i64? = xs.find { $0 == target }
    let missingIdx: usize? = xs.firstIndex { $0 == target }
    expect(missing == nil && missingIdx == nil)

    // Direct .all false short-circuit, .any false, trailing-closure .fold, & f64 .sum()
    let floor: i64 = 10
    let allOverFloor: bool = xs.all { $0 >= floor }
    let anyOverHundred: bool = xs.any { $0 > 100 }
    expect(!allOverFloor && !anyOverHundred)
    let foldTrailing: i64 = xs.filter { $0 > limit }.fold(0) { $0 +% $1 }
    expect(foldTrailing == 50)
    let fs: Span<f64> = [1.5, 2.5, 3.5]
    let minF: f64 = 2.0
    let fsum: f64 = fs.filter { $0 > minF }.sum()
    expect(fsum == 6.0)
}

test "t1014 #2: Optional<T> .map, .flatMap, .filter with nil short-circuiting and implicit captures" {
    var calls: i64 = 0
    let scale: i64 = 4
    let minVal: i64 = 5

    let someV: i64? = 10
    let noneV: i64? = nil
    let zeroV: i64? = 0

    // Chained Optional .filter + .map + .flatMap with implicit captures
    let res1: i64 = someV.filter { $0 > minVal }.map { $0 *% scale }.flatMap { halfIfEven($0) } ?? -1
    expect(res1 == 20)

    // Filter rejects -> short-circuits before side effect!
    let res2: i64? = someV.filter { $0 > 100 }.map { bumpAndReturn(&calls, val: $0) }
    expect(res2 == nil && calls == 0)

    // Nil input -> short-circuits before side effect!
    let res3: i64? = noneV.map { bumpAndReturn(&calls, val: $0) }
    let res4: i64? = noneV.flatMap { halfIfEven(bumpAndReturn(&calls, val: $0)) }
    let res5: i64? = noneV.filter { bumpAndReturn(&calls, val: $0) > 0 }
    expect(res3 == nil && res4 == nil && res5 == nil && calls == 0)

    // Some(0) is distinct from nil across .map!
    let resZero: i64 = zeroV.map { $0 +% 7 } ?? -99
    expect(resZero == 7)

    // Multi-line Optional pipeline + type-changing PairOpt? -> i64? .map
    let resMulti: i64 = someV
        .filter { $0 >= minVal }
        .map { $0 +% 2 }
        .flatMap { halfIfEven($0) } ?? -1
    expect(resMulti == 6)

    let pairSome: PairOpt? = PairOpt(a: 13, b: 29)
    let pairNone: PairOpt? = nil
    let pairSum: i64? = pairSome.map { $0.a +% $0.b }
    let pairNilSum: i64? = pairNone.map { $0.a +% $0.b }
    expect((pairSum ?? -1) == 42 && pairNilSum == nil)
}

test "t1014 #3: Result<T, E> .map, .flatMap, .mapError, .orElse, .ok(), .err() with closures and captures" {
    let scale: i64 = 3
    let maxVal: i64 = 50
    let fallback: i64 = 777

    let okR: Result<i64, ParseErr> = Result.ok(10)
    let errR: Result<i64, ParseErr> = Result.err(ParseErr.negative)

    // Capture-capable .map + .flatMap chain
    let chained: Result<i64, ParseErr> = okR.map { $0 *% scale }.flatMap { checkBoundRes($0, maxVal: maxVal) }
    expect(chained.isOk && chained.getOr(0) == 40)
    expect((chained.ok() ?? -1) == 40)
    expect(chained.err() == nil)

    // Overflowing .flatMap transitions to .err(tooLarge), then .mapError maps it to .fallbackErr
    let over: Result<i64, ParseErr> = okR.map { $0 *% 10 }.flatMap { checkBoundRes($0, maxVal: maxVal) }.mapError { _ in ParseErr.fallbackErr }
    expect(over.isErr && over.ok() == nil)
    if let ev = over.err() {
        expect(ev == ParseErr.fallbackErr)
    } else {
        expect(false)
    }

    // .orElse recovers from .err using captured `fallback`, and leaves .ok untouched
    let recovered: Result<i64, ParseErr> = errR.orElse { _ in Result.ok(fallback) }
    let kept: Result<i64, ParseErr> = okR.orElse { _ in Result.ok(fallback) }
    expect(recovered.isOk && recovered.getOr(0) == 777)
    expect(kept.isOk && kept.getOr(0) == 10)
}

test "t1014 #4: bool.then { expr } lazy non-evaluation & bool.thenSome(val) composing with ?? and .map" {
    var evalCount: i64 = 0
    let ready: bool = true
    let notReady: bool = false

    // Lazy: false.then { sideEffect() } MUST NOT evaluate the block!
    let skipped: i64 = notReady.then { bumpAndReturn(&evalCount, val: 99) } ?? 0
    expect(skipped == 0 && evalCount == 0)

    // Lazy: true.then { sideEffect() } evaluates ONCE and returns Some(42)
    let computed: i64 = ready.then { bumpAndReturn(&evalCount, val: 42) } ?? 0
    expect(computed == 42 && evalCount == 1)

    // Composes with if let and .map { ... }
    let doubled: i64 = ready.then { 21 }.map { $0 *% 2 } ?? 0
    expect(doubled == 42)
    let nilDoubled: i64? = notReady.then { bumpAndReturn(&evalCount, val: 21) }.map { $0 *% 2 }
    expect(nilDoubled == nil && evalCount == 1)

    // bool.thenSome(val)
    let someVal: i64? = ready.thenSome(88)
    let noneVal: i64? = notReady.thenSome(88)
    expect((someVal ?? 0) == 88 && noneVal == nil)

    // Complex boolean expression receiver
    let a: i64 = 5
    let b: i64 = 7
    let sumIfPos: i64 = (a > 0 && b > 0).then { a +% b } ?? -1
    expect(sumIfPos == 12)
}

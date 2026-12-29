/// Minimal `Result<T, E>` value-storage bridge (`BSOTA-45 F1`).
///
/// `throws(E)` remains the sole canonical error-return mechanism for `al` functions.
/// `Result<T, E>` exists strictly as a zero-allocation value container for storing fallible
/// outcomes inside collections (`Array`, `Span`) or parallel task results, bridging cleanly
/// back into `throws(E)` via `.get()`.
proven mod al.std.core.result

use al.std.text.string
use al.std.text.text_stream

/// Inline tagged union storing either a success value `.ok(T)` or a typed failure `.err(E)`.
pub enum Result<T, E> {
    case ok(T)
    case err(E)

    /// Returns `true` when this result holds `.ok`.
    pub var isOk: bool
    spec { effects no_alloc, no_recursion }
    {
        switch self {
            case .ok(_) { true }
            case .err(_) { false }
        }
    }

    /// Returns `true` when this result holds `.err`.
    pub var isErr: bool
    spec { effects no_alloc, no_recursion }
    {
        switch self {
            case .ok(_) { false }
            case .err(_) { true }
        }
    }

    /// Unwraps `.ok(value)` or throws the stored `.err(error)` into the caller's `throws(E)` channel.
    pub fun get() throws(E) -> T
    spec { effects no_alloc, no_recursion }
    {
        switch self {
            case .ok(v) { v }
            case .err(e) { throw e }
        }
    }

    /// Returns the stored `.ok` value, or `fallback` when `.err`.
    pub fun getOr(_ fallback: T) -> T
    spec { effects no_alloc, no_recursion }
    {
        switch self {
            case .ok(v) { v }
            case .err(_) { fallback }
        }
    }

    /// Transforms an `.ok` value via `transform`, propagating `.err` unchanged.
    pub fun map(_ transform: (T) -> T) -> Result<T, E>
    spec { effects no_recursion }
    {
        switch self {
            case .ok(v) { Result.ok(transform(v)) }
            case .err(e) { Result.err(e) }
        }
    }

    /// Chains a fallible transform returning `Result<T, E>` on `.ok`, propagating `.err` unchanged.
    pub fun flatMap(_ transform: (T) -> Result<T, E>) -> Result<T, E>
    spec { effects no_recursion }
    {
        switch self {
            case .ok(v) { transform(v) }
            case .err(e) { Result.err(e) }
        }
    }

    /// Transforms an `.err` value via `transform`, propagating `.ok` unchanged.
    pub fun mapError(_ transform: (E) -> E) -> Result<T, E>
    spec { effects no_recursion }
    {
        switch self {
            case .ok(v) { Result.ok(v) }
            case .err(e) { Result.err(transform(e)) }
        }
    }

    /// Recovers from `.err` via `fallback`, propagating `.ok` unchanged.
    pub fun orElse(_ fallback: (E) -> Result<T, E>) -> Result<T, E>
    spec { effects no_recursion }
    {
        switch self {
            case .ok(v) { Result.ok(v) }
            case .err(e) { fallback(e) }
        }
    }

    /// Converts `.ok(v)` to `v` and `.err(_)` to `nil` (also accessible via `.ok()` sugar).
    pub fun okValue() -> T?
    spec { effects no_alloc, no_recursion }
    {
        switch self {
            case .ok(v) { v }
            case .err(_) { nil }
        }
    }

    /// Converts `.err(e)` to `e` and `.ok(_)` to `nil` (also accessible via `.err()` sugar).
    pub fun errValue() -> E?
    spec { effects no_alloc, no_recursion }
    {
        switch self {
            case .ok(_) { nil }
            case .err(e) { e }
        }
    }

    /// Streams `"Ok"` or `"Err"` into any `inout some TextOutputStream` (`0` heap allocs on `TextSpanSink`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, self.isOk ? b"Ok" : b"Err")
    }

    /// Formats `"Ok"` or `"Err"` into a 100% inline SSO `String` (`<= 3 B`, `0` heap allocs!).
    pub fun summaryString() -> String {
        var s = String()
        _ = self.writeSummary(to: &s)
        s
    }
}

private enum SampleResultErr {
    case invalid
    case overflow
}

private fun doubleVal(_ x: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    x *% 2
}

private fun checkPositiveRes(_ x: i64) -> Result<i64, SampleResultErr>
spec { effects no_alloc, no_recursion }
{
    x > 0 ? Result.ok(x +% 1) : Result.err(SampleResultErr.invalid)
}

private fun promoteErr(_ _e: SampleResultErr) -> SampleResultErr
spec { effects no_alloc, no_recursion }
{
    SampleResultErr.overflow
}

private fun recoverRes(_ _e: SampleResultErr) -> Result<i64, SampleResultErr>
spec { effects no_alloc, no_recursion }
{
    Result.ok(777)
}

private fun unwrapResult(_ r: Result<i64, SampleResultErr>) throws(SampleResultErr) -> i64
spec { effects no_alloc, no_recursion }
{
    try r.get()
}

test "Result<T, E> supports ok/err, isOk/isErr, getOr, map, flatMap, mapError, orElse, ok(), err(), and throws(E) get()" {
    let good: Result<i64, SampleResultErr> = Result.ok(21)
    let bad: Result<i64, SampleResultErr> = Result.err(SampleResultErr.overflow)
    expect(good.isOk && !good.isErr)
    expect(bad.isErr && !bad.isOk)
    expect(good.getOr(0) == 21 && bad.getOr(99) == 99)

    let doubled: Result<i64, SampleResultErr> = good.map(doubleVal)
    let keptBad: Result<i64, SampleResultErr> = bad.map(doubleVal)
    expect(doubled.isOk && doubled.getOr(0) == 42)
    expect(keptBad.isErr && keptBad.getOr(77) == 77)

    let fmGood: Result<i64, SampleResultErr> = good.flatMap(checkPositiveRes)
    let fmBad: Result<i64, SampleResultErr> = bad.flatMap(checkPositiveRes)
    let zeroRes: Result<i64, SampleResultErr> = Result.ok(0)
    let fmZero: Result<i64, SampleResultErr> = zeroRes.flatMap(checkPositiveRes)
    expect(fmGood.isOk && fmGood.getOr(0) == 22)
    expect(fmBad.isErr && fmZero.isErr)

    let mappedErr: Result<i64, SampleResultErr> = fmZero.mapError(promoteErr)
    expect(mappedErr.isErr)
    if let errVal = mappedErr.errValue() {
        expect(errVal == SampleResultErr.overflow)
    } else {
        expect(false)
    }
    expect(good.errValue() == nil)
    expect((good.okValue() ?? -1) == 21)
    expect(bad.okValue() == nil)

    let recovered: Result<i64, SampleResultErr> = bad.orElse(recoverRes)
    let keptGood: Result<i64, SampleResultErr> = good.orElse(recoverRes)
    expect(recovered.isOk && recovered.getOr(0) == 777)
    expect(keptGood.isOk && keptGood.getOr(0) == 21)

    var okVal: i64 = 0
    do {
        okVal = try unwrapResult(doubled)
    } catch _ {
        okVal = -1
    }
    expect(okVal == 42)

    var caught: u64 = 99
    do {
        let _v: i64 = try unwrapResult(bad)
    } catch e {
        caught = e
    }
    expect(caught == 1)
}
